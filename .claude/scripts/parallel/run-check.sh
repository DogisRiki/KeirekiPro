#!/bin/bash
# =====================================================================
# 品質チェックのコマンドを1回きりのコンテナで動かすスクリプト(run-check.sh)
#
# 使い方: bash .claude/scripts/parallel/run-check.sh [--wait] <領域> <コマンド>...
#   <領域>     frontend / backend / terraform
#   <コマンド> 品質チェックのコマンド(例 pnpm run lint、make check、terraform fmt -check -recursive)
# 枠を取ってから、いまの作業フォルダを読み込んだ1回きりのコンテナ(docker compose -p keirekipro run)で
# コマンドを動かし、終わったら枠を返す。コマンドの中身は書き換えない。
#
# 終了コード: コマンドの終了コード、10(枠が埋まっていて待たなかった)、
#             69(検査の環境を用意できなかった)、75(待ちの上限に達した)。
# backend では、コマンドが終わったあとに、dind の中の名前のない Docker イメージを消す
# (消せなくても終了コードは変えない)。
# コンテナのイメージは、Dockerfile と Dockerfile が写すファイルの中身ごとに別の名前にし、
# 同じ中身のイメージが無いときだけ、動かす前に組み立てる(kp_image_ready)。
# 領域を検査済みとするために通すコマンド(lib.sh の kp_area_checks)が0で終わったときは、
# 検査を始めたときの領域の中身の値とコミットを、作業フォルダの .claude/.state/gate-run-<領域>-<コマンド>.txt に書く。
#
# 待ちの上限と取り直しの間隔(秒)は、環境変数 KP_WAIT_LIMIT_SECONDS(既定1800)と
# KP_WAIT_INTERVAL_SECONDS(既定5)で変えられる。
#
# 読み込んだ(source した)だけのときは本体の処理を動かさず、関数だけを使えるようにする(ui.sh と cleanup.sh が使う)。
# 前提: bash・perl(JSON::PP)・git・docker(Compose 2.24.0 以上)。jq には依存しない。
# =====================================================================

KP_RUN_CHECK_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=.claude/scripts/parallel/lib.sh
. "$KP_RUN_CHECK_DIR/lib.sh"

# コンテナの中のコマンドの前にすること(pnpm install、terraform init)が失敗したときの終了コード。
# コマンド自身の終了コード(69 を含む)と見分けるための値で、外に返すときは69に読み替える。
KP_PRE_FAIL_CODE=197

# 枠のボリュームを node の持ち物で用意する: kp_node_volume <ボリューム> <枠の番号> <作業フォルダ> <コンテナの中の場所>
# ボリュームが無ければ作り、同じ枠のラベルを付けた root の1回きりのコンテナで持ち主を node にする
# (イメージに無い場所のボリュームは root の持ち物になるため)。
# 失敗したら理由を KP_FRONTEND_ERROR に入れて終了コード1。
kp_node_volume() {
    local vol="$1" k="$2" folder="$3" dest="$4" err
    docker volume inspect "$vol" >/dev/null 2>&1 && return 0
    if ! err=$(docker volume create "$vol" 2>&1); then
        KP_FRONTEND_ERROR="ボリューム $vol を作れない: $err"
        return 1
    fi
    if ! (cd "$folder" && docker compose -p keirekipro -f compose.yaml run --rm --no-deps -T -u root \
        --label "keirekipro.slot=$k" -v "$vol:$dest" --entrypoint chown frontend node:node "$dest"); then
        # 持ち主を変えられなかったボリュームを残すと、次から作り直されないので消す
        docker volume rm "$vol" >/dev/null 2>&1
        KP_FRONTEND_ERROR="ボリューム $vol の持ち主を node にできない"
        return 1
    fi
    return 0
}

# frontend の準備: kp_frontend_prepare <枠の番号>
# いまの作業フォルダの最上位で呼ぶ。
# 1. 枠のボリューム kp-pnpm-store-<k> を kp_node_volume で用意する
# 2. コンテナに渡す引数を KP_FRONTEND_ARGS(配列)に、コンテナの中でコマンドの前にすること
#    (node_modules の印 .kp-lock-hash が lock と違えば pnpm install して印を書き直す。
#    install に失敗したら終了コード KP_PRE_FAIL_CODE)を KP_FRONTEND_PRE に入れる
# 失敗したら理由を KP_FRONTEND_ERROR に入れて終了コード1。
kp_frontend_prepare() {
    local k="$1" folder key vol hash
    KP_FRONTEND_ARGS=()
    KP_FRONTEND_PRE=
    KP_FRONTEND_ERROR=
    folder=$(kp_folder 2>&1) || { KP_FRONTEND_ERROR=$folder; return 1; }
    key=$(kp_folder_key 2>&1) || { KP_FRONTEND_ERROR=$key; return 1; }
    vol="kp-pnpm-store-$k"
    kp_node_volume "$vol" "$k" "$folder" /pnpm-store || return 1
    if [ ! -f "$folder/frontend/pnpm-lock.yaml" ] || [ ! -f "$folder/frontend/package.json" ]; then
        KP_FRONTEND_ERROR="frontend/pnpm-lock.yaml か frontend/package.json が無い"
        return 1
    fi
    hash=$(cat "$folder/frontend/pnpm-lock.yaml" "$folder/frontend/package.json" | git hash-object --stdin) || {
        KP_FRONTEND_ERROR="pnpm-lock.yaml と package.json の値を求められない"
        return 1
    }
    KP_FRONTEND_ARGS=(-v "kp-nm-$key:/home/node/app/node_modules" -v "$vol:/pnpm-store" -e "KP_LOCK_HASH=$hash")
    # shellcheck disable=SC2016 # コンテナの中の sh が展開する
    KP_FRONTEND_PRE='if [ "$(cat node_modules/.kp-lock-hash 2>/dev/null)" != "$KP_LOCK_HASH" ]; then pnpm install --frozen-lockfile --store-dir /pnpm-store || exit '"$KP_PRE_FAIL_CODE"'; printf %s "$KP_LOCK_HASH" >node_modules/.kp-lock-hash || exit '"$KP_PRE_FAIL_CODE"'; fi'
    return 0
}

_kp_rc_fail69() {
    printf '[parallel] 検査できない: %s\n' "$*"
    exit 69
}

# Dockerfile と、Dockerfile がイメージに写すファイルを、作業フォルダからの相対のパスで1行に1つずつ出す。
# 写すファイルを読み取れない書き方(ADD、フォルダ、ワイルドカード、変数、JSON の形、ビルドのときだけ読み込む --mount)があれば、
# 古いイメージで検査しないように、標準エラーに理由を出して終了コード1
kp_image_inputs() { # <作業フォルダ> <領域>
    perl -e '
        my ($folder, $file) = @ARGV;
        open my $fh, "<:raw", "$folder/$file" or die "$file を読めない\n";
        my @files = ($file);
        my $inst = "";
        while (my $line = <$fh>) {
            $line =~ s/\r?\n\z//;
            next if $line =~ /\A\s*(?:#|\z)/;
            $inst .= $line;
            next if $inst =~ s/\\\s*\z/ /;
            my ($name, $rest) = $inst =~ /\A\s*(\S+)\s*(.*?)\s*\z/;
            $inst = "";
            my $bad = sub { die "$file の $name が写すファイルを読み取れない: $name $rest\n" };
            $bad->() if uc $name eq "ADD";
            if (uc $name eq "RUN") {
                for my $mount ($rest =~ /--mount=(\S+)/g) {
                    $bad->() unless $mount =~ /\bfrom=/ || $mount =~ /\btype=(?:cache|secret|ssh|tmpfs)\b/;
                }
            }
            next unless uc $name eq "COPY";
            my ($from, @args) = (0);
            for my $arg (split " ", $rest) {
                if (!@args && $arg =~ /\A--/) { $from = 1 if $arg =~ /\A--from=/ } else { push @args, $arg }
            }
            next if $from;
            pop @args;
            $bad->() unless @args;
            for my $src (@args) {
                $bad->() if $src =~ /[^A-Za-z0-9._\/-]/ || !-f "$folder/$src";
                push @files, $src;
            }
        }
        print map { "$_\n" } @files;
    ' -- "$1" "docker/$2/Dockerfile"
}

# 領域のイメージの名前を出す。Dockerfile か、写すファイルの中身が変わると、名前も変わる。
# 求められなければ、標準エラーに理由を出して終了コード1
kp_image_ref() { # <作業フォルダ> <領域>
    local files hashes hash
    files=$(kp_image_inputs "$1" "$2") || return 1
    hashes=$(cd "$1" && printf '%s\n' "$files" | git hash-object --no-filters --stdin-paths) || return 1
    hash=$(printf '%s\n%s\n' "$files" "$hashes" | git hash-object --stdin) || return 1
    printf 'keirekipro-%s:kp-%s\n' "$2" "${hash:0:12}"
}

# どの作業フォルダでも使わなくなった、領域の品質チェックのイメージを消す。
# <1つを消す関数> を渡すと、消すイメージの名前を渡してその関数を呼ぶ(cleanup.sh が、消した数と失敗を数える)。
# 渡さないときは、消せなくても検査の合否は変わらず、次に組み立てたときにまた消すので、何も出さない。
# 作業フォルダの一覧を取れないときは、何も消さずに終了コード0
kp_image_prune() { # <領域> [<1つを消す関数>]
    local live folder _ ref keep=' '
    live=$(kp_live_folders 2>/dev/null) || return 0
    while IFS=$'\t' read -r folder _; do
        keep+="$(kp_image_ref "$folder" "$1" 2>/dev/null) "
    done <<<"$live"
    while IFS= read -r ref; do
        ref=${ref%$'\r'}
        case "$ref" in "keirekipro-$1:kp-"*) ;; *) continue ;; esac
        case "$keep" in *" $ref "*) continue ;; esac
        if [ -n "${2:-}" ]; then "$2" "$ref"; else docker image rm "$ref" >/dev/null 2>&1; fi
    done < <(docker image ls --format '{{.Repository}}:{{.Tag}}' "keirekipro-$1" 2>/dev/null)
    return 0
}

# 領域のイメージを用意する: いまの作業フォルダの最上位で呼ぶ。
# compose.yaml が読む環境変数 KP_IMAGE_<領域> に名前を入れ、同じ名前のイメージが無ければ組み立てる。
# 1つの名前を使い回すと、中身の違う Dockerfile を持つ別の作業フォルダのイメージと取り違えるので、名前を分ける。
kp_image_ready() { # <領域>
    local ref out var
    ref=$(kp_image_ref . "$1" 2>&1) || _kp_rc_fail69 "イメージの名前を求められない: $ref"
    var="KP_IMAGE_$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')"
    export "$var=$ref"
    docker image inspect "$ref" >/dev/null 2>&1 && return 0
    printf '[parallel] Dockerfile か、Dockerfile が写すファイルに合うイメージが無いので、組み立てる: %s\n' "$ref"
    out=$(docker compose -p keirekipro -f compose.yaml build "$1" 2>&1) \
        || _kp_rc_fail69 "イメージ $ref を組み立てられない: $(printf '%s\n' "$out" | tail -n 40)"
    kp_image_prune "$1"
}

_kp_rc_print_holders() { # <設定の数>
    local n="$1" now k folder issue kind started label
    now=$(date +%s)
    # タブは IFS の空白の扱いで続いた区切りが1つにまとまり、空の欄(Issueの番号が無いとき)が消える。
    # 空白でない区切り(\037)に替えてから読み、空の欄を保つ
    while IFS=$'\037' read -r k folder issue kind started; do
        [ -n "$k" ] || continue
        case "$started" in '' | *[!0-9]*) started=$now ;; esac
        if [ -n "$issue" ]; then label="#$issue"; else label="Issue不明"; fi
        printf '[parallel] 順番待ち: 設定の数 %s の枠を、%s(%s、%s、%s分前から)が使っている\n' \
            "$n" "$label" "$folder" "$kind" "$(((now - started) / 60))"
    done < <(kp_slot_holders 2>/dev/null | tr '\t' '\037')
}

# 秒の環境変数を読む(1以上の整数でなければ既定の値)
_kp_rc_seconds() { # <値> <既定の値>
    case "$1" in
        '' | *[!0-9]*) printf '%s\n' "$2" ;;
        *) if [ "$((10#$1))" -ge 1 ]; then printf '%s\n' "$((10#$1))"; else printf '%s\n' "$2"; fi ;;
    esac
}

# 枠を取れるまで待ち、取れた枠の番号を、呼び出し元の local の k に入れる。
# 番号を標準出力で返すと、呼び出し元が $(...) で受けることになり、この関数の exit がサブシェルだけを終わらせるので、変数で返す。
# 枠が埋まっていれば、使っている人を1回だけ出す。待たないときは終了コード10で、待ちの上限に達したら75で終わる
_kp_rc_wait_slot() { # <待つなら1> <設定の数> <検査できないときに理由を渡して呼ぶ関数> <kp_slot_acquire の引数>...
    local wait="$1" n="$2" fail="$3" out rc limit interval waited_from told=0
    shift 3
    limit=$(_kp_rc_seconds "${KP_WAIT_LIMIT_SECONDS:-}" 1800)
    interval=$(_kp_rc_seconds "${KP_WAIT_INTERVAL_SECONDS:-}" 5)
    waited_from=$(date +%s)
    while :; do
        out=$(kp_slot_acquire "$@" 2>&1)
        rc=$?
        if [ "$rc" = 0 ]; then
            k=${out##*$'\n'}
            case "$k" in
                '' | *[!0-9]*) "$fail" "枠の番号を読めない: $out" ;;
            esac
            return 0
        fi
        [ "$rc" = 69 ] && "$fail" "$out"
        if [ "$told" = 0 ]; then
            _kp_rc_print_holders "$n"
            told=1
        fi
        [ "$wait" = 1 ] || exit 10
        if [ $(($(date +%s) - waited_from)) -ge "$limit" ]; then
            printf '[parallel] 待ちの上限(%s秒)に達した。待っていた枠:\n' "$limit"
            _kp_rc_print_holders "$n"
            exit 75
        fi
        sleep "$interval"
    done
}

_kp_rc_release() {
    if [ -n "${KP_RC_SLOT:-}" ]; then
        (kp_slot_release "$KP_RC_SLOT") >/dev/null 2>&1
        KP_RC_SLOT=
    fi
}

kp_run_check_main() {
    set -u
    local wait=0 area service folder key n out rc main k
    local -a args
    local pre script record='' content='' commit=''

    if [ "${1:-}" = --wait ]; then
        wait=1
        shift
    fi
    area="${1:-}"
    shift || true
    case "$area" in
        frontend | backend | terraform) service=$area ;;
        *) _kp_rc_fail69 "領域 '$area' は frontend backend terraform のどれでもない(使い方: run-check.sh [--wait] <領域> <コマンド>...)" ;;
    esac
    [ $# -ge 1 ] || _kp_rc_fail69 "コマンドが無い(使い方: run-check.sh [--wait] <領域> <コマンド>...)"

    folder=$(kp_folder 2>&1) || _kp_rc_fail69 "$folder"
    cd "$folder" || _kp_rc_fail69 "作業フォルダ $folder に移れない"
    key=$(kp_folder_key 2>&1) || _kp_rc_fail69 "$key"
    n=$(kp_slots 2>&1) || _kp_rc_fail69 "$n"

    # backend は Testcontainers が使う本体のプロジェクトの dind が動いているかを確かめ、止まっていれば起こす
    if [ "$area" = backend ]; then
        out=$(docker compose -p keirekipro ps --status running -q dind 2>&1) \
            || _kp_rc_fail69 "dind が動いているかを確かめられない: $out"
        if [ -z "$out" ]; then
            main=$(kp_main_folder 2>&1) || _kp_rc_fail69 "$main"
            docker compose -p keirekipro --project-directory "$main" -f "$main/compose.yaml" up -d dind \
                || _kp_rc_fail69 "本体のプロジェクトの dind を起こせない"
        fi
    fi

    _kp_rc_wait_slot "$wait" "$n" _kp_rc_fail69 check "$area $*"
    KP_RC_SLOT=$k
    # 途中で止められても枠を返す
    trap '_kp_rc_release' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP

    # config -q は Docker が動いていなくても通るので、つながるかは別に確かめる
    if ! out=$(docker version --format '{{.Server.Version}}' 2>&1); then
        # 空の行(サーバーの版の欄)を除き、エラーの文を1行にする
        out=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tr '\n' ' ')
        _kp_rc_fail69 "Docker につながらない: ${out% }"
    fi
    out=$(docker compose -p keirekipro -f compose.yaml config -q 2>&1) \
        || _kp_rc_fail69 "compose の読み込みに失敗した: $out"
    kp_image_ready "$area"
    args=()
    pre=
    case "$area" in
        frontend)
            kp_frontend_prepare "$k" || _kp_rc_fail69 "$KP_FRONTEND_ERROR"
            local workers=$((8 / n))
            [ "$workers" -ge 1 ] || workers=1
            args=("${KP_FRONTEND_ARGS[@]}" -e "VITEST_MAX_WORKERS=$workers")
            pre=$KP_FRONTEND_PRE
            ;;
        terraform)
            args=(-v "kp-tf-plugins-$k:/tf-plugin-cache" -e "TF_PLUGIN_CACHE_DIR=/tf-plugin-cache")
            # init したときの lock の写しと、いまの lock が違えば、init し直す
            pre="cmp -s .terraform.lock.hcl .terraform/.kp-lock || { terraform init -backend=false -input=false && cp .terraform.lock.hcl .terraform/.kp-lock; } || exit $KP_PRE_FAIL_CODE"
            ;;
    esac
    # 検査の途中で直したファイルを検査済みとしないように、検査を始める前の中身の値とコミットを控える
    if kp_area_checks "$area" | grep -qxF -- "$*"; then
        record=$(kp_area_record "$area" "$*")
        content=$(kp_area_fingerprint "$folder" "$area") || content=''
        commit=$(git -C "$folder" rev-parse --verify -q HEAD) || commit=''
    fi
    # shellcheck disable=SC2016 # コンテナの中の sh が展開する
    script="${pre:+$pre; }"'exec "$@"'
    docker compose -p keirekipro -f compose.yaml run --rm --no-deps -T \
        --label "keirekipro.slot=$k" --label "keirekipro.folder=$key" \
        ${args[@]+"${args[@]}"} --entrypoint sh "$service" -c "$script" -- "$@"
    rc=$?

    _kp_rc_release
    # backend は、コマンドの成否によらず、テストが dind の中に残した名前のないイメージを消す。
    # 消せなくてもコマンドの終了コードは変えない(品質チェックの合否は変えない)
    if [ "$area" = backend ]; then
        if ! out=$(docker compose -p keirekipro -f compose.yaml exec -T dind docker image prune -f 2>&1); then
            out=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tr '\n' ' ')
            printf '[parallel] dind の中の名前のないイメージを消せなかった: %s\n' "${out% }"
        fi
    fi
    if [ "$rc" = "$KP_PRE_FAIL_CODE" ] && [ -n "$pre" ]; then
        printf '[parallel] 検査できない: コンテナの中の準備(%s)に失敗した\n' \
            "$([ "$area" = frontend ] && echo 'pnpm install' || echo 'terraform init')"
        rc=69
    fi

    if [ "$rc" = 0 ] && [ -n "$record" ]; then
        if [ -n "$content" ]; then
            mkdir -p "$folder/.claude/.state" && printf '%s\n%s\n' "$content" "$commit" >"$folder/$record"
        else
            printf '[parallel] %s のファイルの中身の値を求められないので、検査が通った記録を書かない\n' "$area"
        fi
    fi
    exit "$rc"
}

# 読み込まれただけ(source)のときは本体の処理を動かさない
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    kp_run_check_main "$@"
fi
