#!/bin/bash
# =====================================================================
# cleanup.sh と trim-go-cache.sh のテスト
#
# 実行: bash .claude/scripts/cleanup/tests/test-cleanup.sh
# 場面を選んで実行する: KP_TEST_CASE='t_volumes t_images' bash .claude/scripts/cleanup/tests/test-cleanup.sh
# 選ばないときは、場面を4つに分けて同時に実行する。
# 一時的な git のリポジトリと worktree を作り、その中で cleanup.sh を呼ぶ。
# 削除する一時フォルダは、環境変数でテスト用のフォルダに差し替える。
# docker は、呼ばれた引数を記録するだけのプログラム(PATH の先頭に置く)に差し替える。
# 前提: bash・perl・git と、GNU の find と touch。ホストの Git Bash か Linux で実行する。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR CLAUDE_CODE_TMPDIR

SCRIPTS="$(cd "$(dirname "$0")/../.." && pwd)"
REPO="$(cd "$SCRIPTS/../.." && pwd)"
CLEANUP="$SCRIPTS/cleanup/cleanup.sh"
TRIM="$SCRIPTS/cleanup/trim-go-cache.sh"

if [ -z "${KP_TEST_CASE:-}" ]; then
    mapfile -t CASES < <(sed -n 's/^run_test .* \(t_[a-z_]*\)$/\1/p' "$0")
    OUT_DIR=$(mktemp -d)
    trap 'rm -rf "$OUT_DIR"' EXIT
    for n in 0 1 2 3; do
        group=
        for ((i = n; i < ${#CASES[@]}; i += 4)); do group+="${CASES[i]} "; done
        (
            KP_TEST_CASE=$group bash "$0" >"$OUT_DIR/$n" 2>&1
            echo $? >"$OUT_DIR/$n.rc"
        ) &
    done
    wait
    cat "$OUT_DIR"/[0-3]
    [ "$(cat "$OUT_DIR"/*.rc | tr -d '\n')" = 0000 ] && [ "$(cat "$OUT_DIR"/[0-3] | grep -c '^ok: ')" = "${#CASES[@]}" ]
    exit
fi

TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# FAKE_DOWN       設定すると、どの呼び出しも Docker に接続できないときのように失敗する
# FAKE_VOLUMES    ボリュームの名前を1行に1つずつ書いたファイル
# FAKE_BROKEN     削除に失敗するイメージの名前
# FAKE_IMAGES     「<名前> <作成日時> <ラベル keirekipro.temp。無ければ -> <compose のプロジェクト>」を1行に1つずつ書いたファイル
# FAKE_INUSE      使用中のボリュームとイメージの名前を空白で並べたもの
# FAKE_FREED      backend のキャッシュで減ったバイト数。error なら失敗する
# FAKE_TOTAL      ビルドのキャッシュで減った量
# FAKE_DANGLING   名前の無いイメージの数
mkdir -p "$TMP_ROOT/bin"
cat >"$TMP_ROOT/bin/docker" <<'EOF'
#!/bin/bash
printf '%s\n' "${*//$'\n'/ }" >>"$FAKE_LOG"
if [ -n "${FAKE_DOWN:-}" ]; then
    echo "Cannot connect to the Docker daemon" >&2
    exit 1
fi
inuse() { case " ${FAKE_INUSE:-} " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
drop() { grep -vE "^$2( |\$)" "$1" >"$1.new"; mv "$1.new" "$1"; }
case "$1 $2" in
    "volume ls") cat "$FAKE_VOLUMES" ;;
    "volume rm")
        if inuse "$3"; then echo "remove $3: volume is in use" >&2; exit 1; fi
        drop "$FAKE_VOLUMES" "$3"
        ;;
    "image ls")
        # 最後の引数が名前だけのときは、その名前のイメージだけを出す
        case "${*: -1}" in keirekipro-*) name=${*: -1} ;; *) name= ;; esac
        awk -v name="$name" 'name == "" || index($1, name ":") == 1 { print $1 }' "$FAKE_IMAGES"
        ;;
    "image inspect")
        name=${*: -1}
        line=$(grep -E "^$name " "$FAKE_IMAGES") || exit 1
        read -r _ created label project <<<"$line"
        [ "$3" != -f ] || echo "$created|${label#-}|${project:-}"
        ;;
    "image rm")
        if inuse "$3"; then echo "conflict: container 123 is using its referenced image" >&2; exit 1; fi
        if [ "$3" = "${FAKE_BROKEN:-}" ]; then echo "disk error" >&2; exit 1; fi
        drop "$FAKE_IMAGES" "$3"
        ;;
    "image prune")
        for ((i = 0; i < ${FAKE_DANGLING:-0}; i++)); do echo "deleted: sha256:$i"; done
        echo "Total reclaimed space: 0B"
        ;;
    "run --rm")
        case "$*" in
            *trim-go-cache*)
                if [ "${FAKE_FREED:-0}" = error ]; then echo "trim failed" >&2; exit 1; fi
                echo "${FAKE_FREED:-0}"
                ;;
            *) printf '     Used\n%s\n' "$(cat "$FAKE_USED")"; echo 60000000000 >"$FAKE_USED" ;;
        esac
        ;;
    "buildx prune") printf 'ID\tRECLAIMABLE\nTotal:\t%s\n' "${FAKE_TOTAL:-0B}" ;;
esac
exit 0
EOF
chmod +x "$TMP_ROOT/bin/docker"
export PATH="$TMP_ROOT/bin:$PATH"
export FAKE_LOG="$WORK/docker.log" FAKE_VOLUMES="$WORK/volumes" FAKE_IMAGES="$WORK/images" FAKE_USED="$WORK/used"

MAIN_DIR="$WORK/RepoMain"
WT_DIR="$WORK/RepoWT"
git init -q "$MAIN_DIR"
git -C "$MAIN_DIR" checkout -q -B main
mkdir -p "$MAIN_DIR/docker"
for area in frontend backend terraform; do
    mkdir -p "$MAIN_DIR/docker/$area"
    printf 'FROM scratch\n# %s\n' "$area" >"$MAIN_DIR/docker/$area/Dockerfile"
done
git -C "$MAIN_DIR" add .
git -C "$MAIN_DIR" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q -m seed
git -C "$MAIN_DIR" worktree add -q "$WT_DIR" -b feat/wt
STATE="$MAIN_DIR/.git/keirekipro-parallel"

# shellcheck source=.claude/scripts/parallel/lib.sh
key_of() { (cd "$1" && . "$SCRIPTS/parallel/lib.sh" && kp_folder_key); }
# shellcheck source=.claude/scripts/parallel/run-check.sh
image_of() { (cd "$1" && . "$SCRIPTS/parallel/run-check.sh" && kp_image_ref "$1" "$2"); }

PASS=0
FAIL=0
die() { echo "  $*"; return 1; }

fresh() { touch -d '20 days' "$@"; }

# 場面ごとに、一時フォルダと docker の状態を作り直す
reset() {
    rm -rf "$TMP_ROOT/temp" "$STATE"
    mkdir -p "$TMP_ROOT/temp"
    export TEMP="$WORK/temp" TMPDIR="$TMP_ROOT/temp"
    case "$(uname -s)" in
        MINGW* | MSYS*) CLAUDE_TMP="$TMP_ROOT/temp/claude" ;;
        *) CLAUDE_TMP="$TMP_ROOT/temp/claude-$(id -u)" ;;
    esac
    mkdir -p "$CLAUDE_TMP"
    : >"$FAKE_LOG"
    : >"$FAKE_VOLUMES"
    echo 90000000000 >"$FAKE_USED"
    printf '%s 2026-01-01T00:00:00Z\n' "$(image_of "$WT_DIR" backend)" >"$FAKE_IMAGES"
    # ctime は変更できないので、プログラムの現在の時刻を20日進めて、古いファイルを作る
    KP_CLEANUP_NOW=$(($(date +%s) + 20 * 86400))
    export KP_CLEANUP_NOW
    unset FAKE_DOWN FAKE_BROKEN FAKE_INUSE FAKE_FREED FAKE_TOTAL FAKE_DANGLING
}

run() { # <worktree>
    OUT=$(cd "$1" && bash "$CLEANUP" 2>&1)
    RC=$?
}

has() { case "$OUT" in *"$1"*) return 0 ;; *) die "出力に「$1」が無い: $OUT" ;; esac; }

t_temp_old_only() {
    local s="$CLAUDE_TMP/proj/old-session" m="$CLAUDE_TMP/proj2/mixed"
    mkdir -p "$s/scratchpad/sub" "$m/scratchpad/old-dir" "$m/scratchpad/new-dir" "$TMP_ROOT/temp/kp-old" "$TMP_ROOT/temp/kp-new"
    echo a >"$s/scratchpad/sub/a.html"
    echo a >"$m/scratchpad/old.txt"
    echo a >"$m/scratchpad/old-dir/a"
    echo a >"$m/scratchpad/new-dir/old.txt"
    echo a >"$CLAUDE_TMP/loose.md"
    echo a >"$TMP_ROOT/temp/kp-old/a"
    echo a >"$TMP_ROOT/temp/kp-new/a"
    fresh "$m/scratchpad/new.mp4" "$m/scratchpad/new-dir/new.txt" "$TMP_ROOT/temp/kp-new/a"
    run "$WT_DIR"
    [ "$RC" = 0 ] || die "終了コード $RC: $OUT" || return 1
    [ ! -e "$CLAUDE_TMP/proj" ] || die "古いセッションのフォルダが残った" || return 1
    [ ! -e "$CLAUDE_TMP/loose.md" ] && [ ! -e "$TMP_ROOT/temp/kp-old" ] || die "古いファイルが残った" || return 1
    [ ! -e "$m/scratchpad/old.txt" ] && [ ! -e "$m/scratchpad/old-dir" ] && [ ! -e "$m/scratchpad/new-dir/old.txt" ] \
        || die "新しいファイルがあるセッションの、古いファイルが残った" || return 1
    [ -f "$m/scratchpad/new.mp4" ] && [ -f "$m/scratchpad/new-dir/new.txt" ] && [ -f "$TMP_ROOT/temp/kp-new/a" ] \
        || die "新しいファイルを削除した" || return 1
    has "一時ファイル: 6個(約"
}

t_temp_extracted_kept() {
    local f="$CLAUDE_TMP/proj/s/package.json"
    unset KP_CLEANUP_NOW
    mkdir -p "${f%/*}"
    echo a >"$f"
    touch -d '2020-01-01' "$f" "${f%/*}"
    run "$WT_DIR"
    [ -f "$f" ] || die "今日展開した、更新日時の古いファイルを削除した: $OUT"
}

t_temp_unknown_kept() {
    mkdir -p "$TMP_ROOT/temp/tmp.AbCdEfGhIj" "$TMP_ROOT/temp/akp-x"
    echo a >"$TMP_ROOT/temp/memo.html"
    run "$WT_DIR"
    [ -d "$TMP_ROOT/temp/tmp.AbCdEfGhIj" ] && [ -d "$TMP_ROOT/temp/akp-x" ] && [ -f "$TMP_ROOT/temp/memo.html" ] \
        || die "Claude が作成したと判別できないものを削除した"
}

t_temp_link_target_kept() {
    local unit="$CLAUDE_TMP/proj/linked"
    mkdir -p "$TMP_ROOT/outside" "$unit"
    echo keep >"$TMP_ROOT/outside/keep.txt"
    if command -v cygpath >/dev/null 2>&1; then
        MSYS2_ARG_CONV_EXCL='*' cmd /c mklink /J "$(cygpath -w "$unit/link")" "$(cygpath -w "$TMP_ROOT/outside")" >/dev/null \
            || die "リンクを作れない" || return 1
    else
        ln -s "$TMP_ROOT/outside" "$unit/link"
    fi
    run "$WT_DIR"
    [ ! -e "$unit" ] || die "リンクを含む古いフォルダが残った: $OUT" || return 1
    [ -f "$TMP_ROOT/outside/keep.txt" ] || die "リンクの先のファイルを削除した"
}

t_temp_readonly_deleted() {
    local unit="$CLAUDE_TMP/proj/ro"
    mkdir -p "$unit/mod"
    echo a >"$unit/mod/a.go"
    chmod a-w "$unit/mod/a.go" "$unit/mod"
    run "$WT_DIR"
    [ ! -e "$unit" ] || die "書き込みを禁止した古いフォルダが残った: $OUT"
}

t_temp_worktree_kept() {
    local wt="$CLAUDE_TMP/proj/session/wt"
    # macOS の /tmp は /private/tmp へのリンクで、git はリンクの先のパスを出す。Git Bash ではリンクを作れない
    if ! command -v cygpath >/dev/null 2>&1; then
        rm -rf "$TMP_ROOT/temp-real"
        mv "$TMP_ROOT/temp" "$TMP_ROOT/temp-real"
        ln -s temp-real "$TMP_ROOT/temp"
    fi
    # git に渡すパスは、Windows ではドライブ文字の形にする
    git -C "$MAIN_DIR" worktree add -q "$WORK${wt#"$TMP_ROOT"}" -b feat/in-temp || die "worktree を作成できない" || return 1
    run "$WT_DIR"
    local kept=1
    [ -f "$wt/.git" ] || kept=0
    git -C "$MAIN_DIR" worktree remove --force "$WORK${wt#"$TMP_ROOT"}" 2>/dev/null
    git -C "$MAIN_DIR" worktree prune
    git -C "$MAIN_DIR" branch -q -D feat/in-temp
    [ "$kept" = 1 ] || die "登録されている worktree を削除した"
}

t_volumes() {
    printf '%s\n' "kp-nm-$(key_of "$MAIN_DIR")" "kp-nm-$(key_of "$WT_DIR")" kp-nm-000000000000 kp-nm-111111111111 \
        kp-nm-other named-db-data my-kp-nm-222222222222 >"$FAKE_VOLUMES"
    export FAKE_INUSE=kp-nm-111111111111
    run "$WT_DIR"
    [ "$RC" = 1 ] || die "削除できないボリュームがあるのに終了コードが $RC" || return 1
    [ "$(tr '\n' ' ' <"$FAKE_VOLUMES")" = "kp-nm-$(key_of "$MAIN_DIR") kp-nm-$(key_of "$WT_DIR") kp-nm-111111111111 kp-nm-other named-db-data my-kp-nm-222222222222 " ] \
        || die "残ったボリュームが違う: $(cat "$FAKE_VOLUMES")" || return 1
    has "ボリューム: 1個" && has "削除に失敗: ボリューム kp-nm-111111111111" && has "ビルドのキャッシュ"
}

t_images() {
    local now was=2026-01-01T00:00:00Z
    now=$(date -u +%Y-%m-%dT%H:%M:%S.123456789Z)
    {
        echo "keirekipro-terraform:kp-000000000000 $now"
        echo "$(image_of "$MAIN_DIR" terraform) 2026-01-01T00:00:00Z"
        echo "keirekipro-backend:latest 2026-01-01T00:00:00Z"
        echo "keirekipro-frontend:kp-111111111111 $was"
        echo "keirekipro-frontend:kp-222222222222 $was"
        echo "kp-old-tests:local 2026-01-01T00:00:00.1Z 1"
        echo "kp-old-compose:latest $was - keirekipro"
        echo "kp-ci-tool-gpg:local $was"
        echo "kp-new-tests:local $now 1"
        echo "kp-used-tests:local $was 1"
        echo "kp-unknown-date:local 0001-01-01T00:00:00Z 1"
        echo "kp-blog-web:latest $was"
        echo "kp-blog-api:latest $was - blog"
        echo "other-app:latest 2026-01-01T00:00:00Z"
        echo "example/kp-app:latest 2026-01-01T00:00:00Z"
    } >>"$FAKE_IMAGES"
    export FAKE_INUSE='kp-used-tests:local keirekipro-frontend:kp-111111111111' FAKE_BROKEN=keirekipro-frontend:kp-222222222222 FAKE_DANGLING=2
    run "$WT_DIR"
    [ "$RC" = 1 ] || die "終了コード $RC: $OUT" || return 1
    local left
    left=$(awk '{ print $1 }' "$FAKE_IMAGES" | sort | tr '\n' ' ')
    [ "$left" = "$(printf '%s\n' "$(image_of "$WT_DIR" backend)" "$(image_of "$MAIN_DIR" terraform)" keirekipro-backend:latest \
        keirekipro-frontend:kp-111111111111 keirekipro-frontend:kp-222222222222 \
        kp-new-tests:local kp-used-tests:local kp-unknown-date:local kp-blog-web:latest kp-blog-api:latest other-app:latest example/kp-app:latest | sort | tr '\n' ' ')" ] \
        || die "残ったイメージが違う: $left" || return 1
    grep -qx 'image prune -f --filter label=com.docker.compose.project=keirekipro' "$FAKE_LOG" \
        || die "名前の無いイメージの削除が、KeirekiPro のものに限られていない" || return 1
    has "イメージ: 6個" && has "使用中なので残した: イメージ kp-used-tests:local" \
        && has "使用中なので残した: イメージ keirekipro-frontend:kp-111111111111" \
        && has "削除に失敗: イメージ keirekipro-frontend:kp-222222222222: disk error"
}

t_caches() {
    export FAKE_FREED=19300000000 FAKE_TOTAL=20.19GB
    run "$WT_DIR"
    has "backend のキャッシュ: 19.3GBを削除した" && has "ビルドのキャッシュ: 20.19GBを削除した" \
        && has "Docker の使用量: 90.0GBから60.0GBに減った" || return 1
    grep -qx 'buildx prune -f --filter until=24h --max-used-space 10000000000' "$FAKE_LOG" \
        || die "ビルドのキャッシュの上限か、直近の1日の除外が違う"
}

t_cache_error() {
    export FAKE_FREED=error FAKE_TOTAL=1GB
    run "$WT_DIR"
    [ "$RC" = 1 ] || die "終了コード $RC" || return 1
    has "削除に失敗: backend のキャッシュ: trim failed" && has "ビルドのキャッシュ: 1GB"
}

t_cache_other_image() {
    export FAKE_FREED=1000000000
    printf 'keirekipro-frontend:latest 2026-01-01T00:00:00Z\n' >"$FAKE_IMAGES"
    run "$WT_DIR"
    has "backend のキャッシュ: 1.0GBを削除した" && grep -q 'keirekipro-frontend:latest -c' "$FAKE_LOG" \
        || die "backend のイメージが無いときに、frontend のイメージで削除しない" || return 1
    reset
    : >"$FAKE_IMAGES"
    run "$WT_DIR"
    [ "$RC" = 1 ] || die "削除できないのに終了コードが $RC" || return 1
    has "削除に失敗: backend のキャッシュ"
}

t_notice() {
    run "$WT_DIR"
    [ "$(tail -n 1 <<<"$OUT")" = "[cleanup] 案内: 送らない" ] || die "削除していないのに案内する: $OUT" || return 1
    reset
    export FAKE_TOTAL=1GB
    run "$WT_DIR"
    case "$(uname -s)" in MINGW* | MSYS*) want="コマンドも送る" ;; *) want="量だけ送る" ;; esac
    [ "$(tail -n 1 <<<"$OUT")" = "[cleanup] 案内: $want" ] || die "案内の行が違う: $OUT"
}

t_once_a_day() {
    run "$WT_DIR"
    mkdir -p "$CLAUDE_TMP/proj/s"
    : >"$FAKE_LOG"
    run "$MAIN_DIR"
    has "前回の削除から1日が過ぎていない" || return 1
    [ "$RC" = 0 ] && [ ! -s "$FAKE_LOG" ] && [ -d "$CLAUDE_TMP/proj/s" ] || die "1日が過ぎていないのに削除した" || return 1
    echo $(($(date +%s) - 86401)) >"$STATE/cleanup-last-run"
    run "$MAIN_DIR"
    [ ! -e "$CLAUDE_TMP/proj/s" ] || die "1日が過ぎたのに削除しない: $OUT"
}

t_docker_down() {
    mkdir -p "$CLAUDE_TMP/proj/s"
    export FAKE_DOWN=1
    run "$WT_DIR"
    [ "$RC" = 0 ] || die "終了コード $RC: $OUT" || return 1
    [ ! -e "$CLAUDE_TMP/proj/s" ] || die "一時ファイルを削除しない" || return 1
    has "Docker に接続できない" && has "案内: 送らない" || return 1
    unset FAKE_DOWN
    run "$WT_DIR"
    has "前回の削除から1日が過ぎていない"
}

t_lock() {
    mkdir -p "$STATE/cleanup.lock"
    run "$WT_DIR"
    has "ほかのセッションが削除を実行している" || return 1
    [ -d "$STATE/cleanup.lock" ] || die "ほかのセッションのロックを外した" || return 1
    touch -d '3 hours ago' "$STATE/cleanup.lock"
    run "$WT_DIR"
    has "ビルドのキャッシュ" || return 1
    [ ! -e "$STATE/cleanup.lock" ] || die "ロックを外していない"
}

t_never_stops_docker() {
    export FAKE_TOTAL=1GB FAKE_FREED=1
    run "$WT_DIR"
    ! grep -qE '^(desktop|stop|restart|kill|system|compose|rm )|volume prune' "$FAKE_LOG" \
        || die "Docker かコンテナを停止するコマンドか、範囲の広い削除を実行した: $(cat "$FAKE_LOG")"
}

t_trim() {
    local c="$TMP_ROOT/cache" i out
    rm -rf "$c"
    mkdir -p "$c/build/aa" "$c/build/bb/dir-d" "$c/mod/x"
    for i in 1 2 3 4; do head -c 1000000 /dev/zero >"$c/build/aa/$i-d"; done
    head -c 1000000 /dev/zero >"$c/mod/x/m.go"
    echo keep >"$c/build/README"
    touch -d '5 days ago' "$c/build/aa/1-d" "$c/mod/x/m.go" "$c/build/README" "$c/build/bb/dir-d"
    touch -d '4 days ago' "$c/build/aa/2-d"
    touch -d '3 days ago' "$c/build/aa/3-d"
    out=$(sh "$TRIM" "$c" 100000000) || die "上限より小さいときに失敗した" || return 1
    [ "$out" = 0 ] && [ -f "$c/build/aa/1-d" ] || die "上限より小さいのに削除した" || return 1
    out=$(sh "$TRIM" "$c" 3500000) || die "失敗した" || return 1
    [ "$out" -ge 1900000 ] || die "減った量が違う: $out" || return 1
    [ ! -e "$c/build/aa/1-d" ] && [ ! -e "$c/build/aa/2-d" ] && [ -f "$c/build/aa/3-d" ] \
        || die "古い順に削除していない: $(ls "$c/build/aa")" || return 1
    sh "$TRIM" "$c" 1 >/dev/null || die "失敗した" || return 1
    [ ! -e "$c/build/aa/3-d" ] || die "上限を超えた分を削除しない" || return 1
    [ -f "$c/build/aa/4-d" ] || die "直近の1日に使われたものを削除した" || return 1
    [ -f "$c/mod/x/m.go" ] && [ -f "$c/build/README" ] && [ -d "$c/build/bb/dir-d" ] \
        || die "ビルドのキャッシュのファイルではないものを削除した"
}

# 手順の文書が、プログラムの出力と実物のファイルに合っているか
t_docs() {
    local notice="$REPO/.claude/skills/start/cleanup-notice.md" word
    for word in "コマンドも送る" "量だけ送る" "送らない" "削除に失敗"; do
        grep -qF "$word" "$notice" && grep -qF "$word" "$CLEANUP" || die "「$word」が片方にしか無い" || return 1
    done
    grep -qF 'bash .claude/scripts/cleanup/cleanup.sh' "$REPO/.claude/skills/start/SKILL.md" \
        || die "/start の手順に、プログラムを起動する手順が無い"
}

run_test() { # <説明> <関数>
    case " $KP_TEST_CASE " in *" $2 "*) ;; *) return ;; esac
    reset
    if "$2"; then
        PASS=$((PASS + 1))
        echo "ok: $1"
    else
        FAIL=$((FAIL + 1))
        echo "NG: $1"
    fi
}

run_test "14日を過ぎた一時ファイルだけを、新しいファイルのあるフォルダの中からも削除する" t_temp_old_only
run_test "Claude が作成したと判別できない一時ファイルを残す" t_temp_unknown_kept
run_test "展開したファイルの更新日時が古くても、展開から14日は残す" t_temp_extracted_kept
run_test "リンクの先のファイルを削除しない" t_temp_link_target_kept
run_test "書き込みを禁止した古いフォルダも削除する" t_temp_readonly_deleted
run_test "一時フォルダの中の登録されている worktree を残す" t_temp_worktree_kept
run_test "worktree が無いボリュームだけを削除し、失敗してもほかの削除を続ける" t_volumes
run_test "不要なイメージだけを削除し、使用中とほかのアプリのものを残す" t_images
run_test "2つのキャッシュの減った量を出力する" t_caches
run_test "backend のキャッシュの削除に失敗しても、ほかの削除を続ける" t_cache_error
run_test "backend のイメージが無いときは、frontend のイメージで backend のキャッシュを削除する" t_cache_other_image
run_test "Docker のデータを削除したときだけ案内する" t_notice
run_test "前回から1日が過ぎるまで何も削除しない" t_once_a_day
run_test "Docker に接続できないときは一時ファイルだけを削除する" t_docker_down
run_test "同時に2つ実行しない" t_lock
run_test "Docker とコンテナを停止しない" t_never_stops_docker
run_test "Go のビルドのキャッシュを古い順に削除し、直近の1日の分を残す" t_trim
run_test "手順の文書とプログラムの出力が合っている" t_docs

echo "成功 $PASS 件、失敗 $FAIL 件"
[ "$FAIL" -eq 0 ]
