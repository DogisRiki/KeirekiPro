#!/bin/bash
# =====================================================================
# Claude の一時ファイルと、不要になった Docker のデータを削除する。
#
# 使い方: bash .claude/scripts/cleanup/cleanup.sh
#   /start の Step 1.6 で、Claude がバックグラウンドで実行する。リポジトリのどの worktree で呼んでもよい。
#   前回の削除から1日が過ぎていなければ、何も削除しない。
#
# 削除するもの:
#   一時ファイル     Claude Code の一時フォルダのセッションごとのフォルダと、一時フォルダの直下の kp- で始まるもののうち、
#                    最後の更新から14日を過ぎたもの
#   ボリューム       kp-nm-<値> のうち、対応する worktree が無いもの
#   イメージ         どの worktree でも使わない品質チェック用のイメージと、作成から14日を過ぎた kp-* のイメージと、
#                    KeirekiPro の compose がビルドした名前の無いイメージ
#   キャッシュ       backend のキャッシュと、イメージのビルドのキャッシュの、それぞれ10GB を超えた分。
#                    直近の1日に使われたものは削除しない
# 使用中のイメージは、Docker が削除を断るので残る。
# Docker の停止と再起動はしない。
#
# 標準出力: [cleanup] で始まる行。Claude が .claude/skills/start/cleanup-notice.md に従って所有者への案内に使う。
#   最後の行は「[cleanup] 案内: コマンドも送る」「[cleanup] 案内: 量だけ送る」「[cleanup] 案内: 送らない」のどれかである。
# 終了コード: 0(削除した、削除するものが無い、1日が過ぎていない、ほかのセッションが実行中)、
#             1(削除できなかったものがある)、69(git のリポジトリの外など、開始できない)
# 前提: bash・perl・git・docker。Windows では Git for Windows(Git Bash 同梱)。
# =====================================================================
set -u

KP_CLEANUP_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# イメージの名前を求める関数を使うために読み込む。lib.sh も一緒に読み込まれる
# shellcheck source=.claude/scripts/parallel/run-check.sh
. "$KP_CLEANUP_DIR/../parallel/run-check.sh"

KP_CL_INTERVAL_SECONDS=86400
KP_CL_KEEP_DAYS=14
KP_CL_CACHE_LIMIT_BYTES=10000000000
# 途中で終了した実行のロックを、次の実行が外すまでの秒数
KP_CL_LOCK_STALE_SECONDS=7200

KP_CL_FAILED=0
KP_CL_DOCKER_DELETED=0

_kp_cl_say() { printf '[cleanup] %s\n' "$*"; }

_kp_cl_fail() {
    KP_CL_FAILED=1
    _kp_cl_say "削除に失敗: $(printf '%s' "$*" | tr '\r\n' '  ')"
}

_kp_cl_is_windows() {
    case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) return 0 ;; *) return 1 ;; esac
}

_kp_cl_unix_path() {
    if command -v cygpath >/dev/null 2>&1; then cygpath -u "$1"; else printf '%s\n' "$1"; fi
}

# リンクを解決したパスを出す。macOS の /tmp は /private/tmp へのリンクで、git が出す worktree のパスと比較できないためである
_kp_cl_real_path() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s\n' "$1"; }

# 一時フォルダと Claude Code の一時フォルダを KP_CL_TMP と KP_CL_CLAUDE_TMP に入れる。
# 場所は https://code.claude.com/docs/en/env-vars.md の CLAUDE_CODE_TMPDIR と
# https://code.claude.com/docs/en/claude-directory.md に書かれている
_kp_cl_locate_temp() {
    local base
    if _kp_cl_is_windows; then
        KP_CL_TMP=$(_kp_cl_unix_path "${TEMP:-/tmp}")
        base=$(_kp_cl_unix_path "${CLAUDE_CODE_TMPDIR:-${TEMP:-/tmp}}")
        KP_CL_CLAUDE_TMP="${base%/}/claude"
        return
    fi
    KP_CL_TMP=${TMPDIR:-/tmp}
    case "$(uname -s)" in
        Darwin) base=${CLAUDE_CODE_TMPDIR:-/tmp} ;;
        *) base=${CLAUDE_CODE_TMPDIR:-$KP_CL_TMP} ;;
    esac
    KP_CL_CLAUDE_TMP="${base%/}/claude-$(id -u)"
}

# 最後の更新から KP_CL_KEEP_DAYS 日を過ぎた一時ファイルのまとまりを「<バイト数><タブ><パス>」で、NUL 区切りで出す。
# まとまりは、Claude Code の一時フォルダでは <プロジェクト>/<セッション> のフォルダかファイル、
# 一時フォルダの直下では kp- で始まるフォルダかファイルである。
# 中のどれか1つでも新しいときと、中に worktree があるときは、まとまりの全体を残す。リンクの先は見ない
_kp_cl_stale_temp() { # <worktree のパスを1行に1つずつ並べたもの>
    perl -e '
        use strict; use warnings;
        my ($claude, $tmp, $days, $ic, $worktrees) = @ARGV;
        sub norm { my $p = $_[0]; $p =~ tr{A-Z}{a-z} if $ic eq "true"; $p }
        my @worktrees = map { norm($_) . "/" } split /\n/, $worktrees;
        my $cutoff = time - $days * 86400;
        sub entries {
            opendir my $dh, $_[0] or return;
            return map { "$_[0]/$_" } grep { $_ ne "." && $_ ne ".." } readdir $dh;
        }
        # 新しいものか、読めないフォルダがあれば undef、無ければ合計のバイト数
        sub stale_size {
            my @stack = ($_[0]);
            my $sum = 0;
            while (defined(my $path = pop @stack)) {
                my @st = lstat $path or return undef;
                return undef if $st[9] > $cutoff || $st[4] != $<;
                my $dir = !-l _ && -d _;
                if ($dir) {
                    return undef unless -r $path && -x _;
                    push @stack, entries($path);
                } else {
                    $sum += $st[7];
                }
            }
            return $sum;
        }
        my @units = grep { m{/kp-[^/]*\z} } entries($tmp);
        for my $path (entries($claude)) {
            push @units, !-l $path && -d $path ? entries($path) : $path;
        }
        for my $unit (@units) {
            my $prefix = norm($unit) . "/";
            next if grep { index($_, $prefix) == 0 } @worktrees;
            my $size = stale_size($unit);
            print "$size\t$unit\0" if defined $size;
        }
    ' -- "$KP_CL_CLAUDE_TMP" "$KP_CL_TMP" "$KP_CL_KEEP_DAYS" \
        "$(git config --get core.ignorecase 2>/dev/null)" "$1"
}

_kp_cl_temp() { # <kp_live_folders の出力>
    local entry path folder _ out worktrees='' bytes=0 count=0
    local -a paths=()
    _kp_cl_locate_temp
    KP_CL_TMP=$(_kp_cl_real_path "$KP_CL_TMP")
    KP_CL_CLAUDE_TMP=$(_kp_cl_real_path "$KP_CL_CLAUDE_TMP")
    while IFS=$'\t' read -r folder _; do
        [ -n "$folder" ] && worktrees+="$(_kp_cl_real_path "$(_kp_cl_unix_path "$folder")")"$'\n'
    done <<<"$1"
    while IFS= read -r -d '' entry; do
        bytes=$((bytes + ${entry%%$'\t'*}))
        paths+=("${entry#*$'\t'}")
    done < <(_kp_cl_stale_temp "$worktrees")

    # 数百個になることがあり、Windows では1個ずつコマンドを起動すると数分かかるので、まとめて削除する
    [ "${#paths[@]}" -eq 0 ] || printf '%s\0' "${paths[@]}" | xargs -0 rm -rf -- 2>/dev/null
    for path in ${paths[@]+"${paths[@]}"}; do
        if [ -e "$path" ] || [ -L "$path" ]; then
            # Go のモジュールのように書き込みを禁止したフォルダがあると削除できないので、許可してからもう一度削除する
            chmod -R u+w -- "$path" 2>/dev/null
            if ! out=$(rm -rf -- "$path" 2>&1); then
                _kp_cl_fail "一時ファイル $path: ${out%%$'\n'*}"
                continue
            fi
        fi
        count=$((count + 1))
    done
    # 空になったプロジェクトのフォルダだけが削除される
    for path in ${paths[@]+"${paths[@]}"}; do
        case "$path" in "$KP_CL_CLAUDE_TMP"/*/*) printf '%s\0' "${path%/*}" ;; esac
    done | sort -zu | xargs -0 rmdir -- 2>/dev/null
    _kp_cl_say "一時ファイル: ${count}個(約$(_kp_cl_size "$bytes"))を削除した"
}

_kp_cl_size() { # <バイト数>
    perl -e '
        my $b = shift;
        printf $b >= 1e9 ? ("%.1fGB", $b / 1e9) : ("%.0fMB", $b / 1e6);
    ' -- "$1"
}

_kp_cl_volumes() {
    local names live name folder key keep=' ' out count=0
    # worktree の一覧を先に取ると、そのあとに作られた worktree のボリュームを、不要なものと取り違える
    names=$(docker volume ls -q --filter name=kp-nm- 2>&1) || {
        _kp_cl_fail "ボリュームの一覧を取得できない: $names"
        return
    }
    live=$(kp_live_folders 2>/dev/null) || {
        _kp_cl_fail "worktree の一覧を取得できないので、ボリュームを削除しない"
        return
    }
    while IFS=$'\t' read -r folder key; do
        [ -n "$folder" ] && keep+="kp-nm-$key "
    done <<<"$live"
    while IFS= read -r name; do
        name=${name%$'\r'}
        [[ "$name" =~ ^kp-nm-[0-9a-f]{12}$ ]] || continue
        case "$keep" in *" $name "*) continue ;; esac
        if out=$(docker volume rm "$name" 2>&1); then
            count=$((count + 1))
        else
            _kp_cl_fail "ボリューム $name: $out"
        fi
    done <<<"$names"
    [ "$count" -eq 0 ] || KP_CL_DOCKER_DELETED=1
    _kp_cl_say "ボリューム: ${count}個を削除した"
}

_kp_cl_image_count() {
    docker image ls --format '{{.Repository}}:{{.Tag}}' 2>/dev/null | grep -c '^keirekipro-[a-z-]*:kp-'
}

_kp_cl_images() {
    local before after area ref created out count=0
    before=$(_kp_cl_image_count)
    for area in frontend backend terraform; do
        kp_image_prune "$area"
    done
    after=$(_kp_cl_image_count)
    [ "$after" -ge "$before" ] || count=$((before - after))

    while IFS= read -r ref; do
        ref=${ref%$'\r'}
        case "$ref" in kp-*:'<none>') continue ;; kp-*) ;; *) continue ;; esac
        created=$(docker image inspect -f '{{.Created}}' "$ref" 2>/dev/null) || continue
        _kp_cl_older_than_keep_days "$created" || continue
        # コンテナが使っているイメージは、-f を付けなければ Docker が削除を断る
        docker image rm "$ref" >/dev/null 2>&1 && count=$((count + 1))
    done < <(docker image ls --filter 'reference=kp-*' --format '{{.Repository}}:{{.Tag}}' 2>/dev/null)

    if out=$(docker image prune -f --filter label=com.docker.compose.project=keirekipro 2>&1); then
        count=$((count + $(printf '%s\n' "$out" | grep -ci '^deleted: sha256:')))
    else
        _kp_cl_fail "名前の無いイメージ: $out"
    fi
    [ "$count" -eq 0 ] || KP_CL_DOCKER_DELETED=1
    _kp_cl_say "イメージ: ${count}個を削除した"
}

_kp_cl_older_than_keep_days() { # <RFC 3339 の日時(協定世界時)>
    perl -MTime::Local -e '
        my ($at, $days) = @ARGV;
        my ($y, $mo, $d, $h, $mi, $s) = $at =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)/ or exit 1;
        # 作成日時を記録しないイメージの日時は 1970 年より前か 1970 年になる。いつ作ったか不明なので残す
        exit 1 if $y <= 1970;
        exit(timegm($s, $mi, $h, $d, $mo - 1, $y) < time - $days * 86400 ? 0 : 1);
    ' -- "$1" "$KP_CL_KEEP_DAYS"
}

# コンテナを1回だけ実行するために使う、ローカルにある backend のイメージの名前を出す。無ければ終了コード1
_kp_cl_tool_image() {
    local ref
    while IFS= read -r ref; do
        ref=${ref%$'\r'}
        case "$ref" in '' | *'<none>'*) continue ;; esac
        docker image inspect "$ref" >/dev/null 2>&1 || continue
        printf '%s\n' "$ref"
        return 0
    done < <(
        kp_image_ref "$(kp_folder)" backend 2>/dev/null
        docker image ls --format '{{.Repository}}:{{.Tag}}' keirekipro-backend 2>/dev/null
    )
    return 1
}

_kp_cl_backend_cache() { # <イメージ>
    local freed err
    docker volume inspect named-backend-cache >/dev/null 2>&1 || return 0
    if [ -z "$1" ]; then
        _kp_cl_say "backend のキャッシュ: backend のイメージが無いので確認しない"
        return
    fi
    err=$(mktemp "${TMPDIR:-/tmp}/kp-cleanup-XXXXXXXX") || return
    # スクリプトの内容を引数で渡す。Windows と macOS と Linux で、マウントできるパスの形が違うためである
    freed=$(docker run --rm --pull never --network none -u 0 --entrypoint sh \
        -v named-backend-cache:/cache "$1" -c "$(cat "$KP_CLEANUP_DIR/trim-go-cache.sh")" \
        trim-go-cache /cache "$KP_CL_CACHE_LIMIT_BYTES" 2>"$err" | tr -d '\r')
    if [[ "$freed" =~ ^[0-9]+$ ]]; then
        [ "$freed" -eq 0 ] || KP_CL_DOCKER_DELETED=1
        _kp_cl_say "backend のキャッシュ: $(_kp_cl_size "$freed")を削除した"
    else
        _kp_cl_fail "backend のキャッシュ: $(tail -n 3 "$err")"
    fi
    rm -f "$err"
}

_kp_cl_build_cache() {
    local out total
    if ! out=$(docker buildx prune -f --filter until=24h --max-used-space "$KP_CL_CACHE_LIMIT_BYTES" 2>&1); then
        _kp_cl_fail "ビルドのキャッシュ: $(printf '%s\n' "$out" | tail -n 3)"
        return
    fi
    total=$(printf '%s\n' "$out" | tr -d '\r' | awk '$1 == "Total:" { print $2 }' | tail -n 1)
    case "${total:-0B}" in
        0B) total=0MB ;;
        *) KP_CL_DOCKER_DELETED=1 ;;
    esac
    _kp_cl_say "ビルドのキャッシュ: ${total}を削除した"
}

# Docker のデータを保存しているディスクの使用量(バイト)を出す。読めなければ何も出さない
_kp_cl_docker_used() { # <イメージ>
    [ -n "$1" ] || return 0
    docker run --rm --pull never --network none --entrypoint df "$1" -B1 --output=used / 2>/dev/null \
        | tr -dc '0-9\n' | tail -n 1
}

_kp_cl_docker() {
    local image before after
    image=$(_kp_cl_tool_image) || image=
    before=$(_kp_cl_docker_used "$image")
    _kp_cl_volumes
    _kp_cl_images
    # 上のイメージの削除で、使うイメージが無くなることがある
    image=$(_kp_cl_tool_image) || image=
    _kp_cl_backend_cache "$image"
    _kp_cl_build_cache
    after=$(_kp_cl_docker_used "$image")
    [ "$KP_CL_DOCKER_DELETED" = 1 ] || return 0
    if [ -n "$before" ] && [ -n "$after" ] && [ "$after" -lt "$before" ]; then
        _kp_cl_say "Docker の使用量: $(_kp_cl_size "$before")から$(_kp_cl_size "$after")に減った"
    fi
}

_kp_cl_main() {
    local state stamp lock last now live
    state=$(kp_state_dir) || exit $?
    stamp="$state/cleanup-last-run"
    lock="$state/cleanup.lock"
    mkdir -p "$state" 2>/dev/null || _kp_die69 "[cleanup] $state を作成できない"

    now=$(date +%s)
    last=$(cat "$stamp" 2>/dev/null)
    [[ "$last" =~ ^[0-9]+$ ]] || last=0
    if [ $((now - last)) -lt "$KP_CL_INTERVAL_SECONDS" ]; then
        _kp_cl_say "前回の削除から1日が過ぎていないので、何も削除しない"
        _kp_cl_say "案内: 送らない"
        return 0
    fi

    if ! _kp_mkdir_once "$lock"; then
        if [ $((now - $(_kp_mtime "$lock"))) -le "$KP_CL_LOCK_STALE_SECONDS" ] || ! rmdir "$lock" 2>/dev/null \
            || ! _kp_mkdir_once "$lock"; then
            _kp_cl_say "ほかのセッションが削除を実行しているので、何も削除しない"
            _kp_cl_say "案内: 送らない"
            return 0
        fi
    fi
    # shellcheck disable=SC2064 # ロックの場所は、ここで決まった値を使う
    trap "rmdir '$lock' 2>/dev/null" EXIT

    if live=$(kp_live_folders 2>/dev/null); then
        _kp_cl_temp "$live"
    else
        _kp_cl_fail "worktree の一覧を取得できないので、一時ファイルを削除しない"
    fi

    if docker version --format '{{.Server.Version}}' >/dev/null 2>&1; then
        _kp_cl_docker
        # Docker に接続できなかったときは書かない。次の着手で Docker のデータを削除するためである
        printf '%s\n' "$now" >"$stamp"
    else
        _kp_cl_say "Docker に接続できないので、Docker のデータは削除しない"
    fi

    if [ "$KP_CL_DOCKER_DELETED" != 1 ]; then
        _kp_cl_say "案内: 送らない"
    elif _kp_cl_is_windows; then
        _kp_cl_say "案内: コマンドも送る"
    else
        _kp_cl_say "案内: 量だけ送る"
    fi
    return "$KP_CL_FAILED"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    _kp_cl_main
fi
