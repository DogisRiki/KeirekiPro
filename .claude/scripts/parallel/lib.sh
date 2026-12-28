#!/bin/bash
# =====================================================================
# 並行作業の記録の場所と枠の数え方と、品質チェックが通った記録の決まりをまとめた関数群(lib.sh)
#
# 読み込み方: スクリプトは `. "$(dirname "$0")/lib.sh"`、
#             フックは `. "$(dirname "$0")/../scripts/parallel/lib.sh"`。
# 記録は本体の .git/keirekipro-parallel/ の下に置き、時刻は UNIX 秒で持つ。
#   slots/<k>/owner.json   枠の持ち主(folder folder_key kind command started_at session_id)
#   sessions/<id>.json     セッションの記録(session-registry.sh が書く)
#   issues/<N>.json        Issueの記録(session.sh が書く)
# 品質チェックが通った記録は、作業フォルダの .claude/.state/gate-run-<領域>-<コマンド>.txt に置く
# (run-check.sh が書き、check-verify-before-stop.sh が読む)。
# この関数群は、コンテナを作らず、所有者に何も出さない(失敗の理由だけを標準エラーに出す)。
# git のリポジトリの外で呼ばれたときと、設定の値が正しくないときは、終了コード69で終わる。
#
# 前提: bash・perl(JSON::PP)・git・docker。jq には依存しない。
#   使う git のコマンドで最も新しいのは `git rev-parse --path-format=absolute`(git 2.31 以上)。
#   Windows では Git for Windows(Git Bash 同梱)がこれらを提供する。macOS / Linux は標準。
# 枠を取る関数は、セッションのIDを環境変数 KP_SESSION_ID(--session の値)から受け取る。
# =====================================================================

# Git Bash が / で始まる引数を Windows のパスに書き換えないようにする
export MSYS_NO_PATHCONV=1

# 枠の取り戻しの条件の、check の枠が古いとみなすまでの秒数
KP_CHECK_STALE_SECONDS=120

_kp_die69() {
    printf '%s\n' "$*" >&2
    exit 69
}

# 品質チェックが通った記録の1行目には、検査を始めたときの領域の中身の値を、2行目には、そのときのコミットを書く。更新時刻で比べると、検査の途中で直したファイルと、
# 検査のあとに消したファイルと名前を変えたファイルを、検査済みと取り違えるためである。
# コマンドごとに分けて書くのは、途中でファイルを直すと、前に動かしたコマンドが古い中身だけを
# 検査したままになるためである。

# 領域のファイルがある場所を、空白で区切って出す。知らない領域なら終了コード1
kp_area_paths() { # <領域>
    case "$1" in
        frontend | terraform) printf '%s\n' "$1" ;;
        backend) printf 'backend docker/backend\n' ;;
        *) return 1 ;;
    esac
}

# 領域を検査済みとするために通すコマンドを、1行に1つずつ出す。
# /verify-frontend /verify-backend /verify-terraform のコマンドと同じにする
kp_area_checks() { # <領域>
    case "$1" in
        frontend) printf 'pnpm run %s\n' format lint typecheck coverage ;;
        backend) printf 'make check\n' ;;
        terraform) printf '%s\n' 'terraform fmt -check -recursive' 'terraform validate' 'tflint --recursive' 'checkov -d .' ;;
        *) return 1 ;;
    esac
}

# コマンドの記録の場所(作業フォルダからの相対のパス)を出す
kp_area_record() { # <領域> <コマンド>
    printf '.claude/.state/gate-run-%s-%s.txt\n' "$1" "${2//[^A-Za-z0-9]/-}"
}

# 領域にいまあるファイル(git が除外するものを除く)の名前と中身から求めた、1つの値を出す。
# 名前と中身のどれかが変わると、値も変わる。求められなければ終了コード1
kp_area_fingerprint() ( # <作業フォルダ> <領域>
    cd "$1" || exit 1
    IFS=' ' read -r -a paths <<<"$(kp_area_paths "$2")"
    [ "${#paths[@]}" -gt 0 ] || exit 1
    files='' count=0 listed=0 hashes=''
    # 一覧の終わりの印に、ファイルの名前にならない // を足す。印が無ければ、git が途中で失敗している
    while IFS= read -r -d '' p; do
        if [ "$p" = // ]; then
            listed=1
        elif [ -f "$p" ]; then
            files+="$p"$'\n'
            count=$((count + 1))
        fi
    done < <(git ls-files -z --cached --others --exclude-standard -- "${paths[@]}" 2>/dev/null && printf '//\0')
    [ "$listed" = 1 ] || exit 1
    if [ "$count" -gt 0 ]; then
        hashes=$(printf '%s' "$files" | git hash-object --no-filters --stdin-paths 2>/dev/null) || exit 1
    fi
    printf '%s\n%s\n' "$files" "$hashes" | git hash-object --stdin
)

# 領域のいまの中身が、領域のコマンドのすべてに通っているか。1つでも通っていないか、値を求められなければ終了コード1
kp_area_verified() { # <作業フォルダ> <領域>
    local now cmd recorded
    now=$(kp_area_fingerprint "$1" "$2") || return 1
    while IFS= read -r cmd; do
        recorded=''
        IFS= read -r recorded 2>/dev/null <"$1/$(kp_area_record "$2" "$cmd")"
        [ "$recorded" = "$now" ] || return 1
    done < <(kp_area_checks "$2")
}

# 検査を始めたときからコミットが変わらないまま、領域の中身だけが変わっているか。
# 検査した変更を消すと、コミットしていない変更が無くなり、変更の有無だけでは気づけないので、記録と比べる。
# コミットが変わっていれば、main の取り込みやブランチの切り替えで中身が変わったことがあるので、終了コード1にする
kp_area_moved_since_check() { # <作業フォルダ> <領域>
    local head now='' cmd content commit
    head=$(git -C "$1" rev-parse --verify -q HEAD) || return 1
    while IFS= read -r cmd; do
        content='' commit=''
        { IFS= read -r content && IFS= read -r commit; } 2>/dev/null <"$1/$(kp_area_record "$2" "$cmd")"
        [ "$commit" = "$head" ] || continue
        [ -n "$now" ] || now=$(kp_area_fingerprint "$1" "$2") || return 0
        [ "$content" = "$now" ] || return 0
    done < <(kp_area_checks "$2")
    return 1
}

# 記録の置き場所(どの作業フォルダから呼んでも同じ)
kp_state_dir() {
    local common
    common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) \
        || _kp_die69 "git のリポジトリの外で呼ばれた"
    printf '%s/keirekipro-parallel\n' "${common//\\//}"
}

# 作業フォルダの最上位(区切りは /)
kp_folder() {
    local top
    top=$(git rev-parse --show-toplevel 2>/dev/null) \
        || _kp_die69 "git のリポジトリの外で呼ばれた"
    printf '%s\n' "${top//\\//}"
}

# パスを、記録の中で比べるための形にする(core.ignorecase が true のときだけ小文字にする)
_kp_norm_path() {
    if [ "$(git config --get core.ignorecase 2>/dev/null)" = true ]; then
        printf '%s' "$1" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'
    else
        printf '%s' "$1"
    fi
}

kp_folder_id() {
    local f
    f=$(kp_folder) || exit $?
    _kp_norm_path "$f"
    printf '\n'
}

# 鍵: kp_folder_id を git hash-object にかけた値の先頭12文字
kp_folder_key() {
    local id hash
    id=$(kp_folder_id) || exit $?
    hash=$(printf '%s' "$id" | git hash-object --stdin) || _kp_die69 "鍵を求められない"
    printf '%s\n' "${hash:0:12}"
}

# 本体フォルダ: 記録の置き場所がある git の共通ディレクトリ(.git)の親
kp_main_folder() {
    local state
    state=$(kp_state_dir) || exit $?
    state=$(dirname "$state")
    dirname "$state"
}

# パスを、core.ignorecase の値(先に1回だけ読んだもの)に合わせて比べる形にする
_kp_norm_with() { # <core.ignorecase の値> <パス>
    if [ "$1" = true ]; then
        printf '%s' "$2" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'
    else
        printf '%s' "$2"
    fi
}

# 残っている作業フォルダの一覧: git worktree list --porcelain の作業フォルダのうち、
# ディレクトリがあり bare でないものを、1行ずつ「<作業フォルダ><タブ><鍵>」で出す。
# 一覧を取れないとき(git worktree list が失敗したとき、いまの作業フォルダが一覧に無いとき)は、
# 何も出さずに終了コード2で終わる(残っている作業フォルダまで無くなったとみなさないため)。
kp_live_folders() {
    local me list paths p hash ic out="" found=0
    me=$(kp_folder_key) || exit $?
    list=$(git worktree list --porcelain 2>/dev/null) || return 2
    paths=$(printf '%s\n' "$list" | perl -e '
        my ($path, $bare);
        my $flush = sub { print "$path\n" if defined $path && !$bare; ($path, $bare) = (undef, 0) };
        while (my $line = <STDIN>) {
            chomp $line;
            if ($line =~ /\Aworktree (.+)\z/) { $flush->(); $path = $1 }
            elsif ($line eq "bare") { $bare = 1 }
        }
        $flush->();
    ') || return 2
    ic=$(git config --get core.ignorecase 2>/dev/null)
    while IFS= read -r p; do
        [ -n "$p" ] && [ -d "$p" ] || continue
        hash=$(_kp_norm_with "$ic" "$p" | git hash-object --stdin) || return 2
        out+="$p"$'\t'"${hash:0:12}"$'\n'
        [ "${hash:0:12}" = "$me" ] && found=1
    done <<<"$paths"
    [ "$found" = 1 ] || return 2
    printf '%s' "$out"
}

# 記録の作業フォルダが無くなったか: kp_folder_gone <作業フォルダ> <鍵> [<kp_live_folders の出力>]
# 残っている作業フォルダの一覧(kp_live_folders)に、記録の作業フォルダか鍵のどちらも当たらなければ、
# 無くなったとみなす(session.sh の prune と同じ判定)。一覧を3つ目の引数で渡せば、一覧を取り直さない。
# 終了コード: 0(無くなった)、1(残っている。作業フォルダも鍵も空のときも1)、2(一覧を取れない)。
kp_folder_gone() {
    local folder="${1:-}" key="${2:-}" live rc ic id p k
    [ -n "$folder" ] || [ -n "$key" ] || return 1
    if [ $# -ge 3 ]; then
        live=$3
    else
        live=$(kp_live_folders)
        rc=$?
        [ "$rc" = 69 ] && exit 69
        [ "$rc" = 0 ] || return 2
    fi
    # 一覧には必ずいまの作業フォルダが入るので、空の一覧では判定しない
    [ -n "$live" ] || return 2
    ic=$(git config --get core.ignorecase 2>/dev/null)
    id=$(_kp_norm_with "$ic" "$folder")
    while IFS=$'\t' read -r p k; do
        [ -n "$p" ] || [ -n "$k" ] || continue
        [ -n "$folder" ] && [ "$(_kp_norm_with "$ic" "$p")" = "$id" ] && return 1
        [ -n "$key" ] && [ "$k" = "$key" ] && return 1
    done <<<"$live"
    return 0
}

# JSON の1つのキーの値を出す。文字列と数はそのまま、真偽は true/false、配列と表は JSON で出す。
# キーが無ければ何も出さない。ファイルが無いか読めなければ終了コード1。
kp_json_get() {
    perl -MJSON::PP -e '
        my ($file, $key) = @ARGV;
        open my $fh, "<:raw", $file or exit 1;
        local $/; my $text = <$fh>; close $fh;
        my $d = eval { JSON::PP->new->utf8->decode($text) };
        exit 1 unless ref $d eq "HASH";
        my $v = $d->{$key};
        exit 0 unless defined $v;
        if (JSON::PP::is_bool($v)) { print $v ? "true" : "false" }
        elsif (ref $v) { print JSON::PP->new->utf8->canonical->encode($v) }
        else { utf8::encode($v) if utf8::is_utf8($v); print $v }
    ' -- "$1" "$2"
}

# JSON に書く。<キー>=<値> は文字列、<キー>:=<JSON> は数・配列などをそのまま書く。
# ファイルがあれば中身を残して書き足す。同じディレクトリの一時ファイルに書いてから名前を変える。
kp_json_write() {
    perl -MJSON::PP -e '
        my $file = shift;
        my $json = JSON::PP->new->utf8->canonical;
        my $d = {};
        if (open my $fh, "<:raw", $file) {
            local $/; my $text = <$fh>; close $fh;
            my $old = eval { $json->decode($text) };
            $d = $old if ref $old eq "HASH";
        }
        for my $kv (@ARGV) {
            if ($kv =~ /\A([^=:]+):=(.*)\z/s) {
                my ($k, $raw) = ($1, $2);
                my $v = eval { JSON::PP->new->utf8->allow_nonref->decode($raw) };
                die "kp_json_write: JSON として読めない値: $kv\n" if $@;
                $d->{$k} = $v;
            } elsif ($kv =~ /\A([^=]+)=(.*)\z/s) {
                my ($k, $v) = ($1, $2);
                utf8::decode($v);
                $d->{$k} = $v;
            } else {
                die "kp_json_write: <キー>=<値> の形でない: $kv\n";
            }
        }
        my $tmp = "$file.tmp.$$";
        open my $out, ">:raw", $tmp or die "kp_json_write: 書けない: $tmp: $!\n";
        print $out $json->encode($d), "\n";
        close $out or do { unlink $tmp; die "kp_json_write: 書けない: $tmp\n" };
        rename $tmp, $file or do { unlink $tmp; die "kp_json_write: 名前を変えられない: $file\n" };
    ' -- "$@"
}

# セッションのID: 渡された値か、いまの作業フォルダのセッションの記録のうち started_at がいちばん古いもの
kp_session_id() {
    if [ -n "${1:-}" ]; then
        printf '%s\n' "$1"
        return 0
    fi
    local state key
    state=$(kp_state_dir) || exit $?
    key=$(kp_folder_key) || exit $?
    [ -d "$state/sessions" ] || return 0
    perl -MJSON::PP -e '
        my ($dir, $key) = @ARGV;
        opendir my $dh, $dir or exit 0;
        my @found;
        for my $name (sort readdir $dh) {
            next unless $name =~ /\.json\z/;
            open my $fh, "<:raw", "$dir/$name" or next;
            local $/; my $text = <$fh>; close $fh;
            my $d = eval { JSON::PP->new->utf8->decode($text) };
            next unless ref $d eq "HASH";
            next unless defined $d->{folder_key} && $d->{folder_key} eq $key;
            next unless defined $d->{session_id} && length $d->{session_id};
            push @found, $d;
        }
        exit 0 unless @found;
        my ($first) = sort { ($a->{started_at} // 0) <=> ($b->{started_at} // 0)
                             or $a->{session_id} cmp $b->{session_id} } @found;
        my $id = $first->{session_id};
        utf8::encode($id) if utf8::is_utf8($id);
        print "$id\n";
    ' -- "$state/sessions" "$key"
}

# 設定の数(git config keirekipro.parallelSlots。無ければ1)
kp_slots() {
    local v
    v=$(git config --get keirekipro.parallelSlots 2>/dev/null)
    if [ -z "$v" ]; then
        printf '1\n'
        return 0
    fi
    case "$v" in
        *[!0-9]*) _kp_die69 "keirekipro.parallelSlots の値 $v は1以上の整数ではない" ;;
    esac
    v=$((10#$v))
    [ "$v" -ge 1 ] || _kp_die69 "keirekipro.parallelSlots の値 $(git config --get keirekipro.parallelSlots) は1以上の整数ではない"
    printf '%s\n' "$v"
}

# 埋まっている枠の番号を小さい順に出す
_kp_slot_numbers() {
    local d name
    for d in "$1"/slots/*/; do
        [ -d "$d" ] || continue
        name=$(basename "$d")
        case "$name" in
            '' | *[!0-9]*) continue ;;
        esac
        printf '%s\n' "$name"
    done | sort -n
}

# ファイルかディレクトリの更新時刻(UNIX 秒)
_kp_mtime() {
    perl -e 'my @s = stat $ARGV[0]; print @s ? $s[9] : 0' -- "$1"
}

# ディレクトリを1つ作る。すでにあれば終了コード1(錠と枠を、同時に取り合うプロセスのうち1つだけに渡すため)。
# mkdir のコマンドは使わない。Ubuntu 26.04 の mkdir(uutils coreutils 0.10.0)は、2つのプロセスが同時に
# 同じディレクトリを作ると、両方に成功を返すことがあるため。perl の mkdir はシステムコールを1回呼ぶだけなので、
# 同時に作っても成功するのは1つだけになる。
_kp_mkdir_once() {
    perl -e 'mkdir $ARGV[0] or exit 1' -- "$1"
}

# 枠を消す。持ち主の記録が <調べたときの中身> から変わっていれば、枠を残して終了コード1。
# 消してよいのは、持ち主の記録の名前を変えられたプロセスだけにする(返す側と取り戻す側が同時に消しても、成功するのは1つだけになる)。
# 枠のディレクトリは最後まで残す。先に動かすと、中身を確かめる間に、別のセッションが同じ番号の枠を取れてしまうためである
_kp_remove_slot() { # <枠のディレクトリ> <調べたときの中身。持ち主の記録が無い枠なら空>
    local owner="$1/owner.json" taken="$1/owner.json.taken.$$"
    if [ -z "$2" ] && [ ! -f "$owner" ]; then
        # 途中で落ちたプロセスが残した一時ファイルを消す。rmdir は、その間に持ち主の記録が書かれていれば失敗する
        rm -f "$owner".*
        rmdir "$1" 2>/dev/null
        return
    fi
    mv "$owner" "$taken" 2>/dev/null || return 1
    if [ "$(cat "$taken" 2>/dev/null)" != "$2" ]; then
        mv "$taken" "$owner" 2>/dev/null
        return 1
    fi
    rm -rf "$1"
}

_kp_write_owner() { # <枠のディレクトリ> <種類> <説明> <作業フォルダ> <鍵> <セッションのID>
    kp_json_write "$1/owner.json" folder="$4" folder_key="$5" kind="$2" command="$3" \
        started_at:="$(date +%s)" session_id="$6"
}

# 枠 k が取り戻しの条件に当たるかを確かめ、当たれば(ui なら枠のコンテナを消してから)取り戻す。
# 条件: check は始めて120秒より長く、枠のラベルの動いているコンテナが無いとき。
#       ui は持ち主のセッションの記録が無いときと、記録の作業フォルダが無くなっているとき(kp_folder_gone)。
#       ui の枠のコンテナを docker rm -f で消せなければ取り戻さない。
# 取り戻したら終了コード0。
_kp_reclaim_one() { # <記録の置き場所> <k>
    local state="$1" k="$2" dir owner kind started sid now ids before
    dir="$state/slots/$k"
    owner="$dir/owner.json"
    [ -d "$dir" ] || return 1
    now=$(date +%s)
    if [ -f "$owner" ]; then
        kind=$(kp_json_get "$owner" kind)
        started=$(kp_json_get "$owner" started_at)
        sid=$(kp_json_get "$owner" session_id)
    else
        # 枠を取った直後で持ち主をまだ書いていない枠。作った時刻で古さを決める
        kind=check
        started=$(_kp_mtime "$dir")
        sid=
    fi
    case "$started" in '' | *[!0-9]*) started=0 ;; esac
    before=$(cat "$owner" 2>/dev/null)
    case "$kind" in
        ui)
            # 持ち主のセッションの記録が残っていれば、記録の作業フォルダが無くなっているときだけ取り戻す
            # (サブシェルで呼ぶ: 終了コード69で exit しても取り戻しの錠を残さないため)
            if [ -n "$sid" ] && [ -f "$state/sessions/$sid.json" ]; then
                ( kp_folder_gone "$(kp_json_get "$state/sessions/$sid.json" folder)" \
                    "$(kp_json_get "$state/sessions/$sid.json" folder_key)" ) || return 1
            fi
            ids=$(docker ps -aq --filter "label=keirekipro.slot=$k" --filter label=keirekipro.kind=ui) || return 1
            if [ -n "$ids" ]; then
                # shellcheck disable=SC2086
                docker rm -f $ids >/dev/null || return 1
            fi
            ;;
        *)
            [ $((now - started)) -gt "$KP_CHECK_STALE_SECONDS" ] || return 1
            ids=$(docker ps -q --filter "label=keirekipro.slot=$k" --filter status=running) || return 1
            [ -z "$ids" ] || return 1
            ;;
    esac
    _kp_remove_slot "$dir" "$before"
}

# 錠を取る。15秒待っても取れなければ終了コード1。
# 待ち時間は、試した回数でなく経過した時間で測る。1回ごとに perl と date を起動するので、
# 回数で測ると、負荷の高い PC では15秒より大幅に長く待つためである
_kp_lock() {
    local lock="$1" since=$SECONDS mtime
    while ! _kp_mkdir_once "$lock"; do
        mtime=$(_kp_mtime "$lock")
        # 錠を作れなかったあとに持ち主が返したときは、更新時刻が0になる。古い錠とみなして消すと、
        # その間に別のプロセスが取り直した錠を消してしまうので、消さずに待って取り直す
        if [ "$mtime" != 0 ] && [ $(($(date +%s) - mtime)) -gt 60 ]; then
            # 消せないときに待ち続けないよう、下の待ち時間の判定に進む
            rm -rf "$lock" 2>/dev/null && continue
        fi
        # SECONDS は1秒より短い時間を切り捨てるので、差が15のときは、まだ15秒たっていないことがある
        [ $((SECONDS - since)) -le 15 ] || return 1
        sleep 0.1
    done
    return 0
}

# 取り戻しの条件に当たる枠をすべて取り戻す(設定の数より大きい番号の枠も対象にする)
kp_slot_reclaim() {
    local state k lock
    state=$(kp_state_dir) || exit $?
    [ -d "$state/slots" ] || return 0
    # 取り戻すセッションどうしが、同じ枠を同時に調べて消し合わないための錠
    lock="$state/slots/.reclaim.lock"
    _kp_lock "$lock" || return 1
    for k in $(_kp_slot_numbers "$state"); do
        _kp_reclaim_one "$state" "$k" || true
    done
    rmdir "$lock" 2>/dev/null
    return 0
}

# 1から設定の数までの順に枠を作り、作れた最初の番号を出す
_kp_try_slots() { # <記録の置き場所> <設定の数> <種類> <説明> <作業フォルダ> <鍵> <セッションのID>
    local k
    for ((k = 1; k <= $2; k++)); do
        if _kp_mkdir_once "$1/slots/$k"; then
            _kp_write_owner "$1/slots/$k" "$3" "$4" "$5" "$6" "$7" || {
                rm -rf "$1/slots/$k"
                return 1
            }
            printf '%s\n' "$k"
            return 0
        fi
    done
    return 1
}

# 枠を取る: kp_slot_acquire <種類 check|ui> <コマンドの説明>
# 取れたら枠の番号を出して終了コード0。取れなければ終了コード1。
kp_slot_acquire() {
    local kind="$1" desc="${2:-}" state n folder key sid k
    case "$kind" in
        check | ui) ;;
        *) _kp_die69 "枠の種類 $kind は check か ui ではない" ;;
    esac
    state=$(kp_state_dir) || exit $?
    n=$(kp_slots) || exit $?
    folder=$(kp_folder) || exit $?
    key=$(kp_folder_key) || exit $?
    sid=$(kp_session_id "${KP_SESSION_ID:-}") || exit $?
    mkdir -p "$state/slots" 2>/dev/null || _kp_die69 "記録の置き場所 $state/slots を作れない"

    # いまの作業フォルダが持つ ui の枠は、取り直したものとして同じ番号を返す
    if [ "$kind" = ui ]; then
        for k in $(_kp_slot_numbers "$state"); do
            [ "$(kp_json_get "$state/slots/$k/owner.json" kind)" = ui ] || continue
            [ "$(kp_json_get "$state/slots/$k/owner.json" folder_key)" = "$key" ] || continue
            _kp_write_owner "$state/slots/$k" "$kind" "$desc" "$folder" "$key" "$sid" || return 1
            printf '%s\n' "$k"
            return 0
        done
    fi

    _kp_try_slots "$state" "$n" "$kind" "$desc" "$folder" "$key" "$sid" && return 0
    kp_slot_reclaim || return 1
    _kp_try_slots "$state" "$n" "$kind" "$desc" "$folder" "$key" "$sid" && return 0
    return 1
}

# 枠を返す: 持ち主の作業フォルダがいまの作業フォルダのときだけ消す。消したら終了コード0。
kp_slot_release() {
    local k="$1" state key owner before
    state=$(kp_state_dir) || exit $?
    key=$(kp_folder_key) || exit $?
    owner="$state/slots/$k/owner.json"
    [ -f "$owner" ] || return 1
    before=$(cat "$owner" 2>/dev/null)
    [ "$(kp_json_get "$owner" folder_key)" = "$key" ] || return 1
    _kp_remove_slot "$state/slots/$k" "$before"
}

# 枠の持ち主の一覧: 埋まっている枠ごとに1行、タブ区切りで
#   <枠の番号> <作業フォルダ> <Issueの番号> <種類> <始めた時刻>
# を出す。Issueの番号は、Issueの記録の作業フォルダから引く(無ければ空)。
kp_slot_holders() {
    local state ic
    state=$(kp_state_dir) || exit $?
    [ -d "$state/slots" ] || return 0
    ic=$(git config --get core.ignorecase 2>/dev/null)
    perl -MJSON::PP -e '
        my ($state, $ic) = @ARGV;
        my $json = JSON::PP->new->utf8;
        sub load {
            open my $fh, "<:raw", $_[0] or return undef;
            local $/; my $text = <$fh>; close $fh;
            my $d = eval { $json->decode($text) };
            return ref $d eq "HASH" ? $d : undef;
        }
        sub norm { my $p = $_[0] // ""; $p =~ tr/A-Z/a-z/ if $ic eq "true"; $p }
        my %issue;
        my %updated;
        if (opendir my $dh, "$state/issues") {
            for my $name (sort readdir $dh) {
                next unless $name =~ /\.json\z/;
                my $d = load("$state/issues/$name") or next;
                my $f = norm($d->{folder});
                next unless length $f && defined $d->{issue};
                my $u = $d->{updated_at} // 0;
                next if exists $updated{$f} && $updated{$f} > $u;
                ($issue{$f}, $updated{$f}) = ($d->{issue}, $u);
            }
        }
        opendir my $sh, "$state/slots" or exit 0;
        my @nums = sort { $a <=> $b } grep { /\A[0-9]+\z/ && -d "$state/slots/$_" } readdir $sh;
        for my $k (@nums) {
            my $d = load("$state/slots/$k/owner.json") // {};
            my $started = $d->{started_at} // (stat "$state/slots/$k")[9];
            my $folder = $d->{folder} // "";
            my $n = $issue{norm($folder)} // "";
            my $line = join("\t", $k, $folder, $n, $d->{kind} // "", $started) . "\n";
            utf8::encode($line) if utf8::is_utf8($line);
            print $line;
        }
    ' -- "$state" "$ic"
}
