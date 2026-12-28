#!/bin/bash
# =====================================================================
# session.sh(着手のときの調べと記録のスクリプト)のテスト
#
# 実行: bash .claude/scripts/parallel/tests/test-session.sh
# 一時的な git のリポジトリ(本体)と worktree を2つ(prune のテストではもう1つ)作り、その中で session.sh を呼ぶ。
# takeover --branch のテストでは、一時的な裸のリポジトリをリモート origin にする。
# docker は、呼ばれた引数を記録するだけの偽物(PATH の先頭に置く)に差し替える。
# 本物のリポジトリの記録(.git/keirekipro-parallel)と git の設定には触れない。
# 前提: bash・perl(JSON::PP)・git。ホストの Git Bash から流す。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR KP_SESSION_ID

SESSION="$(cd "$(dirname "$0")/.." && pwd)/session.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git が返すパス(Windows では C:/...)と同じ形で比べられるようにする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

mkdir -p "$WORK/bin"
# FAKE_DB_RUNNING を設定すると、db が動いているときの答え(コンテナのID)を返し、
#   DB があるかの問いには、FAKE_DB_ABSENT に挙げた名前のほかは「ある」(1)と答える。
# FAKE_UI_CONTAINER を設定すると、ui のコンテナを探す問いに、そのコンテナの名前を返す。
# FAKE_FOLDER_CONTAINER を設定すると、作業フォルダのラベルのコンテナを探す問いに、そのコンテナの名前を返す。
# FAKE_RM_FAIL を設定すると、rm -f(コンテナを消す)が失敗する。
# FAKE_DOCKER_FAIL を設定すると、どの呼び出しも Docker につながらないときのように終了コード1で終わる。
# FAKE_VOLUME_INUSE / FAKE_VOLUME_MISSING に挙げたボリュームの volume rm は、使用中 / 無いの文で失敗する。
cat >"$WORK/bin/docker" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_DOCKER_LOG"
if [ -n "${FAKE_DOCKER_FAIL:-}" ]; then
    echo "Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?" >&2
    exit 1
fi
case "$*" in
    "compose -p keirekipro ps --status running -q db")
        [ -n "${FAKE_DB_RUNNING:-}" ] && echo fake-db-id
        ;;
    "compose -p keirekipro exec -T db psql -U postgres -tAc SELECT 1 FROM pg_database WHERE datname="*)
        all="$*"
        db=${all##*datname=\'}
        db=${db%\'}
        case " ${FAKE_DB_ABSENT:-} " in *" $db "*) ;; *) echo 1 ;; esac
        ;;
    "volume rm "*)
        case " ${FAKE_VOLUME_INUSE:-} " in *" $3 "*)
            echo "Error response from daemon: remove $3: volume is in use - [abc123]" >&2
            exit 1
            ;;
        esac
        case " ${FAKE_VOLUME_MISSING:-} " in *" $3 "*)
            echo "Error response from daemon: get $3: no such volume" >&2
            exit 1
            ;;
        esac
        echo "$3"
        ;;
    "ps -aq --filter label=keirekipro.slot="*" --filter label=keirekipro.kind=ui")
        [ -n "${FAKE_UI_CONTAINER:-}" ] && echo "$FAKE_UI_CONTAINER"
        ;;
    "ps -aq --filter label=keirekipro.folder="*)
        [ -n "${FAKE_FOLDER_CONTAINER:-}" ] && echo "$FAKE_FOLDER_CONTAINER"
        ;;
    "rm -f "*)
        if [ -n "${FAKE_RM_FAIL:-}" ]; then
            echo "Error response from daemon: cannot remove container: permission denied" >&2
            exit 1
        fi
        ;;
esac
exit 0
EOF
chmod +x "$WORK/bin/docker"
# --- 偽物の gh(check-start が、Issueの記録のブランチの PR がマージ済みかを問い合わせる)
# gh pr list --head <branch> --state merged ... に、FAKE_GH_MERGED に挙げたブランチなら 1、ほかは 0 を返す。
# FAKE_GH_FAIL を設定すると、GitHub につながらないときのように終了コード1で終わる。
# FAKE_GH_OUT を設定すると、数の代わりにその文字列を返す。
cat >"$WORK/bin/gh" <<'EOF'
#!/bin/bash
if [ -n "${FAKE_GH_FAIL:-}" ]; then
    echo "error connecting to api.github.com" >&2
    exit 1
fi
[ "$1 $2 $3" = "pr list --head" ] || exit 1
if [ -n "${FAKE_GH_OUT:-}" ]; then
    echo "$FAKE_GH_OUT"
    exit 0
fi
case " ${FAKE_GH_MERGED:-} " in *" $4 "*) echo 1 ;; *) echo 0 ;; esac
EOF
chmod +x "$WORK/bin/gh"
# PATH は : 区切りなので、C: を含まない形のパスで先頭に置く
export PATH="$TMP_ROOT/bin:$PATH"
export FAKE_DOCKER_LOG="$WORK/docker.log"
# macOS の bash 3.2 に無い組み込みのコマンドを、呼び出す bash でも使えなくする
echo 'enable -n mapfile readarray 2>/dev/null' >"$TMP_ROOT/bash32.sh"
export KP_TEST_BASH32="$TMP_ROOT/bash32.sh" BASH_ENV="$TMP_ROOT/bash32.sh"

MAIN_DIR="$WORK/RepoMain"
WT_DIR="$WORK/RepoWT"
WT2_DIR="$WORK/RepoWT2"
# prune のテストで作って消す worktree
WT3_DIR="$WORK/RepoWT3"
# takeover --branch のテストで作るリモート(裸のリポジトリ)
ORIGIN_DIR="$WORK/origin.git"
GITC=(-c user.name=t -c user.email=t@example.com -c commit.gpgsign=false)
git init -q "$MAIN_DIR"
git -C "$MAIN_DIR" checkout -q -B main
git -C "$MAIN_DIR" config core.quotePath true
mkdir -p "$MAIN_DIR/src"
echo seed >"$MAIN_DIR/src/x.txt"
echo seed >"$MAIN_DIR/seed.txt"
git -C "$MAIN_DIR" add -A
git -C "$MAIN_DIR" "${GITC[@]}" commit -q -m seed
git -C "$MAIN_DIR" worktree add -q "$WT_DIR" -b feat/wt
git -C "$MAIN_DIR" worktree add -q "$WT2_DIR" -b feat/wt2
# 外の作業フォルダは、リポジトリの .gitignore と同じく、会話の作業フォルダの変更に数えない
echo '.claude/worktrees/' >>"$MAIN_DIR/.git/info/exclude"
MAIN=$(git -C "$MAIN_DIR" rev-parse --show-toplevel)
WT=$(git -C "$WT_DIR" rev-parse --show-toplevel)
WT2=$(git -C "$WT2_DIR" rev-parse --show-toplevel)
STATE="$(git -C "$MAIN_DIR" rev-parse --path-format=absolute --git-common-dir)/keirekipro-parallel"
SEED_SHA=$(git -C "$MAIN_DIR" rev-parse HEAD)

# 記録の中で作業フォルダを比べる形(session.sh と同じ規則で求める)
fid() {
    if [ "$(git -C "$MAIN_DIR" config --get core.ignorecase)" = true ]; then
        printf '%s' "$1" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'
    else
        printf '%s' "$1"
    fi
}
fkey() { fid "$(git -C "$1" rev-parse --show-toplevel)" | git hash-object --stdin | cut -c1-12; }
# 無くなった作業フォルダの鍵(パスから直に求める)
fkey_path() { fid "$1" | git -C "$MAIN_DIR" hash-object --stdin | cut -c1-12; }

# ss <フォルダ> <引数>...: そのフォルダで session.sh を呼ぶ
ss() {
    local dir="$1"
    shift
    (cd "$dir" && bash "$SESSION" "$@")
}

# pj <JSON> <perl の式>: JSON を $d に読み、式の値を出す(配列と表は JSON、真偽は true/false、無ければ null)
pj() {
    printf '%s' "$1" | perl -MJSON::PP -e '
        local $/; my $d = JSON::PP->new->utf8->decode(<STDIN>);
        my $v = eval $ARGV[0]; die $@ if $@;
        if (!defined $v) { print "null" }
        elsif (JSON::PP::is_bool($v)) { print $v ? "true" : "false" }
        elsif (ref $v) { print JSON::PP->new->utf8->canonical->encode($v) }
        else { utf8::encode($v) if utf8::is_utf8($v); print $v }
    ' "$2"
}

# 記録の下書き(session.sh の書き込みに頼らずに置く)
put_session() { # <session_id> <folder> <folder_key> <started_at> [<responding: true(既定)|false|none(欄が無い)>]
    local responding="${5:-true}" field=""
    [ "$responding" = none ] || field=",\"responding\":$responding"
    mkdir -p "$STATE/sessions"
    printf '{"folder":"%s","folder_key":"%s","last_seen":%s%s,"session_id":"%s","started_at":%s}\n' \
        "$2" "$3" "$(($4 + 5))" "$field" "$1" "$4" >"$STATE/sessions/$1.json"
}
put_issue() { # <N> <folder> <branch> <session_id> [<handed_over_from の JSON>]
    mkdir -p "$STATE/issues"
    printf '{"branch":"%s","folder":"%s","handed_over_from":%s,"issue":%s,"session_id":"%s","updated_at":1}\n' \
        "$3" "$2" "${5:-[]}" "$1" "$4" >"$STATE/issues/$1.json"
}
# git の管理外の新しいディレクトリに、コミットしていないファイル notes/memo.txt を置く
put_memo() { # <作業フォルダ>
    mkdir -p "$1/notes"
    echo memo >"$1/notes/memo.txt"
}

# 外の作業フォルダの記録の置き場所(gate-work.sh が書く)
GATE_STATE="${STATE%/*}/keirekipro-gate-work"
GATE_WORK="$(dirname "$SESSION")/../gate-work/gate-work.sh"
# 会話の作業フォルダから外の作業フォルダを開き、その場所を出す。会話の作業フォルダは detached HEAD になる
open_gate() { # <会話の作業フォルダ> <ブランチ>
    (cd "$1" && bash "$GATE_WORK" open "$2")
}

reset_state() {
    local d b
    rm -rf "$STATE"
    for d in "$MAIN_DIR" "$WT_DIR" "$WT2_DIR"; do
        for b in "$d"/.claude/worktrees/*; do
            [ -d "$b" ] && git -C "$MAIN_DIR" worktree remove --force --force "$b" 2>/dev/null
        done
        rm -rf "$d/.claude/worktrees"
    done
    rm -rf "$GATE_STATE"
    git -C "$MAIN_DIR" config --unset keirekipro.parallelSlots 2>/dev/null
    git -C "$MAIN_DIR" remote remove origin 2>/dev/null
    rm -rf "$ORIGIN_DIR"
    git -C "$MAIN_DIR" worktree remove --force "$WT3_DIR" 2>/dev/null
    rm -rf "$WT3_DIR"
    git -C "$MAIN_DIR" worktree prune
    for d in "$MAIN_DIR" "$WT_DIR" "$WT2_DIR"; do
        git -C "$d" reset -q --hard
        git -C "$d" clean -fdq
    done
    # ブランチを最初のコミットに戻す(前のテストのコミットを持ち越さない)。
    # takeover のテストでブランチが別の作業フォルダに移っていることがあるので、先にすべて手放させる
    for d in "$MAIN_DIR" "$WT_DIR" "$WT2_DIR"; do
        git -C "$d" switch -q --detach 2>/dev/null
    done
    git -C "$MAIN_DIR" switch -q main 2>/dev/null
    git -C "$WT_DIR" switch -q feat/wt 2>/dev/null
    git -C "$WT2_DIR" switch -q feat/wt2 2>/dev/null
    for d in "$MAIN_DIR" "$WT_DIR" "$WT2_DIR"; do
        git -C "$d" reset -q --hard "$SEED_SHA"
    done
    for b in $(git -C "$MAIN_DIR" for-each-ref --format='%(refname)' refs/remotes 'refs/heads/feat/extra*'); do
        git -C "$MAIN_DIR" update-ref -d "$b"
    done
    : >"$FAKE_DOCKER_LOG"
    unset KP_SESSION_ID
}

# 失敗の理由を出して、そのテストを終える(テストは run_test のサブシェルで動く)
die() {
    printf '%s\n' "$*"
    exit 1
}

pass=0
fail=0
run_test() { # <テスト名> <関数>
    local name="$1" fn="$2" out
    reset_state
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# check-start を呼び、終了コード0と1行の JSON であることを確かめて JSON を出す
check_start() { # <フォルダ> <引数>...
    local out rc lines
    out=$(ss "$@" 2>/dev/null)
    rc=$?
    [ "$rc" = 0 ] || die "check-start の終了コード $rc"
    lines=$(printf '%s\n' "$out" | wc -l)
    [ "$lines" -eq 1 ] || die "check-start の出力が1行でない: $out"
    pj "$out" '1' >/dev/null 2>&1 || die "check-start の出力が JSON でない: $out"
    printf '%s' "$out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_folder_conflict() {
    local out
    put_session s-old "$MAIN" "$(fkey "$MAIN_DIR")" 100
    # s-old は着手したセッション(Issueの記録がある)
    put_issue 77 "$MAIN" main s-old
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 200
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 50
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'scalar @{$d->{folder_conflict}}')" = 1 ] || die "folder_conflict の数が1でない: $out"
    [ "$(pj "$out" '$d->{folder_conflict}[0]{session_id}')" = s-old ] || die "s-old が出ない: $out"
    [ "$(pj "$out" '$d->{folder_conflict}[0]{started_at}')" = 100 ] || die "started_at が違う: $out"
    [ "$(pj "$out" '$d->{folder_conflict}[0]{last_seen}')" = 105 ] || die "last_seen が違う: $out"
    out=$(check_start "$WT_DIR" check-start 42 --session s-wt) || die "$out"
    [ "$(pj "$out" '$d->{folder_conflict}')" = '[]' ] || die "worktree で folder_conflict が空でない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_folder_conflict_without_session() {
    local out
    put_session s-old "$MAIN" "$(fkey "$MAIN_DIR")" 100
    put_session s-new "$MAIN" "$(fkey "$MAIN_DIR")" 200
    # 同じ作業フォルダにIssueの記録があるので、どちらも作業中
    put_issue 77 "$MAIN" main s-old
    out=$(check_start "$MAIN_DIR" check-start 42) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{session_id} } @{$d->{folder_conflict}}')" = s-new ] \
        || die "--session が無いときの folder_conflict が s-new だけでない: $out"
    out=$(KP_SESSION_ID=s-new check_start "$MAIN_DIR" check-start 42) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{session_id} } @{$d->{folder_conflict}}')" = s-old ] \
        || die "KP_SESSION_ID=s-new のときの folder_conflict が s-old だけでない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_end_clears_conflict() {
    local out
    put_session s-old "$MAIN" "$(fkey "$MAIN_DIR")" 100
    put_issue 77 "$MAIN" main s-old
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 200
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'scalar @{$d->{folder_conflict}}')" = 1 ] || die "end の前に folder_conflict が出ない: $out"
    ss "$MAIN_DIR" end s-old || die "end の終了コード $?"
    [ ! -f "$STATE/sessions/s-old.json" ] || die "end のあとも s-old の記録が残っている"
    [ -f "$STATE/sessions/s-me.json" ] || die "end が自分の記録まで消した"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{folder_conflict}')" = '[]' ] || die "end のあとも folder_conflict が空でない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_folder_conflict_idle_ignored() {
    local out
    put_session s-old "$MAIN" "$(fkey "$MAIN_DIR")" 100
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 200
    # ほかの作業フォルダのIssueの記録は、いまの作業フォルダのセッションを作業中にしない
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 50
    put_issue 78 "$WT" feat/wt s-wt
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{folder_conflict}')" = '[]' ] || die "着手していないセッションが folder_conflict に出た: $out"
}

t_end_rejects_path() {
    local rc
    mkdir -p "$STATE/sessions"
    echo '{}' >"$STATE/keep.json"
    ss "$MAIN_DIR" end ../keep >/dev/null 2>&1
    rc=$?
    [ "$rc" != 0 ] || die "パスを含むIDを受け付けた"
    [ -f "$STATE/keep.json" ] || die "記録の置き場所の外のファイルを消した"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_leftover_other_worktree() {
    local out
    put_issue 42 "" feat/wt ""
    put_memo "$WT_DIR"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'scalar @{$d->{leftovers}}')" = 1 ] || die "leftovers の数が1でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{folder}')" = "$WT" ] || die "folder が worktree でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{is_self}')" = false ] || die "is_self が偽でない: $out"
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = changes,branch ] || die "kinds が changes,branch でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{branch}')" = feat/wt ] || die "branch が feat/wt でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}')" = null ] || die "記録が無いのに active_session が null でない: $out"
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 300
    put_issue 77 "$WT" feat/wt s-wt
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}{session_id}')" = s-wt ] || die "active_session に s-wt が出ない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}{started_at}')" = 300 ] || die "active_session の started_at が違う: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}{last_seen}')" = 305 ] || die "active_session の last_seen が違う: $out"
    # 作業中でない(Issueの記録に同じ session_id も同じ folder も無い)セッションは active_session に出ない
    rm -f "$STATE/issues/77.json"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}')" = null ] || die "作業中でないセッションが active_session に出た: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_leftover_self() {
    local out
    put_issue 42 "" main ""
    put_memo "$MAIN_DIR"
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 100
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'scalar @{$d->{leftovers}}')" = 1 ] || die "leftovers の数が1でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{folder}')" = "$MAIN" ] || die "folder がいまの作業フォルダでない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{is_self}')" = true ] || die "is_self が真でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}')" = null ] || die "自分が active_session に出た: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_leftover_own_claim_excluded() {
    local out
    put_memo "$MAIN_DIR"
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 100
    ss "$MAIN_DIR" claim 42 --branch main --session s-me || die "claim の終了コード $?"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "自分の作りかけが leftovers に出た: $out"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-other) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}[0]{is_self}')" = true ] || die "別のセッションから見て is_self の作りかけが出ない: $out"
    # s-me の記録は着手の記録なので started も付く
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = started,changes,branch ] || die "kinds が started,changes,branch でない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_leftover_issue_branch() {
    local out
    put_issue 43 "$WT" feat/wt s-wt
    out=$(check_start "$MAIN_DIR" check-start 43 --session s-me) || die "$out"
    [ "$(pj "$out" 'scalar @{$d->{leftovers}}')" = 1 ] || die "leftovers の数が1でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{folder}')" = "$WT" ] || die "folder が worktree でない: $out"
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = branch ] || die "kinds が branch でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{branch}')" = feat/wt ] || die "branch が違う: $out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[]' ] || die "開かれているブランチが branch_only に出た: $out"
    echo change >"$WT_DIR/work.txt"
    out=$(check_start "$MAIN_DIR" check-start 43 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = changes,branch ] || die "kinds が changes,branch でない: $out"
    out=$(check_start "$MAIN_DIR" check-start 44 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "ほかのIssueの番号で leftovers が出た: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_leftover_handed_over_excluded() {
    local out
    # WT は記録のブランチを開いていて、MAIN は着手の記録がある
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 100
    put_issue 42 "$MAIN" feat/wt s-me
    out=$(check_start "$WT2_DIR" check-start 42 --session s-wt2) || die "$out"
    [ "$(pj "$out" 'join ",", sort map { $_->{folder} } @{$d->{leftovers}}')" = "$MAIN,$WT" ] \
        || die "前提: handed_over_from が無いときに両方の作業フォルダが出ない: $out"
    put_issue 42 "$MAIN" feat/wt s-me "[\"$WT\"]"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-wt2) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{folder} } @{$d->{leftovers}}')" = "$MAIN" ] \
        || die "handed_over_from の作業フォルダが除かれていない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_branch_only() {
    local out
    git -C "$MAIN_DIR" branch -q feat/extra "$SEED_SHA"
    put_issue 42 "" feat/extra ""
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[{"branch":"feat/extra","where":"local"}]' ] || die "ローカルのブランチが出ない: $out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "どこでも開かれていないブランチが leftovers に出た: $out"
    git -C "$MAIN_DIR" branch -q -D feat/extra
    git -C "$MAIN_DIR" update-ref refs/remotes/origin/feat/extra "$SEED_SHA"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[{"branch":"feat/extra","where":"remote"}]' ] || die "リモートのブランチが出ない: $out"
    git -C "$MAIN_DIR" update-ref -d refs/remotes/origin/feat/extra
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[]' ] || die "どこにも無いブランチが branch_only に出た: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_branch_only_merged() {
    local out
    git -C "$MAIN_DIR" branch -q feat/extra "$SEED_SHA"
    put_issue 42 "" feat/extra ""
    export FAKE_GH_MERGED=feat/extra
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[]' ] || die "マージ済みのブランチが branch_only に出た: $out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "マージ済みのブランチが leftovers に出た: $out"
    # 作りかけが無くなったので、着手の予約が、空のブランチで書かれる
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{branch}')" = "" ] || die "予約のブランチが空でない: $(cat "$STATE/issues/42.json")"
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{session_id}')" = s-me ] || die "予約のセッションが s-me でない: $(cat "$STATE/issues/42.json")"
    put_issue 42 "" feat/extra ""
    git -C "$MAIN_DIR" branch -q -D feat/extra
    git -C "$MAIN_DIR" update-ref refs/remotes/origin/feat/extra "$SEED_SHA"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[]' ] || die "マージ済みのリモートのブランチが branch_only に出た: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_leftover_branch_merged() {
    local out
    # 別の worktree で作業中のセッションが、マージ済みのブランチを開き、コミットしていない変更を残している
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 43 "$WT" feat/wt s-wt
    echo change >"$WT_DIR/work.txt"
    out=$(check_start "$MAIN_DIR" check-start 43 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = started,changes,branch ] \
        || die "マージ済みでないときの kinds が started,changes,branch でない: $out"
    export FAKE_GH_MERGED=feat/wt
    out=$(check_start "$MAIN_DIR" check-start 43 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "マージ済みのブランチが leftovers に出た: $out"
    [ -f "$WT_DIR/work.txt" ] || die "別の worktree の変更が消えた"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_branch_only_merged_unknown() {
    local out
    git -C "$MAIN_DIR" branch -q feat/extra "$SEED_SHA"
    put_issue 42 "" feat/extra ""
    out=$(FAKE_GH_FAIL=1 check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[{"branch":"feat/extra","where":"local"}]' ] || die "問い合わせに失敗したのに branch_only が空: $out"
    out=$(FAKE_GH_OUT=oops check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[{"branch":"feat/extra","where":"local"}]' ] || die "答えが数でないのに branch_only が空: $out"
    out=$(FAKE_GH_MERGED=feat/other check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[{"branch":"feat/extra","where":"local"}]' ] || die "別のブランチのマージで branch_only が空: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_capacity() {
    local out
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 100
    put_issue 51 "$MAIN" main s-me
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 200
    put_issue 50 "$WT" feat/wt s-wt
    # Issueの記録の無いセッション(着手していない)は作業中に数えない
    put_session s-idle "$WT2" "$(fkey "$WT2_DIR")" 300
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{capacity}{limit}')" = 1 ] || die "limit が1でない: $out"
    [ "$(pj "$out" '$d->{capacity}{active}')" = "[{\"folder\":\"$WT\",\"issue\":50,\"last_seen\":205}]" ] \
        || die "active が自分以外の作業中のセッションだけでない: $out"
    git -C "$MAIN_DIR" config keirekipro.parallelSlots 2
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{capacity}{limit}')" = 2 ] || die "設定の数が limit に出ない: $out"
    put_issue 52 "$WT2" feat/wt2 ""
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{issue} } @{$d->{capacity}{active}}')" = 50,52 ] \
        || die "同じ folder のIssueの記録があるセッションが active に出ない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_capacity_only_responding() {
    local out
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 100
    # 返答を終えて入力を待っているセッションと、印の欄が無い記録(印を付ける前からのセッション)
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 200 false
    put_issue 50 "$WT" feat/wt s-wt
    put_session s-wt2 "$WT2" "$(fkey "$WT2_DIR")" 300 none
    put_issue 52 "$WT2" feat/wt2 s-wt2
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{capacity}{active}')" = '[]' ] || die "返答していないセッションが active に出た: $out"
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 200 true
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{issue} } @{$d->{capacity}{active}}')" = 50 ] \
        || die "返答しているセッションだけが active に出ない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_conflict_and_leftover_ignore_responding() {
    local out
    # 返答を終えたセッションも、同じ作業フォルダの確認と作りかけの確認では作業中に数える
    put_session s-old "$MAIN" "$(fkey "$MAIN_DIR")" 100 false
    put_issue 77 "$MAIN" main s-old
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 200
    put_issue 42 "" feat/wt ""
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 50 none
    put_issue 78 "$WT" feat/wt s-wt
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{session_id} } @{$d->{folder_conflict}}')" = s-old ] \
        || die "返答を終えたセッションが folder_conflict に出ない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}{session_id}')" = s-wt ] \
        || die "印の欄が無いセッションが leftovers の active_session に出ない: $out"
    [ "$(pj "$out" '$d->{capacity}{active}')" = '[]' ] || die "返答していないセッションが active に出た: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_claim() {
    local f got before rc
    put_session s-me "$WT" "$(fkey "$WT_DIR")" 100
    ss "$WT_DIR" claim 42 --branch feat/wt --session s-me || die "claim の終了コード $?"
    f="$STATE/issues/42.json"
    [ -f "$f" ] || die "issues/42.json が無い"
    got=$(pj "$(cat "$f")" 'join "|", $d->{issue}, $d->{folder}, $d->{branch}, $d->{session_id}, scalar @{$d->{handed_over_from}}')
    [ "$got" = "42|$WT|feat/wt|s-me|0" ] || die "記録の中身が違う: $(cat "$f")"
    case "$(pj "$(cat "$f")" '$d->{updated_at}')" in '' | *[!0-9]*) die "updated_at が UNIX 秒でない: $(cat "$f")" ;; esac
    # folder と session_id が空の記録(prune が残した記録)なら、folder branch session_id updated_at を書き直し、
    # handed_over_from は残す
    put_issue 42 "" feat/old "" "[\"$WT2\"]"
    ss "$MAIN_DIR" claim 42 --branch main --session s-new || die "2回目の claim の終了コード $?"
    got=$(pj "$(cat "$f")" 'join "|", $d->{issue}, $d->{folder}, $d->{branch}, $d->{session_id}, @{$d->{handed_over_from}}')
    [ "$got" = "42|$MAIN|main|s-new|$WT2" ] || die "書き直した記録が違う: $(cat "$f")"
    [ "$(pj "$(cat "$f")" '$d->{updated_at}')" != 1 ] || die "updated_at が書き直されていない"
    put_issue 42 "$WT2" feat/old s-old "[\"$WT2\"]"
    before=$(cat "$f")
    ss "$MAIN_DIR" claim 42 --branch main --session s-new >/dev/null 2>&1
    rc=$?
    [ "$rc" = 1 ] || die "ほかの作業フォルダとセッションの記録への claim の終了コードが1でない: $rc"
    [ "$(cat "$f")" = "$before" ] || die "ほかの作業フォルダとセッションの記録を書き直した: $(cat "$f")"
    # --session が無いときは、いまの作業フォルダのいちばん古い記録のID
    ss "$WT_DIR" claim 43 --branch feat/wt || die "--session の無い claim の終了コード $?"
    [ "$(pj "$(cat "$STATE/issues/43.json")" '$d->{session_id}')" = s-me ] || die "--session が無いときのIDが違う"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_private_issue() {
    local out f got err
    put_session s-me "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 42 "$WT2" feat/wt2 s-other
    out=$(check_start "$WT_DIR" check-start vuln-042 --session s-me) || die "$out"
    [ "$(pj "$out" 'scalar @{$d->{leftovers}} + @{$d->{branch_only}}')" = 0 ] || die "同じ番号の公開の Issue の作りかけを出した: $out"
    f="$STATE/issues/vuln-42.json"
    [ "$(pj "$(cat "$f")" '$d->{issue}')" = vuln-42 ] || die "予約の記録が違う: $(cat "$f")"
    ss "$WT_DIR" claim vuln-42 --branch feat/wt --session s-me || die "claim の終了コード $?"
    got=$(pj "$(cat "$f")" 'join "|", $d->{issue}, $d->{folder}, $d->{branch}, $d->{session_id}')
    [ "$got" = "vuln-42|$WT|feat/wt|s-me" ] || die "着手の記録が違う: $(cat "$f")"
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{folder}')" = "$WT2" ] || die "同じ番号の公開の Issue の記録を書き直した"
    err=$(ss "$WT2_DIR" claim vuln-42 --branch feat/wt2 --session s-other 2>&1 >/dev/null) && die "ほかのセッションの claim を断らない"
    case "$err" in *"Issue vuln-42 は、別のセッション"*) ;; *) die "断る文が違う: $err" ;; esac
    out=$(ss "$MAIN_DIR" takeover vuln-42 --from "$WT" --session s-new 2>&1) || die "takeover の終了コードが0でない: $out"
    case "$out" in *"Issue vuln-42 の作りかけ"*) ;; *) die "引き継ぎの文が違う: $out" ;; esac
    got=$(pj "$(cat "$f")" 'join "|", $d->{issue}, $d->{folder}, $d->{session_id}')
    [ "$got" = "vuln-42|$MAIN|s-new" ] || die "引き継ぎの記録が違う: $(cat "$f")"
    for got in vuln- vuln-x VULN-42 vuln-4/2; do
        ss "$WT_DIR" check-start "$got" >/dev/null 2>&1 && die "$got を受け付けた"
    done
    return 0
}

t_claim_usage() {
    local rc
    ss "$MAIN_DIR" claim 42 >/dev/null 2>&1
    rc=$?
    [ "$rc" != 0 ] || die "--branch の無い claim を受け付けた"
    ss "$MAIN_DIR" claim abc --branch x >/dev/null 2>&1
    rc=$?
    [ "$rc" != 0 ] || die "数でないIssueの番号を受け付けた"
    [ ! -d "$STATE/issues" ] || [ -z "$(ls "$STATE/issues")" ] || die "誤った呼び方で記録を書いた"
}

t_prune_callable() {
    local before rc
    put_session s-x "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 42 "$WT" feat/wt s-x
    before=$(cat "$STATE/issues/42.json")
    ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    [ -f "$STATE/sessions/s-x.json" ] || die "prune が記録を消した"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "prune が残っている作業フォルダのIssueの記録を変えた: $(cat "$STATE/issues/42.json")"
    [ ! -s "$FAKE_DOCKER_LOG" ] || die "片付けるものが無いのに docker が呼ばれた: $(cat "$FAKE_DOCKER_LOG")"
    ss "$MAIN_DIR" prune extra >/dev/null 2>&1
    rc=$?
    [ "$rc" = 64 ] || die "引数の付いた prune の終了コードが64でない: $rc"
}

# WT3 を feat/extra で作り、Issue 42 を claim してセッションの記録を置く
make_wt3_claimed() {
    git -C "$MAIN_DIR" worktree add -q "$WT3_DIR" -b feat/extra || die "worktree を作れない"
    WT3=$(git -C "$WT3_DIR" rev-parse --show-toplevel)
    WT3_KEY=$(fkey "$WT3_DIR")
    put_session s-3 "$WT3" "$WT3_KEY" 100
    ss "$WT3_DIR" claim 42 --branch feat/extra --session s-3 || die "claim が失敗した"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_prune_branch_kept() {
    local out f
    # db が動いている(記録の片付けはボリュームと DB を消し終えた作業フォルダだけ)
    export FAKE_DB_RUNNING=1
    make_wt3_claimed
    git -C "$MAIN_DIR" worktree remove "$WT3_DIR" || die "git worktree remove が失敗した"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    f="$STATE/issues/42.json"
    [ -f "$f" ] || die "ブランチが残っているのに issues/42.json が消えた"
    [ "$(pj "$(cat "$f")" 'join "|", $d->{issue}, $d->{folder}, $d->{branch}, $d->{session_id}')" = "42||feat/extra|" ] \
        || die "Issueの記録の folder と session_id が空になっていない: $(cat "$f")"
    [ ! -f "$STATE/sessions/s-3.json" ] || die "消えた作業フォルダのセッションの記録が残っている"
    [ "$(pj "$out" '$d->{branch_only}')" = '[{"branch":"feat/extra","where":"local"}]' ] || die "branch_only にブランチが出ない: $out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "消えた作業フォルダが leftovers に出た: $out"
    git -C "$MAIN_DIR" update-ref refs/remotes/origin/feat/extra "$SEED_SHA"
    git -C "$MAIN_DIR" branch -q -D feat/extra
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ -f "$f" ] || die "リモートにブランチが残っているのに issues/42.json が消えた"
    [ "$(pj "$out" '$d->{branch_only}')" = '[{"branch":"feat/extra","where":"remote"}]' ] || die "branch_only にリモートのブランチが出ない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_prune_branch_gone() {
    local out
    # db が動いている(記録の片付けはボリュームと DB を消し終えた作業フォルダだけ)
    export FAKE_DB_RUNNING=1
    make_wt3_claimed
    git -C "$MAIN_DIR" worktree remove "$WT3_DIR" || die "git worktree remove が失敗した"
    ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    [ -f "$STATE/issues/42.json" ] || die "ブランチが残っているのに issues/42.json が消えた"
    git -C "$MAIN_DIR" branch -q -D feat/extra
    ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    [ ! -f "$STATE/issues/42.json" ] || die "ブランチも消したのに issues/42.json が残っている: $(cat "$STATE/issues/42.json")"
    # check-start は、何も見つからなければこのセッションの予約(branch が空)を書く
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[]' ] || die "消したブランチが branch_only に出た: $out"
    [ "$(pj "$(cat "$STATE/issues/42.json")" 'join "|", $d->{issue}, $d->{folder}, $d->{branch}, $d->{session_id}')" = "42|$MAIN||s-me" ] \
        || die "check-start のあとの記録がこのセッションの予約でない: $(cat "$STATE/issues/42.json")"
    put_issue 43 "$WORK/RepoGone" feat/none s-gone
    ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    [ ! -f "$STATE/issues/43.json" ] || die "作業フォルダもブランチも無い issues/43.json が残っている"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_prune_worktree_prune() {
    # db が動いている(記録の片付けはボリュームと DB を消し終えた作業フォルダだけ)
    export FAKE_DB_RUNNING=1
    make_wt3_claimed
    # ディレクトリだけを消した worktree(git では prunable)
    rm -rf "$WT3_DIR"
    git -C "$MAIN_DIR" worktree list --porcelain | grep -qx "worktree $WT3" || die "前提: 消した worktree が git の記録に残っていない"
    ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    ! git -C "$MAIN_DIR" worktree list --porcelain | grep -qx "worktree $WT3" || die "git worktree prune で外れていない"
    git -C "$WT_DIR" switch -q feat/extra || die "残ったブランチに git switch できない"
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{folder}')" = "" ] || die "Issueの記録の folder が空になっていない"
}

t_prune_sessions() {
    local gone_key
    # db が動いている(記録の片付けはボリュームと DB を消し終えた作業フォルダだけ)
    export FAKE_DB_RUNNING=1
    gone_key=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$gone_key" 100
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 200
    put_session s-main "$MAIN" "$(fkey "$MAIN_DIR")" 300
    ss "$WT_DIR" prune >/dev/null || die "prune の終了コード $?"
    [ ! -f "$STATE/sessions/s-gone.json" ] || die "消えた作業フォルダのセッションの記録が残っている"
    [ -f "$STATE/sessions/s-wt.json" ] || die "worktree のセッションの記録が消えた"
    [ -f "$STATE/sessions/s-main.json" ] || die "本体フォルダのセッションの記録が消えた"
}

t_prune_volumes_and_db() {
    local k1 k2 k_wt k_main line
    k1=$(fkey_path "$WORK/RepoGone")
    k2=$(fkey_path "$WORK/RepoGone2")
    k_wt=$(fkey "$WT_DIR")
    k_main=$(fkey "$MAIN_DIR")
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    put_issue 44 "$WORK/RepoGone2" feat/none s-gone2
    put_session s-wt "$WT" "$k_wt" 200
    put_issue 45 "$WT" feat/wt s-wt
    FAKE_DB_RUNNING=1 ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    for line in "volume rm kp-nm-$k1" \
        "volume rm kp-nm-$k2" \
        "compose -p keirekipro exec -T db psql -U postgres -c DROP DATABASE IF EXISTS kp_$k1" \
        "compose -p keirekipro exec -T db psql -U postgres -c DROP DATABASE IF EXISTS kp_$k2"; do
        grep -qxF "$line" "$FAKE_DOCKER_LOG" || die "docker に '$line' が渡っていない: $(cat "$FAKE_DOCKER_LOG")"
    done
    ! grep -qe "$k_wt" -e "$k_main" "$FAKE_DOCKER_LOG" || die "残っている作業フォルダのボリュームか DB を消した: $(cat "$FAKE_DOCKER_LOG")"
    [ "$(grep -c "volume rm kp-nm-$k1" "$FAKE_DOCKER_LOG")" = 1 ] || die "同じ鍵のボリュームを2回以上消した"
}

t_prune_db_not_running() {
    local k1
    k1=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    ! grep -q "DROP DATABASE" "$FAKE_DOCKER_LOG" || die "db が動いていないのに DROP DATABASE を打った: $(cat "$FAKE_DOCKER_LOG")"
    grep -qxF "volume rm kp-nm-$k1" "$FAKE_DOCKER_LOG" || die "db が動いていないときにボリュームの片付けまで飛ばした: $(cat "$FAKE_DOCKER_LOG")"
    [ -f "$STATE/sessions/s-gone.json" ] || die "db が動いていない(DB を消し終えていない)のに記録を片付けた"
}

t_prune_docker_unreachable() {
    local k1 out err
    k1=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    out=$(FAKE_DOCKER_FAIL=1 FAKE_DB_RUNNING=1 ss "$MAIN_DIR" prune 2>"$TMP_ROOT/err.txt") || die "prune の終了コード $?"
    err=$(cat "$TMP_ROOT/err.txt")
    ! printf '%s' "$out" | grep -q "ボリューム" || die "Docker につながらないのにボリュームを消したと出した: $out"
    printf '%s' "$err" | grep -q "Docker につながらない" || die "Docker につながらないことを標準エラーに出さない: $err"
    printf '%s' "$err" | grep -q "鍵 $k1" || die "標準エラーに鍵が出ない: $err"
    printf '%s' "$err" | grep -q "kp-nm-$k1" || die "標準エラーに消せなかったボリュームの名前が出ない: $err"
    printf '%s' "$err" | grep -q "kp_$k1" || die "標準エラーに消せなかった DB の名前が出ない: $err"
    ! grep -qE "volume rm|DROP DATABASE" "$FAKE_DOCKER_LOG" || die "Docker につながらないのに消そうとした: $(cat "$FAKE_DOCKER_LOG")"
    [ -f "$STATE/sessions/s-gone.json" ] || die "Docker につながらない(ボリュームと DB を消し終えていない)のに記録を片付けた"
}

t_prune_volume_failures_reported() {
    local k1 out err
    k1=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    out=$(FAKE_DB_RUNNING=1 FAKE_DB_ABSENT="kp_$k1" FAKE_VOLUME_INUSE="kp-nm-$k1" \
        ss "$MAIN_DIR" prune 2>"$TMP_ROOT/err.txt") \
        || die "prune の終了コード $?"
    err=$(cat "$TMP_ROOT/err.txt")
    printf '%s' "$err" | grep -q "kp-nm-$k1 を消せない: .*volume is in use" || die "使用中のボリュームを標準エラーに出さない: $err"
    ! printf '%s' "$err" | grep -q "kp_$k1" || die "無い DB を失敗として出した: $err"
    ! printf '%s' "$out" | grep -q "ボリュームと DB を消した" || die "消せなかったのに消したと出した: $out"
    ! grep -q "DROP DATABASE" "$FAKE_DOCKER_LOG" || die "無い DB に DROP DATABASE を打った"
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    out=$(FAKE_DB_RUNNING=1 FAKE_VOLUME_MISSING="kp-nm-$k1" ss "$MAIN_DIR" prune 2>"$TMP_ROOT/err.txt") \
        || die "prune の終了コード $?"
    err=$(cat "$TMP_ROOT/err.txt")
    ! printf '%s' "$err" | grep -q "kp-nm-$k1" || die "無いボリュームを失敗として出した: $err"
    printf '%s' "$out" | grep -qx "\[parallel\] 片付け: 作業フォルダごとのボリュームと DB を消した: kp_$k1" \
        || die "無いボリュームを消したものとして出した: $out"
    [ ! -f "$STATE/sessions/s-gone.json" ] || die "無いボリュームを消し終えたとみなさず、記録を残した"
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    out=$(FAKE_DB_RUNNING=1 FAKE_VOLUME_INUSE="kp-nm-$k1" ss "$MAIN_DIR" prune 2>/dev/null) || die "prune の終了コード $?"
    printf '%s' "$out" | grep -qx "\[parallel\] 片付け: 作業フォルダごとのボリュームと DB を消した: kp_$k1" \
        || die "消せたものだけを出していない: $out"
}

t_prune_slots() {
    local now k_gone
    now=$(date +%s)
    k_gone=$(fkey_path "$WORK/RepoGone")
    mkdir -p "$STATE/slots/1" "$STATE/slots/2" "$STATE/slots/3"
    # 古い check の枠(動いているコンテナは無い)
    printf '{"folder":"%s","folder_key":"%s","kind":"check","command":"x","started_at":1,"session_id":"s-wt"}\n' \
        "$WT" "$(fkey "$WT_DIR")" >"$STATE/slots/1/owner.json"
    # 消えた作業フォルダのセッションが持っていた ui の枠
    printf '{"folder":"%s","folder_key":"%s","kind":"ui","command":"ui","started_at":%s,"session_id":"s-gone"}\n' \
        "$WORK/RepoGone" "$k_gone" "$now" >"$STATE/slots/2/owner.json"
    put_session s-gone "$WORK/RepoGone" "$k_gone" 100
    # 始めたばかりの check の枠は取り戻さない
    printf '{"folder":"%s","folder_key":"%s","kind":"check","command":"x","started_at":%s,"session_id":"s-wt"}\n' \
        "$WT" "$(fkey "$WT_DIR")" "$now" >"$STATE/slots/3/owner.json"
    FAKE_UI_CONTAINER=kp-ui-2-backend ss "$MAIN_DIR" prune >/dev/null || die "prune の終了コード $?"
    [ ! -d "$STATE/slots/1" ] || die "古い check の枠が取り戻されていない"
    [ ! -d "$STATE/slots/2" ] || die "消えた作業フォルダの ui の枠が取り戻されていない"
    [ -d "$STATE/slots/3" ] || die "始めたばかりの check の枠を取り戻した"
    awk -v a="rm -f kp-ui-2-backend" -v b="volume rm kp-nm-$k_gone" \
        '$0 == a && !ra { ra = NR } $0 == b && !rb { rb = NR } END { exit !(ra && rb && ra < rb) }' "$FAKE_DOCKER_LOG" \
        || die "ui のコンテナを消してからボリュームを消していない: $(cat "$FAKE_DOCKER_LOG")"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_prune_skips_without_worktree_list() {
    local real_git
    real_git=$(command -v git)
    mkdir -p "$TMP_ROOT/gitfail"
    # worktree list だけが失敗する git
    cat >"$TMP_ROOT/gitfail/git" <<EOF
#!/bin/bash
case " \$* " in *" worktree list "*) exit 128 ;; esac
exec "$real_git" "\$@"
EOF
    chmod +x "$TMP_ROOT/gitfail/git"
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 42 "$WT" feat/wt s-wt
    (PATH="$TMP_ROOT/gitfail:$PATH" ss "$MAIN_DIR" prune >/dev/null 2>&1) || die "prune の終了コード $?"
    [ -f "$STATE/sessions/s-wt.json" ] || die "作業フォルダの一覧を取れないときにセッションの記録を消した"
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{folder}')" = "$WT" ] || die "作業フォルダの一覧を取れないときにIssueの記録を変えた"
    [ ! -s "$FAKE_DOCKER_LOG" ] || die "作業フォルダの一覧を取れないときに docker を呼んだ: $(cat "$FAKE_DOCKER_LOG")"
}

t_prune_quiet_in_check_start() {
    local out
    # db が動いている(記録の片付けはボリュームと DB を消し終えた作業フォルダだけ)
    export FAKE_DB_RUNNING=1
    put_session s-gone "$WORK/RepoGone" "$(fkey_path "$WORK/RepoGone")" 100
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ ! -f "$STATE/sessions/s-gone.json" ] || die "check-start が最初に prune を行っていない"
    put_session s-gone "$WORK/RepoGone" "$(fkey_path "$WORK/RepoGone")" 100
    out=$(ss "$MAIN_DIR" prune) || die "prune の終了コード $?"
    printf '%s' "$out" | grep -q '^\[parallel\] 片付け' || die "prune が片付けたことを出さない: $out"
}

t_prune_retry_after_docker_back() {
    local k1 s_before i_before err line
    k1=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    put_issue 42 "$WORK/RepoGone" feat/wt s-gone
    # folder が空で、ブランチがどこにも無いIssueの記録(鍵が無いので、鍵の片付けを待たずに消す)
    put_issue 46 "" feat/none ""
    s_before=$(cat "$STATE/sessions/s-gone.json")
    i_before=$(cat "$STATE/issues/42.json")
    FAKE_DOCKER_FAIL=1 ss "$MAIN_DIR" prune >/dev/null 2>"$TMP_ROOT/err.txt" || die "prune の終了コード $?"
    err=$(cat "$TMP_ROOT/err.txt")
    [ "$(cat "$STATE/sessions/s-gone.json" 2>/dev/null)" = "$s_before" ] \
        || die "Docker につながらないのにセッションの記録が書き換わった: $(cat "$STATE/sessions/s-gone.json" 2>&1)"
    [ "$(cat "$STATE/issues/42.json" 2>/dev/null)" = "$i_before" ] \
        || die "Docker につながらないのにIssueの記録が書き換わった: $(cat "$STATE/issues/42.json" 2>&1)"
    [ ! -f "$STATE/issues/46.json" ] || die "folder が空でブランチがどこにも無いIssueの記録を消していない"
    printf '%s' "$err" | grep -q "kp-nm-$k1" || die "標準エラーに消せなかったボリュームの名前が出ない: $err"
    printf '%s' "$err" | grep -q "kp_$k1" || die "標準エラーに消せなかった DB の名前が出ない: $err"
    printf '%s' "$err" | grep -q "次の片付け.*もう一度消しにいく" || die "次の片付けがもう一度消しにいくことを出さない: $err"
    ! printf '%s' "$err" | grep -q "手で消す" || die "手で消すことを求める文が残っている: $err"
    : >"$FAKE_DOCKER_LOG"
    FAKE_DB_RUNNING=1 ss "$MAIN_DIR" prune >/dev/null || die "打ち直した prune の終了コード $?"
    for line in "volume rm kp-nm-$k1" \
        "compose -p keirekipro exec -T db psql -U postgres -c DROP DATABASE IF EXISTS kp_$k1"; do
        grep -qxF "$line" "$FAKE_DOCKER_LOG" || die "打ち直しで docker に '$line' が渡っていない: $(cat "$FAKE_DOCKER_LOG")"
    done
    [ ! -f "$STATE/sessions/s-gone.json" ] || die "打ち直したあともセッションの記録が残っている"
    [ "$(pj "$(cat "$STATE/issues/42.json")" "join '|', \$d->{folder}, \$d->{branch}, \$d->{session_id}")" = "|feat/wt|" ] \
        || die "打ち直したあと、Issueの記録の folder と session_id が空になっていない: $(cat "$STATE/issues/42.json")"
}

t_prune_kept_not_active() {
    local out
    export FAKE_DOCKER_FAIL=1
    put_session s-gone "$WORK/RepoGone" "$(fkey_path "$WORK/RepoGone")" 100
    put_issue 50 "$WORK/RepoGone" feat/none s-gone
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 200
    put_issue 51 "$WT" feat/wt s-wt
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ -f "$STATE/sessions/s-gone.json" ] || die "消せなかった作業フォルダのセッションの記録が残っていない"
    [ "$(pj "$out" "join ',', map { \$_->{issue} } @{\$d->{capacity}{active}}")" = 51 ] \
        || die "capacity.active に、作業フォルダが無くなったセッションが出たか、作業中のセッションが出ない: $out"
}

t_prune_branch_only_while_kept() {
    local out
    make_wt3_claimed
    git -C "$MAIN_DIR" worktree remove "$WT3_DIR" || die "git worktree remove が失敗した"
    export FAKE_DOCKER_FAIL=1
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$(cat "$STATE/issues/42.json")" "\$d->{folder}")" = "$WT3" ] || die "Issueの記録が書き換わった: $(cat "$STATE/issues/42.json")"
    [ -f "$STATE/sessions/s-3.json" ] || die "消せなかった作業フォルダのセッションの記録が残っていない"
    [ "$(pj "$out" "\$d->{branch_only}")" = '[{"branch":"feat/extra","where":"local"}]' ] || die "branch_only にブランチが出ない: $out"
    [ "$(pj "$out" "\$d->{leftovers}")" = '[]' ] || die "消えた作業フォルダが leftovers に出た: $out"
}

put_gone_slots() { # <鍵> <始めた時刻>
    mkdir -p "$STATE/slots/1" "$STATE/slots/2" "$STATE/slots/3"
    # 無くなった作業フォルダの、始めたばかりの check の枠(lib.sh の取り戻しの条件には当たらない)
    printf '{"folder":"%s","folder_key":"%s","kind":"check","command":"x","started_at":%s,"session_id":"s-gone"}\n' \
        "$WORK/RepoGone" "$1" "$2" >"$STATE/slots/1/owner.json"
    # 無くなった作業フォルダの ui の枠(持ち主のセッションの記録は残っている)
    printf '{"folder":"%s","folder_key":"%s","kind":"ui","command":"ui","started_at":%s,"session_id":"s-gone"}\n' \
        "$WORK/RepoGone" "$1" "$2" >"$STATE/slots/2/owner.json"
    # 残っている作業フォルダの、始めたばかりの check の枠
    printf '{"folder":"%s","folder_key":"%s","kind":"check","command":"x","started_at":%s,"session_id":"s-wt"}\n' \
        "$WT" "$(fkey "$WT_DIR")" "$2" >"$STATE/slots/3/owner.json"
}

t_prune_frees_slots_while_kept() {
    local k_gone
    k_gone=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k_gone" 100
    put_gone_slots "$k_gone" "$(date +%s)"
    # db が動いていないので、記録は残る
    FAKE_FOLDER_CONTAINER=kp-check-gone ss "$MAIN_DIR" prune >/dev/null 2>&1 || die "prune の終了コード $?"
    [ -f "$STATE/sessions/s-gone.json" ] || die "前提: DB を消し終えていないのに記録を片付けた"
    grep -qxF "ps -aq --filter label=keirekipro.folder=$k_gone" "$FAKE_DOCKER_LOG" \
        || die "無くなった作業フォルダのラベルのコンテナを探していない: $(cat "$FAKE_DOCKER_LOG")"
    ! grep -qF "label=keirekipro.folder=$(fkey "$WT_DIR")" "$FAKE_DOCKER_LOG" \
        || die "残っている作業フォルダのラベルのコンテナに触れた: $(cat "$FAKE_DOCKER_LOG")"
    [ ! -d "$STATE/slots/1" ] || die "無くなった作業フォルダの check の枠を取り戻していない"
    [ ! -d "$STATE/slots/2" ] || die "無くなった作業フォルダの ui の枠を取り戻していない"
    [ -d "$STATE/slots/3" ] || die "残っている作業フォルダの枠を取り戻した"
    awk -v a="rm -f kp-check-gone" -v b="volume rm kp-nm-$k_gone" \
        '$0 == a && !ra { ra = NR } $0 == b && !rb { rb = NR } END { exit !(ra && rb && ra < rb) }' "$FAKE_DOCKER_LOG" \
        || die "ラベルのコンテナを消してからボリュームを消していない: $(cat "$FAKE_DOCKER_LOG")"
}

t_prune_restores_retaken_slot() {
    local k_gone real_mv new
    k_gone=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k_gone" 100
    put_gone_slots "$k_gone" "$(date +%s)"
    rm -rf "$STATE/slots/2" "$STATE/slots/3"
    new=$(printf '{"folder":"%s","folder_key":"%s","kind":"check","session_id":"s-wt","started_at":%s}' \
        "$WT" "$(fkey "$WT_DIR")" "$(date +%s)")
    # macOS の mv と同じく -T を断り、枠を動かす直前に、別のセッションが同じ番号の枠を取った形にする mv
    real_mv=$(command -v mv)
    mkdir -p "$TMP_ROOT/mvbin"
    cat >"$TMP_ROOT/mvbin/mv" <<EOF
#!/bin/bash
[ "\$1" != -T ] || exit 64
[ ! -e "$WORK/third.done" ] || exec "$real_mv" "\$@"
: >"$WORK/third.done"
printf '%s\n' '$new' >"$STATE/slots/1/owner.json"
"$real_mv" "\$@"
rc=\$?
# 3つ目のセッションが、同じ番号の枠を取ろうとする
mkdir "$STATE/slots/1" 2>/dev/null && : >"$WORK/third"
exit "\$rc"
EOF
    rm -f "$WORK/third" "$WORK/third.done"
    chmod +x "$TMP_ROOT/mvbin/mv"
    PATH="$TMP_ROOT/mvbin:$PATH" ss "$MAIN_DIR" prune >/dev/null 2>&1 || die "prune の終了コード $?"
    [ -e "$WORK/third.done" ] || die "前提: 片付けの途中に割り込んでいない"
    [ "$(cat "$STATE/slots/1/owner.json" 2>/dev/null)" = "$new" ] || die "別のセッションの枠が元の場所に戻っていない: $(ls -A "$STATE/slots")"
    [ ! -e "$WORK/third" ] || die "確かめている間に、3つ目のセッションが同じ番号の枠を取れた"
}

t_prune_unreachable_keeps_slots() {
    local k_gone
    k_gone=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k_gone" 100
    # 古い(lib.sh の取り戻しの条件の時間を過ぎた)枠
    put_gone_slots "$k_gone" 1
    FAKE_DOCKER_FAIL=1 FAKE_FOLDER_CONTAINER=kp-check-gone ss "$MAIN_DIR" prune >/dev/null 2>&1 || die "prune の終了コード $?"
    [ -d "$STATE/slots/1" ] || die "Docker につながらない(コンテナを消せない)のに check の枠を取り戻した"
    [ -d "$STATE/slots/2" ] || die "Docker につながらない(コンテナを消せない)のに ui の枠を取り戻した"
    [ -d "$STATE/slots/3" ] || die "Docker につながらない(コンテナを消せない)のに残っている作業フォルダの枠を取り戻した"
    rm -rf "$STATE/slots"
    put_gone_slots "$k_gone" "$(date +%s)"
    FAKE_RM_FAIL=1 FAKE_FOLDER_CONTAINER=kp-check-gone FAKE_UI_CONTAINER=kp-ui-2-backend \
        ss "$MAIN_DIR" prune >/dev/null 2>"$TMP_ROOT/err.txt" || die "prune の終了コード $?"
    grep -qxF "rm -f kp-check-gone" "$FAKE_DOCKER_LOG" || die "前提: ラベルのコンテナに docker rm -f を打っていない: $(cat "$FAKE_DOCKER_LOG")"
    [ -d "$STATE/slots/1" ] || die "docker rm -f でコンテナを消せないのに check の枠を取り戻した"
    [ -d "$STATE/slots/2" ] || die "docker rm -f でコンテナを消せないのに ui の枠を取り戻した"
    grep -q "コンテナを消せない" "$TMP_ROOT/err.txt" || die "コンテナを消せなかったことを標準エラーに出さない: $(cat "$TMP_ROOT/err.txt")"
}

t_check_start_reports_kept() {
    local k1 out err lines
    k1=$(fkey_path "$WORK/RepoGone")
    put_session s-gone "$WORK/RepoGone" "$k1" 100
    out=$(FAKE_DOCKER_FAIL=1 ss "$MAIN_DIR" check-start 42 --session s-me 2>"$TMP_ROOT/err.txt") || die "check-start の終了コード $?"
    err=$(cat "$TMP_ROOT/err.txt")
    lines=$(printf '%s\n' "$out" | wc -l)
    [ "$lines" -eq 1 ] || die "check-start の標準出力が1行でない: $out"
    [ "$(pj "$out" "\$d->{capacity}{active}")" = '[]' ] || die "check-start の標準出力の JSON が読めないか、capacity.active が空でない: $out"
    printf '%s' "$err" | grep -q "kp-nm-$k1" || die "check-start の標準エラーに消せなかったボリュームの名前が出ない: $err"
    printf '%s' "$err" | grep -q "kp_$k1" || die "check-start の標準エラーに消せなかった DB の名前が出ない: $err"
    printf '%s' "$err" | grep -q "次の片付け.*もう一度消しにいく" || die "check-start の標準エラーに、次の片付けがもう一度消しにいくことが出ない: $err"
}

t_no_docker_in_check_start() {
    local out
    put_issue 42 "" feat/wt ""
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    ss "$MAIN_DIR" claim 42 --branch main --session s-me || die "claim が失敗した"
    [ ! -s "$FAKE_DOCKER_LOG" ] || die "docker が呼ばれた: $(cat "$FAKE_DOCKER_LOG")"
}

LOCK="$STATE/records.lock"

# ほかのセッションが持つ錠を、15秒待ったことにする偽物の時計。sleep のたびに時計を5秒進める。
# 待った回数を KP_TEST_SLEEPS のファイルの行の数で数える
cat >"$TMP_ROOT/fastclock.sh" <<'EOS'
. "$KP_TEST_BASH32"
sleep() {
    echo sleep >>"$KP_TEST_SLEEPS"
    SECONDS=$((SECONDS + 5))
}
EOS
export KP_TEST_SLEEPS="$WORK/sleeps.txt"
# ほかのセッションが持っている錠を置く。PC が遅くて60秒を過ぎても、持ち主が落ちた古い錠とみなされないように、時刻を1時間先にする
hold_lock() {
    mkdir -p "$LOCK"
    perl -e 'my $t = time + 3600; utime $t, $t, $ARGV[0] or die "utime: $!\n"' "$LOCK" || die "錠の時刻を変えられない"
}

t_lock_held_refused() {
    local out err rc
    hold_lock
    : >"$KP_TEST_SLEEPS"
    out=$(BASH_ENV="$TMP_ROOT/fastclock.sh" ss "$MAIN_DIR" check-start 42 --session s-me 2>"$WORK/err.txt")
    rc=$?
    err=$(cat "$WORK/err.txt")
    [ "$rc" = 69 ] || die "錠がほかに持たれたままなのに終了コードが69でない: $rc: $out $err"
    [ -z "$out" ] || die "錠を取れないのに JSON を出した: $out"
    case "$err" in *'[parallel]'*records.lock*) ;; *) die "標準エラーに [parallel] で始まる錠の理由が無い: $err" ;; esac
    [ -d "$LOCK" ] || die "ほかのセッションの錠を消した"
    [ ! -f "$STATE/issues/42.json" ] || die "錠を取れないのに着手の予約を書いた: $(cat "$STATE/issues/42.json")"
    # かかった時間でなく、待った回数で確かめる。時間で確かめると、負荷の高い PC で失敗するためである
    [ "$(grep -c sleep "$KP_TEST_SLEEPS")" -le 4 ] || die "15秒を過ぎても錠を待ち続けた: $(grep -c sleep "$KP_TEST_SLEEPS") 回待った"
}

t_lock_stale_broken() {
    local out
    # 60秒より古い錠は、持ち主が落ちて残ったものとみなして壊し、取り直す
    mkdir -p "$LOCK"
    perl -e 'my $t = time - 120; utime $t, $t, $ARGV[0] or die "utime: $!\n"' "$LOCK" || die "錠の時刻を古くできない"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "古い錠があると check-start が成り立たない: $out"
    [ ! -e "$LOCK" ] || die "check-start が錠を返していない"
    out=$(check_start "$WT_DIR" check-start 42 --session s-me) || die "$out"
    [ ! -e "$LOCK" ] || die "check-start が錠を返していない(錠が無かったとき)"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_gone_sessions_checked_before_lock() {
    local real_perl out
    # s-3 の作業フォルダ WT3 は、check-start が無くなった記録を調べる間は無く、錠を取る直前に作られる
    make_wt3_claimed
    git -C "$MAIN_DIR" worktree remove "$WT3_DIR" || die "git worktree remove が失敗した"
    export FAKE_DOCKER_FAIL=1
    real_perl=$(command -v perl)
    mkdir -p "$TMP_ROOT/perllock"
    cat >"$TMP_ROOT/perllock/perl" <<EOF
#!/bin/bash
case "\$*" in
    *"mkdir "*records.lock*) [ -d "$WT3_DIR" ] || git -C "$MAIN_DIR" worktree add -q "$WT3_DIR" feat/extra ;;
    */sessions/s-3.json*) [ ! -d "$LOCK" ] || echo held >>"$WORK/read-in-lock.txt" ;;
esac
exec "$real_perl" "\$@"
EOF
    chmod +x "$TMP_ROOT/perllock/perl"
    rm -f "$WORK/read-in-lock.txt"
    out=$(PATH="$TMP_ROOT/perllock:$PATH" check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ -d "$WT3_DIR" ] || die "前提: 錠を取る直前に作業フォルダを作っていない"
    [ ! -e "$WORK/read-in-lock.txt" ] || die "錠を持ったまま、セッションの記録を1つずつ調べた"
    [ "$(pj "$out" '$d->{leftovers}[0]{kinds}')" = '["started","branch"]' ] || die "錠を取る直前に作られた作業フォルダの着手を見落とした: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}{session_id}')" = s-3 ] || die "active_session が s-3 でない: $out"
}

t_lock_released_on_failure() {
    local real_perl out rc
    real_perl=$(command -v perl)
    mkdir -p "$TMP_ROOT/perlfail"
    # check-start の調べの perl(folder_conflict を出すもの)だけが失敗する perl
    cat >"$TMP_ROOT/perlfail/perl" <<EOF
#!/bin/bash
case "\$*" in *folder_conflict*) echo "fake perl failure" >&2; exit 1 ;; esac
exec "$real_perl" "\$@"
EOF
    chmod +x "$TMP_ROOT/perlfail/perl"
    out=$(PATH="$TMP_ROOT/perlfail:$PATH" ss "$MAIN_DIR" check-start 42 --session s-me 2>/dev/null)
    rc=$?
    [ "$rc" = 69 ] || die "調べが失敗したのに終了コードが69でない: $rc: $out"
    [ -z "$out" ] || die "調べが失敗したのに JSON を出した: $out"
    [ ! -e "$LOCK" ] || die "調べが失敗したときに錠を残した"
}

# Issueの記録の updated_at を書き換える(打ち直しで updated_at が変わることを確かめるため)
# shellcheck disable=SC2016 # perl のコードなので、$ を展開しない
set_updated_at() { # <N> <UNIX 秒>
    perl -MJSON::PP -e '
        my ($file, $at) = @ARGV;
        my $j = JSON::PP->new->utf8->canonical;
        open my $in, "<:raw", $file or die "$file: $!\n";
        my $d = do { local $/; $j->decode(<$in>) };
        close $in;
        $d->{updated_at} = 0 + $at;
        open my $out, ">:raw", $file or die "$file: $!\n";
        print $out $j->encode($d), "\n";
        close $out or die "$file: $!\n";
    ' -- "$STATE/issues/$1.json" "$2" || die "updated_at を書き換えられない"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_reserve_when_nothing_found() {
    local out f
    put_session s-me "$WT" "$(fkey "$WT_DIR")" 100
    out=$(check_start "$WT_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "前提: leftovers が空でない: $out"
    f="$STATE/issues/42.json"
    [ -f "$f" ] || die "何も見つからないのに着手の予約を書いていない"
    [ "$(issue_fields 42)" = "42|$WT||s-me|" ] || die "予約の中身が違う: $(cat "$f")"
    [ "$(pj "$(cat "$f")" 'ref $d->{handed_over_from}')" = ARRAY ] || die "handed_over_from が配列でない: $(cat "$f")"
    case "$(pj "$(cat "$f")" '$d->{updated_at}')" in '' | *[!0-9]*) die "updated_at が UNIX 秒でない: $(cat "$f")" ;; esac
    [ ! -e "$LOCK" ] || die "予約を書いたあとに錠を残した"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_reserve_other_session_started() {
    local out before
    # WT のセッション s-wt が、ブランチを作る前に予約を書いた(branch が空)
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 300
    put_issue 42 "$WT" "" s-wt
    before=$(cat "$STATE/issues/42.json")
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'scalar @{$d->{leftovers}}')" = 1 ] || die "leftovers の数が1でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{folder}')" = "$WT" ] || die "folder が予約した作業フォルダでない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{kinds}')" = '["started"]' ] || die "kinds が started だけでない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{is_self}')" = false ] || die "is_self が偽でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}')" = '{"last_seen":305,"session_id":"s-wt","started_at":300}' ] \
        || die "active_session が予約したセッションでない: $out"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "ほかのセッションの予約を書き換えた: $(cat "$STATE/issues/42.json")"
    # ほかの種類もある作業フォルダでは、started が先頭に並ぶ
    put_issue 42 "$WT" feat/wt s-wt
    before=$(cat "$STATE/issues/42.json")
    put_memo "$WT_DIR"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = started,changes,branch ] || die "kinds が started,changes,branch でない: $out"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "ほかのセッションの予約を書き換えた: $(cat "$STATE/issues/42.json")"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_reserve_closed_session_rewritten() {
    local out
    # 予約したセッション s-closed の記録が無い(所有者が閉じた)。handed_over_from は残す
    put_issue 42 "$WT" "" s-closed "[\"$WORK/RepoOld\"]"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "閉じたセッションの予約が leftovers に出た: $out"
    [ "$(issue_fields 42)" = "42|$WT2||s-me|$WORK/RepoOld" ] || die "予約がこのセッションのものに書き換わっていない: $(cat "$STATE/issues/42.json")"
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{updated_at}')" != 1 ] || die "updated_at が書き直されていない"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_reserve_same_session_rerun() {
    local out before
    put_session s-me "$WT" "$(fkey "$WT_DIR")" 100
    out=$(check_start "$WT_DIR" check-start 42 --session s-me) || die "$out"
    set_updated_at 42 7
    before=$(issue_fields 42)
    out=$(check_start "$WT_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "同じセッションの打ち直しで leftovers が出た: $out"
    [ "$(issue_fields 42)" = "$before" ] || die "打ち直しで updated_at のほかの欄が変わった: $(cat "$STATE/issues/42.json")"
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{updated_at}')" != 7 ] || die "打ち直しで updated_at が書き直されていない"
    ss "$WT_DIR" claim 42 --branch feat/wt --session s-me || die "claim の終了コード $?"
    before=$(issue_fields 42)
    out=$(check_start "$WT_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "claim のあとの打ち直しで leftovers が出た: $out"
    [ "$(issue_fields 42)" = "$before" ] || die "claim のあとの打ち直しで記録が変わった: $(cat "$STATE/issues/42.json")"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_reserve_empty_session_id_not_started() {
    local out
    # 予約の session_id が空(セッションのIDが分からなかったセッションの予約)は started に数えない。
    # session_id が空のセッションの記録(sessions/.json)があっても、空のIDでは引かない
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 300
    put_session "" "$WT" "$(fkey "$WT_DIR")" 310
    put_issue 42 "$WT" "" ""
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "session_id が空の予約が leftovers に出た: $out"
}

t_reserve_write_failure() {
    local real_perl out rc err
    real_perl=$(command -v perl)
    mkdir -p "$TMP_ROOT/writefail"
    # 記録を書く perl(lib.sh の kp_json_write)だけが失敗する perl
    cat >"$TMP_ROOT/writefail/perl" <<EOF
#!/bin/bash
case "\$*" in *kp_json_write*) echo "fake write failure" >&2; exit 1 ;; esac
exec "$real_perl" "\$@"
EOF
    chmod +x "$TMP_ROOT/writefail/perl"
    out=$(PATH="$TMP_ROOT/writefail:$PATH" ss "$WT_DIR" check-start 42 --session s-me 2>"$WORK/err.txt")
    rc=$?
    err=$(cat "$WORK/err.txt")
    [ "$rc" = 69 ] || die "予約を書けないのに終了コードが69でない: $rc: $out $err"
    [ -z "$out" ] || die "予約を書けないのに JSON を出した: $out"
    case "$err" in *'[parallel]'*) ;; *) die "標準エラーに [parallel] で始まる理由が無い: $err" ;; esac
    [ ! -e "$LOCK" ] || die "予約を書けなかったときに錠を残した"
    [ ! -f "$STATE/issues/42.json" ] || die "予約を書けなかったのに記録がある: $(cat "$STATE/issues/42.json")"
}

# 2つの worktree から別々のセッションで同時に check-start を呼び、片方だけが着手したことになるかを確かめる
# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
concurrent_check_start_once() { # <回>
    local pa pb rca rcb outa outb win lose win_dir
    rm -f "$STATE/issues/42.json"
    ss "$WT_DIR" check-start 42 --session s-a >"$WORK/outa.txt" 2>"$WORK/erra.txt" &
    pa=$!
    ss "$WT2_DIR" check-start 42 --session s-b >"$WORK/outb.txt" 2>"$WORK/errb.txt" &
    pb=$!
    wait "$pa"
    rca=$?
    wait "$pb"
    rcb=$?
    outa=$(cat "$WORK/outa.txt")
    outb=$(cat "$WORK/outb.txt")
    [ "$rca" = 0 ] && [ "$rcb" = 0 ] || die "$1 回目: 終了コードが0でない: a=$rca b=$rcb $(cat "$WORK/erra.txt" "$WORK/errb.txt")"
    if [ "$(pj "$outa" '$d->{leftovers}')" = '[]' ]; then
        win=s-a lose=$outb win_dir=$WT
        [ "$(pj "$outb" '$d->{leftovers}')" != '[]' ] || die "$1 回目: 両方の leftovers が空: $outa / $outb"
    else
        win=s-b lose=$outa win_dir=$WT2
        [ "$(pj "$outb" '$d->{leftovers}')" = '[]' ] || die "$1 回目: どちらの leftovers も空でない: $outa / $outb"
    fi
    [ "$(pj "$lose" 'scalar @{$d->{leftovers}}')" = 1 ] || die "$1 回目: あとのほうの leftovers の数が1でない: $lose"
    [ "$(pj "$lose" '$d->{leftovers}[0]{kinds}')" = '["started"]' ] || die "$1 回目: あとのほうに started が出ない: $lose"
    [ "$(pj "$lose" '$d->{leftovers}[0]{folder}')" = "$win_dir" ] || die "$1 回目: started の folder が先のほうの作業フォルダでない: $lose"
    [ "$(pj "$lose" '$d->{leftovers}[0]{active_session}{session_id}')" = "$win" ] || die "$1 回目: started の active_session が先のほうでない: $lose"
    [ "$(issue_fields 42)" = "42|$win_dir||$win|" ] || die "$1 回目: 予約が空を返したほうのものでない: $(cat "$STATE/issues/42.json")"
    [ ! -e "$LOCK" ] || die "$1 回目: 錠が残った"
}

t_reserve_concurrent() {
    local i
    put_session s-a "$WT" "$(fkey "$WT_DIR")" 100
    put_session s-b "$WT2" "$(fkey "$WT2_DIR")" 200
    for i in 1 2 3 4 5 6 7 8 9 10; do
        concurrent_check_start_once "$i"
    done
}

# 作業フォルダのいまのブランチ(detached なら空)
cur_branch() { git -C "$1" symbolic-ref -q --short HEAD; }
# 作業フォルダのコミットしていない変更と git の管理外のファイル
wt_status() { git -C "$1" status --porcelain --untracked-files=all; }
# Issueの記録の欄を | でつないで出す(handed_over_from は , でつなぐ)
# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
issue_fields() { # <N>
    pj "$(cat "$STATE/issues/$1.json")" \
        'join "|", $d->{issue}, $d->{folder}, $d->{branch}, $d->{session_id}, join(",", @{$d->{handed_over_from}})'
}

# WT で Issue 42 を進めていた形: feat/wt にコミットが1つあり、コミットしていない memo.txt と変更と、
# 索引に載せた git の管理外のファイル(中身は2進)が残っている。WT のセッション s-wt は作業中
make_wt_leftover() {
    echo committed >"$WT_DIR/wt-commit.txt"
    git -C "$WT_DIR" add -A
    git -C "$WT_DIR" "${GITC[@]}" commit -q -m wt-commit
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 42 "$WT" feat/wt s-wt
    put_memo "$WT_DIR"
    printf 'seed\nwt-change\n' >"$WT_DIR/seed.txt"
    printf '\000\001\002\377' >"$WT_DIR/bin.dat"
    git -C "$WT_DIR" add bin.dat
}

t_takeover_copies_from_other_worktree() {
    local out before head
    make_wt_leftover
    before=$(wt_status "$WT_DIR")
    head=$(git -C "$WT_DIR" rev-parse HEAD)
    out=$(ss "$WT2_DIR" takeover 42 --from "$WT" --session s-me) || die "takeover の終了コード $?: $out"
    [ "$(cur_branch "$WT2_DIR")" = feat/wt ] || die "いまの作業フォルダが feat/wt に切り替わっていない: $(cur_branch "$WT2_DIR")"
    [ "$(git -C "$WT2_DIR" rev-parse HEAD)" = "$head" ] || die "いまの作業フォルダの HEAD が前の作業フォルダの HEAD でない"
    for f in notes/memo.txt seed.txt bin.dat wt-commit.txt; do
        cmp -s "$WT_DIR/$f" "$WT2_DIR/$f" || die "$f が写っていない"
    done
    [ "$(wt_status "$WT_DIR")" = "$before" ] || die "前の作業フォルダの変更が変わった: $(wt_status "$WT_DIR")"
    [ "$(cat "$WT_DIR/seed.txt")" = "$(printf 'seed\nwt-change')" ] || die "前の作業フォルダの seed.txt が変わった"
    [ -f "$WT_DIR/notes/memo.txt" ] || die "前の作業フォルダの memo.txt が消えた"
    [ "$(issue_fields 42)" = "42|$WT2|feat/wt|s-me|$WT" ] || die "Issueの記録が違う: $(cat "$STATE/issues/42.json")"
    for f in notes/memo.txt seed.txt bin.dat; do
        printf '%s' "$out" | grep -qF "$f" || die "写したファイルの一覧に $f が無い: $out"
    done
    printf '%s' "$out" | grep -q "いまのブランチ: feat/wt\$" || die "いまのブランチが出ない: $out"
}

t_takeover_releases_branch() {
    local head
    make_wt_leftover
    head=$(git -C "$WT_DIR" rev-parse HEAD)
    ss "$WT2_DIR" takeover 42 --from "$WT" --session s-me >/dev/null || die "takeover の終了コード $?"
    [ -z "$(cur_branch "$WT_DIR")" ] || die "前の作業フォルダがブランチを手放していない: $(cur_branch "$WT_DIR")"
    [ "$(git -C "$WT_DIR" rev-parse HEAD)" = "$head" ] || die "前の作業フォルダの HEAD が動いた"
    [ "$(git -C "$WT_DIR" worktree list --porcelain | grep -c '^branch refs/heads/feat/wt$')" = 1 ] \
        || die "feat/wt を開いている作業フォルダが1つでない"
    [ "$(cur_branch "$WT2_DIR")" = feat/wt ] || die "いまの作業フォルダが feat/wt を開いていない"
}

t_takeover_keeps_newer_main() {
    local new_main
    printf 'seed-new\n' >"$MAIN_DIR/seed.txt"
    echo newmain >"$MAIN_DIR/newmain.txt"
    git -C "$MAIN_DIR" add -A
    git -C "$MAIN_DIR" "${GITC[@]}" commit -q -m newmain
    new_main=$(git -C "$MAIN_DIR" rev-parse HEAD)
    # いまの作業フォルダ(WT)は新しい main から切ったブランチ、前の作業フォルダ(WT2)は古い main のまま。
    # Issueの記録は無い(移行の前からある作りかけ)
    git -C "$WT_DIR" reset -q --hard "$new_main"
    put_memo "$WT2_DIR"
    ss "$WT_DIR" takeover 42 --from "$WT2" --session s-me >/dev/null || die "takeover の終了コード $?"
    [ "$(cur_branch "$WT_DIR")" = feat/wt ] || die "いまのブランチが変わった: $(cur_branch "$WT_DIR")"
    [ "$(cat "$WT_DIR/seed.txt")" = seed-new ] || die "新しい main の seed.txt の直しが取り消された: $(cat "$WT_DIR/seed.txt")"
    [ -f "$WT_DIR/newmain.txt" ] || die "新しい main の newmain.txt が消された"
    cmp -s "$WT2_DIR/notes/memo.txt" "$WT_DIR/notes/memo.txt" || die "memo.txt が写っていない"
    [ "$(git -C "$WT_DIR" status --porcelain --untracked-files=all | sed 's/^...//')" = notes/memo.txt ] \
        || die "memo.txt のほかの変更が入った: $(wt_status "$WT_DIR")"
    # 前の作業フォルダはIssueのブランチを開いていないので、ブランチも中身もそのまま
    [ "$(cur_branch "$WT2_DIR")" = feat/wt2 ] || die "前の作業フォルダのブランチが変わった"
    [ -f "$WT2_DIR/notes/memo.txt" ] || die "前の作業フォルダの memo.txt が消えた"
    [ "$(issue_fields 42)" = "42|$WT||s-me|$WT2" ] || die "作ったIssueの記録が違う: $(cat "$STATE/issues/42.json")"
}

# WT のセッション s-wt が、ブランチ feat/wt を外の作業フォルダで開き、Issue 42 の作業をコミットしないまま残した形。
# 外の作業フォルダの場所を GATE に入れる
make_gate_leftover() {
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 42 "$WT" feat/wt s-wt
    GATE=$(open_gate "$WT_DIR" feat/wt) || die "前提: 外の作業フォルダを開けない"
    [ "$GATE" = "$WT/.claude/worktrees/gate-work-feat-wt" ] || die "前提: 外の作業フォルダの場所が違う: $GATE"
    [ -z "$(cur_branch "$WT_DIR")" ] || die "前提: 会話の作業フォルダがブランチを手放していない"
    printf 'seed\ngate-change\n' >"$GATE/seed.txt"
    put_memo "$GATE"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_gate_leftover() {
    local out
    make_gate_leftover
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{folder} } @{$d->{leftovers}}')" = "$GATE" ] || die "外の作業フォルダだけが出ていない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{gate_work_origin}')" = "$WT" ] || die "gate_work_origin が開いた会話の作業フォルダでない: $out"
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = started,changes,branch ] || die "kinds が started,changes,branch でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{is_self}')" = false ] || die "is_self が偽でない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}{session_id}')" = s-wt ] || die "active_session が開いた会話のセッションでない: $out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[]' ] || die "外の作業フォルダのブランチが branch_only に出た: $out"
    # 同じ作業フォルダの新しい会話から見ても、外の作業フォルダが出る(会話をクリアしたあとなど)
    out=$(check_start "$WT_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{folder} } @{$d->{leftovers}}')" = "$GATE" ] || die "同じ作業フォルダの新しい会話で、外の作業フォルダだけが出ていない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{gate_work_origin}')" = "$WT" ] || die "同じ作業フォルダの gate_work_origin が違う: $out"
    out=$(check_start "$WT_DIR" check-start 42 --session s-wt) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "開いた会話自身に外の作業フォルダが出た: $out"
    ss "$MAIN_DIR" end s-wt || die "end の終了コード $?"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'join ",", @{$d->{leftovers}[0]{kinds}}')" = changes,branch ] || die "end のあとの kinds が違う: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}')" = null ] || die "end のあとも active_session が残った: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_gate_origin_only_for_gate_folder() {
    local out
    put_issue 42 "" feat/wt ""
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" 'exists $d->{leftovers}[0]{gate_work_origin} ? 1 : 0')" = 1 ] || die "gate_work_origin の欄が無い: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{gate_work_origin}')" = null ] || die "会話の作業フォルダの gate_work_origin が null でない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_takeover_gate() {
    local out new head me_head
    make_gate_leftover
    head=$(git -C "$GATE" rev-parse HEAD)
    put_session s-me "$WT2" "$(fkey "$WT2_DIR")" 200
    new="$WT2/.claude/worktrees/gate-work-feat-wt"
    echo mine >"$WT2_DIR/mine.txt"
    out=$(ss "$WT2_DIR" takeover 42 --from "$GATE" --session s-me 2>&1) && die "変更があるのに引き継いだ: $out"
    printf '%s' "$out" | grep -qF mine.txt || die "引き継げない理由に変更が出ない: $out"
    [ -e "$GATE" ] || die "引き継げないのに外の作業フォルダが動いた"
    [ "$(cur_branch "$WT2_DIR")" = feat/wt2 ] || die "引き継げないのにブランチが変わった: $(cur_branch "$WT2_DIR")"
    rm -f "$WT2_DIR/mine.txt"
    me_head=$(git -C "$WT2_DIR" rev-parse HEAD)
    out=$(ss "$WT2_DIR" takeover 42 --from "$GATE" --session s-me) || die "takeover の終了コード $?: $out"
    [ ! -e "$GATE" ] || die "前の場所に外の作業フォルダが残った"
    [ "$(cat "$new/seed.txt")" = "$(printf 'seed\ngate-change')" ] || die "コミットしていない変更が移っていない"
    [ -f "$new/notes/memo.txt" ] || die "git の管理外のファイルが移っていない"
    [ "$(cur_branch "$new")" = feat/wt ] || die "外の作業フォルダのブランチが違う: $(cur_branch "$new")"
    [ "$(git -C "$new" rev-parse HEAD)" = "$head" ] || die "外の作業フォルダの HEAD が動いた"
    [ -z "$(cur_branch "$WT2_DIR")" ] || die "いまの作業フォルダがブランチを手放していない: $(cur_branch "$WT2_DIR")"
    [ "$(git -C "$WT2_DIR" rev-parse HEAD)" = "$me_head" ] || die "いまの作業フォルダの HEAD が動いた"
    [ -z "$(wt_status "$WT2_DIR")" ] || die "いまの作業フォルダに変更ができた: $(wt_status "$WT2_DIR")"
    # 開いた会話の作業フォルダには作りかけが残らないので、handed_over_from に足さない
    [ "$(issue_fields 42)" = "42|$WT2|feat/wt|s-me|" ] || die "Issueの記録が違う: $(cat "$STATE/issues/42.json")"
    printf '%s\n' "$out" | grep -qxF "[parallel] 外の作業フォルダ: $new" || die "外の作業フォルダの場所が出ない: $out"
    printf '%s\n' "$out" | grep -qxF "[parallel] 外の作業フォルダのブランチ: feat/wt" || die "外の作業フォルダのブランチが出ない: $out"
    printf '%s' "$out" | grep -qF seed.txt || die "コミットしていない変更の一覧に seed.txt が無い: $out"
    printf '%s' "$out" | grep -qF notes/memo.txt || die "コミットしていない変更の一覧に memo.txt が無い: $out"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "引き継いだあとに作りかけが出た: $out"
    ss "$WT2_DIR" takeover 42 --from "$new" --session s-me >/dev/null || die "打ち直しの終了コード $?"
    [ "$(issue_fields 42)" = "42|$WT2|feat/wt|s-me|" ] || die "打ち直しで記録が変わった: $(cat "$STATE/issues/42.json")"
}

t_takeover_lists_japanese_names() {
    local out
    make_gate_leftover
    echo memo >"$GATE/メモ.txt"
    out=$(ss "$WT2_DIR" takeover 42 --from "$GATE" --session s-me) || die "takeover の終了コード $?: $out"
    printf '%s' "$out" | grep -qF メモ.txt || die "外の作業フォルダの一覧に日本語のファイル名が出ない: $out"
    put_issue 43 "$WT" "" s-wt
    echo memo >"$WT_DIR/メモ.txt"
    out=$(ss "$WT2_DIR" takeover 43 --from "$WT" --session s-me) || die "takeover の終了コード $?: $out"
    printf '%s' "$out" | grep -qF メモ.txt || die "写したファイルの一覧に日本語のファイル名が出ない: $out"
    out=$(ss "$WT2_DIR" takeover 43 --from "$WT2" --session s-me) || die "takeover の終了コード $?: $out"
    printf '%s' "$out" | grep -qF メモ.txt || die "いまの作業フォルダの一覧に日本語のファイル名が出ない: $out"
}

t_takeover_gate_same_folder() {
    local out
    make_gate_leftover
    out=$(ss "$WT_DIR" takeover 42 --from "$GATE" --session s-me) || die "takeover の終了コード $?: $out"
    [ "$(cat "$GATE/seed.txt")" = "$(printf 'seed\ngate-change')" ] || die "外の作業フォルダの変更が消えた"
    [ -z "$(cur_branch "$WT_DIR")" ] || die "会話の作業フォルダがブランチを取り出した: $(cur_branch "$WT_DIR")"
    [ "$(issue_fields 42)" = "42|$WT|feat/wt|s-me|" ] || die "Issueの記録が違う: $(cat "$STATE/issues/42.json")"
}

t_takeover_gate_failure() {
    local out rc before
    make_gate_leftover
    before=$(cat "$STATE/issues/42.json")
    # 移す先にフォルダがあると移せない
    mkdir -p "$WT2_DIR/.claude/worktrees/gate-work-feat-wt"
    out=$(ss "$WT2_DIR" takeover 42 --from "$GATE" --session s-me 2>&1)
    rc=$?
    [ "$rc" = 1 ] || die "移せないときの終了コードが1でない: $rc $out"
    printf '%s' "$out" | grep -q '^\[parallel\] 引き継げない: .*移す先のフォルダ' || die "移せない理由が出ない: $out"
    [ -f "$GATE/seed.txt" ] || die "外の作業フォルダが消えた"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "移せなかったのに記録が変わった: $(cat "$STATE/issues/42.json")"
}

t_takeover_not_ancestor() {
    local err rc wt2_head
    # 前の作業フォルダ(WT2)のブランチに、いまの作業フォルダ(WT)に無いコミットがある
    echo only >"$WT2_DIR/wt2-only.txt"
    git -C "$WT2_DIR" add -A
    git -C "$WT2_DIR" "${GITC[@]}" commit -q -m wt2-only
    wt2_head=$(git -C "$WT2_DIR" rev-parse HEAD)
    put_memo "$WT2_DIR"
    err=$(ss "$WT_DIR" takeover 42 --from "$WT2" --session s-me 2>&1 >/dev/null)
    rc=$?
    [ "$rc" = 1 ] || die "終了コードが1でない: $rc: $err"
    [ -z "$(wt_status "$WT_DIR")" ] || die "何かを写した: $(wt_status "$WT_DIR")"
    [ "$(cur_branch "$WT_DIR")" = feat/wt ] || die "いまのブランチが変わった"
    [ "$(cur_branch "$WT2_DIR")" = feat/wt2 ] || die "前の作業フォルダのブランチが変わった"
    [ -f "$WT2_DIR/notes/memo.txt" ] || die "前の作業フォルダの memo.txt が消えた"
    [ ! -f "$STATE/issues/42.json" ] || die "止まったのにIssueの記録を書いた"
    printf '%s' "$err" | grep -q "含まれていない" || die "土台が含まれていないことを出さない: $err"
    printf '%s' "$err" | grep -q "取り込んでから" || die "次の手(取り込む)を出さない: $err"
    printf '%s' "$err" | grep -qF "/start" || die "次の手(/start)を出さない: $err"
    printf '%s' "$err" | grep -qF "$wt2_head" || die "前の作業フォルダの HEAD を出さない: $err"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_takeover_from_self() {
    local out before
    put_session s-old "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 42 "$WT" feat/wt s-old
    put_memo "$WT_DIR"
    echo change >"$WT_DIR/work.txt"
    before=$(wt_status "$WT_DIR")
    out=$(ss "$WT_DIR" takeover 42 --from "$WT" --session s-new) || die "takeover の終了コード $?: $out"
    [ "$(wt_status "$WT_DIR")" = "$before" ] || die "作りかけが変わった: $(wt_status "$WT_DIR")"
    [ "$(cur_branch "$WT_DIR")" = feat/wt ] || die "ブランチが変わった"
    [ "$(issue_fields 42)" = "42|$WT|feat/wt|s-new|" ] || die "Issueの記録が session_id だけの書き換えでない: $(cat "$STATE/issues/42.json")"
    [ "$(pj "$(cat "$STATE/issues/42.json")" '$d->{updated_at}')" != 1 ] || die "updated_at が書き直されていない"
    printf '%s' "$out" | grep -qF notes/ || die "作りかけの一覧に notes/ が無い: $out"
    printf '%s' "$out" | grep -qF work.txt || die "作りかけの一覧に work.txt が無い: $out"
    printf '%s' "$out" | grep -q "いまのブランチ: feat/wt\$" || die "いまのブランチが出ない: $out"
    out=$(check_start "$WT_DIR" check-start 42 --session s-new) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "引き継いだ作りかけが leftovers に出た: $out"
    # Issueの記録のブランチがいまのブランチでなければ、コミットしていない変更を持ったまま切り替える
    git -C "$MAIN_DIR" branch -q feat/extra "$SEED_SHA"
    put_issue 43 "$WT" feat/extra s-old
    ss "$WT_DIR" takeover 43 --from "$WT_DIR" --session s-new >/dev/null || die "ブランチの違う takeover の終了コード $?"
    [ "$(cur_branch "$WT_DIR")" = feat/extra ] || die "Issueの記録のブランチに切り替わっていない: $(cur_branch "$WT_DIR")"
    [ "$(wt_status "$WT_DIR")" = "$before" ] || die "切り替えで作りかけが変わった: $(wt_status "$WT_DIR")"
}

t_takeover_branch_remote() {
    local remote_sha rc
    # リモートにだけ feat/extra がある(リモートのブランチの記録もまだ無い)
    git init -q --bare "$ORIGIN_DIR"
    remote_sha=$(git -C "$MAIN_DIR" "${GITC[@]}" commit-tree -p "$SEED_SHA" -m remote "$SEED_SHA^{tree}")
    # origin を足す前に送る(Git 2.56 から、送り先の URL が足したリモートと同じだとリモートのブランチの記録ができるため)
    git -C "$MAIN_DIR" push -q "$ORIGIN_DIR" "$remote_sha:refs/heads/feat/extra" || die "リモートに push できない"
    git -C "$MAIN_DIR" remote add origin "$ORIGIN_DIR"
    ! git -C "$MAIN_DIR" show-ref --quiet feat/extra || die "前提: ローカルに feat/extra の記録がある"
    put_issue 42 "" feat/extra ""
    echo dirty >"$WT2_DIR/dirty.txt"
    ss "$WT2_DIR" takeover 42 --branch feat/extra --session s-me >/dev/null 2>&1
    rc=$?
    [ "$rc" = 1 ] || die "きれいでないときの終了コードが1でない: $rc"
    [ "$(cur_branch "$WT2_DIR")" = feat/wt2 ] || die "きれいでないのに切り替えた"
    ! git -C "$MAIN_DIR" show-ref --verify --quiet refs/heads/feat/extra || die "きれいでないのにブランチを作った"
    rm -f "$WT2_DIR/dirty.txt"
    ss "$WT2_DIR" takeover 42 --branch feat/extra --session s-me >/dev/null || die "takeover の終了コード $?"
    [ "$(cur_branch "$WT2_DIR")" = feat/extra ] || die "feat/extra に切り替わっていない: $(cur_branch "$WT2_DIR")"
    [ "$(git -C "$WT2_DIR" rev-parse HEAD)" = "$remote_sha" ] || die "リモートのブランチのコミットでない"
    [ "$(git -C "$WT2_DIR" rev-parse --abbrev-ref 'feat/extra@{upstream}')" = origin/feat/extra ] || die "リモートのブランチを追っていない"
    [ "$(issue_fields 42)" = "42|$WT2|feat/extra|s-me|" ] || die "Issueの記録が違う: $(cat "$STATE/issues/42.json")"
    git -C "$MAIN_DIR" branch -q feat/extra2 "$SEED_SHA"
    put_issue 43 "" feat/extra2 ""
    ss "$MAIN_DIR" takeover 43 --branch feat/extra2 --session s-x >/dev/null || die "ローカルのブランチの takeover の終了コード $?"
    [ "$(cur_branch "$MAIN_DIR")" = feat/extra2 ] || die "ローカルの feat/extra2 に切り替わっていない"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_takeover_then_check_start() {
    local out
    make_wt_leftover
    put_session s-me "$WT2" "$(fkey "$WT2_DIR")" 200
    ss "$WT2_DIR" takeover 42 --from "$WT" --session s-me >/dev/null || die "takeover の終了コード $?"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "引き継いだあとに前の worktree か自分の作りかけが出た: $out"
    [ "$(pj "$out" '$d->{branch_only}')" = '[]' ] || die "引き継いだブランチが branch_only に出た: $out"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-x) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{folder} } @{$d->{leftovers}}')" = "$WT2" ] || die "引き継いだ作業フォルダだけが出ていない: $out"
    [ "$(pj "$out" '$d->{leftovers}[0]{active_session}{session_id}')" = s-me ] || die "引き継いだセッションが active_session に出ない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_takeover_back_unhides_receiver() {
    local out
    make_wt_leftover
    # 前に WT2 から WT へ引き継いでいた(WT2 が handed_over_from に入っている)
    put_issue 42 "$WT" feat/wt s-wt "[\"$WT2\"]"
    ss "$WT2_DIR" takeover 42 --from "$WT" --session s-me >/dev/null || die "takeover の終了コード $?"
    [ "$(issue_fields 42)" = "42|$WT2|feat/wt|s-me|$WT" ] || die "引き継いだ先が handed_over_from から外れていない: $(cat "$STATE/issues/42.json")"
    out=$(check_start "$MAIN_DIR" check-start 42 --session s-x) || die "$out"
    [ "$(pj "$out" 'join ",", map { $_->{folder} } @{$d->{leftovers}}')" = "$WT2" ] || die "引き継いだ先の作りかけが隠れた: $out"
}

t_takeover_apply_conflict_restores() {
    local err rc
    # いまの作業フォルダ(WT)は seed.txt を直したコミットを持ち、前の作業フォルダ(WT2)は同じ行を別に直している
    printf 'seed-wt\n' >"$WT_DIR/seed.txt"
    git -C "$WT_DIR" add -A
    git -C "$WT_DIR" "${GITC[@]}" commit -q -m seed-wt
    printf 'seed-wt2\n' >"$WT2_DIR/seed.txt"
    put_memo "$WT2_DIR"
    err=$(ss "$WT_DIR" takeover 42 --from "$WT2" --session s-me 2>&1 >/dev/null)
    rc=$?
    [ "$rc" = 1 ] || die "終了コードが1でない: $rc: $err"
    [ -z "$(wt_status "$WT_DIR")" ] || die "いまの作業フォルダが元に戻っていない: $(wt_status "$WT_DIR")"
    [ "$(cat "$WT_DIR/seed.txt")" = seed-wt ] || die "いまの作業フォルダの seed.txt が戻っていない"
    [ ! -e "$WT_DIR/notes" ] || die "写したファイルが消えていない"
    [ "$(cur_branch "$WT_DIR")" = feat/wt ] || die "いまのブランチが変わった"
    [ "$(cat "$WT2_DIR/seed.txt")" = seed-wt2 ] || die "前の作業フォルダの seed.txt が変わった"
    [ -f "$WT2_DIR/notes/memo.txt" ] || die "前の作業フォルダの memo.txt が消えた"
    [ ! -f "$STATE/issues/42.json" ] || die "失敗したのにIssueの記録を書いた"
}

t_takeover_apply_failure_reopens_branch() {
    local real_git rc
    make_wt_leftover
    real_git=$(command -v git)
    mkdir -p "$TMP_ROOT/gitapplyfail"
    # apply だけが失敗する git
    cat >"$TMP_ROOT/gitapplyfail/git" <<EOF
#!/bin/bash
case " \$* " in *" apply "*) echo "error: patch failed" >&2; exit 1 ;; esac
exec "$real_git" "\$@"
EOF
    chmod +x "$TMP_ROOT/gitapplyfail/git"
    (PATH="$TMP_ROOT/gitapplyfail:$PATH" ss "$WT2_DIR" takeover 42 --from "$WT" --session s-me >/dev/null 2>&1)
    rc=$?
    [ "$rc" = 1 ] || die "終了コードが1でない: $rc"
    [ "$(cur_branch "$WT2_DIR")" = feat/wt2 ] || die "いまの作業フォルダが前のブランチに戻っていない: $(cur_branch "$WT2_DIR")"
    [ -z "$(wt_status "$WT2_DIR")" ] || die "いまの作業フォルダに写したものが残っている: $(wt_status "$WT2_DIR")"
    [ "$(cur_branch "$WT_DIR")" = feat/wt ] || die "前の作業フォルダがブランチを開き直していない"
    [ -f "$WT_DIR/notes/memo.txt" ] || die "前の作業フォルダの memo.txt が消えた"
    [ "$(issue_fields 42)" = "42|$WT|feat/wt|s-wt|" ] || die "失敗したのにIssueの記録を書き直した: $(cat "$STATE/issues/42.json")"
}

t_takeover_dirty_refused() {
    local rc exclude
    make_wt_leftover
    # 無視されているファイルは、きれいさの確かめに数えない
    exclude="$(git -C "$MAIN_DIR" rev-parse --path-format=absolute --git-common-dir)/info/exclude"
    mkdir -p "${exclude%/*}"
    echo ignored.txt >>"$exclude"
    echo x >"$WT2_DIR/ignored.txt"
    echo x >"$WT2_DIR/untracked.txt"
    ss "$WT2_DIR" takeover 42 --from "$WT" --session s-me >/dev/null 2>&1
    rc=$?
    [ "$rc" = 1 ] || die "git の管理外のファイルがあるときの終了コードが1でない: $rc"
    [ "$(cur_branch "$WT_DIR")" = feat/wt ] || die "止まったのに前の作業フォルダのブランチを手放させた"
    [ "$(cur_branch "$WT2_DIR")" = feat/wt2 ] || die "止まったのに切り替えた"
    [ "$(issue_fields 42)" = "42|$WT|feat/wt|s-wt|" ] || die "止まったのにIssueの記録を書き直した"
    rm -f "$WT2_DIR/untracked.txt"
    ss "$WT2_DIR" takeover 42 --from "$WT" --session s-me >/dev/null || die "無視されているファイルだけのときに止まった: $?"
    rm -f "$WT2_DIR/ignored.txt"
}

t_takeover_usage() {
    local rc
    put_issue 42 "$WT" feat/wt s-wt
    for args in "takeover 42" "takeover 42 --from $WT --branch feat/wt" "takeover --from $WT" \
        "takeover 42 --from $WORK/NoSuchFolder" "takeover 42 --branch"; do
        # shellcheck disable=SC2086
        ss "$WT2_DIR" $args >/dev/null 2>&1
        rc=$?
        [ "$rc" = 64 ] || die "'$args' の終了コードが64でない: $rc"
    done
    [ "$(cur_branch "$WT2_DIR")" = feat/wt2 ] || die "誤った呼び方で切り替えた"
    [ "$(issue_fields 42)" = "42|$WT|feat/wt|s-wt|" ] || die "誤った呼び方でIssueの記録を書き直した"
}

# claim を呼び、終了コードを CLAIM_RC に、標準エラーを CLAIM_ERR に入れる
claim_rc() { # <フォルダ> <引数>...
    ss "$1" claim "${@:2}" >/dev/null 2>"$WORK/claim-err.txt"
    CLAIM_RC=$?
    CLAIM_ERR=$(cat "$WORK/claim-err.txt")
}

t_claim_refuses_other_reservation() {
    local before want
    # WT のセッション s-wt が check-start で予約した(branch が空)
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 100
    put_session s-me "$WT2" "$(fkey "$WT2_DIR")" 200
    put_issue 42 "$WT" "" s-wt
    before=$(cat "$STATE/issues/42.json")
    claim_rc "$WT2_DIR" 42 --branch feat/wt2 --session s-me
    [ "$CLAIM_RC" = 1 ] || die "ほかの作業フォルダの予約への claim の終了コードが1でない: $CLAIM_RC: $CLAIM_ERR"
    want="[parallel] 着手できない: Issue #42 は、別のセッション(作業フォルダ $WT、セッション s-wt)が着手したものとして記録されている。"
    case "$CLAIM_ERR" in "$want"*) ;; *) die "標準エラーの文が違う: $CLAIM_ERR" ;; esac
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "ほかのセッションの予約を書き換えた: $(cat "$STATE/issues/42.json")"
    [ ! -e "$LOCK" ] || die "断ったあとに錠を残した"
    put_issue 42 "$WT" feat/wt ""
    before=$(cat "$STATE/issues/42.json")
    claim_rc "$WT2_DIR" 42 --branch feat/wt2 --session s-me
    [ "$CLAIM_RC" = 1 ] || die "session_id が空でほかの作業フォルダの記録への claim の終了コードが1でない: $CLAIM_RC"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "session_id が空の、ほかの作業フォルダの記録を書き換えた"
    put_issue 42 "$WT2" "" s-wt
    before=$(cat "$STATE/issues/42.json")
    claim_rc "$WT2_DIR" 42 --branch feat/wt2 --session s-me
    [ "$CLAIM_RC" = 1 ] || die "同じ作業フォルダのほかのセッションの記録への claim の終了コードが1でない: $CLAIM_RC"
    case "$CLAIM_ERR" in *"作業フォルダ $WT2、セッション s-wt)"*) ;; *) die "標準エラーに記録の作業フォルダとセッションが出ない: $CLAIM_ERR" ;; esac
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "同じ作業フォルダのほかのセッションの記録を書き換えた"
}

t_claim_writes_own_or_free_record() {
    local upper
    put_session s-me "$WT" "$(fkey "$WT_DIR")" 100
    check_start "$WT_DIR" check-start 42 --session s-me >/dev/null || die "check-start が成り立たない"
    [ "$(issue_fields 42)" = "42|$WT||s-me|" ] || die "前提: 自分の予約が無い: $(cat "$STATE/issues/42.json")"
    claim_rc "$WT_DIR" 42 --branch feat/wt --session s-me
    [ "$CLAIM_RC" = 0 ] || die "自分の予約への claim の終了コードが0でない: $CLAIM_RC: $CLAIM_ERR"
    [ "$(issue_fields 42)" = "42|$WT|feat/wt|s-me|" ] || die "自分の予約に branch を書いていない: $(cat "$STATE/issues/42.json")"
    [ ! -e "$LOCK" ] || die "claim のあとに錠を残した"
    claim_rc "$WT_DIR" 43 --branch feat/wt --session s-me
    [ "$CLAIM_RC" = 0 ] || die "記録の無い claim の終了コードが0でない: $CLAIM_RC: $CLAIM_ERR"
    [ "$(issue_fields 43)" = "43|$WT|feat/wt|s-me|" ] || die "記録の無い claim の記録が違う: $(cat "$STATE/issues/43.json")"
    put_issue 44 "" feat/old ""
    claim_rc "$WT_DIR" 44 --branch feat/wt --session s-me
    [ "$CLAIM_RC" = 0 ] || die "prune が残した記録への claim の終了コードが0でない: $CLAIM_RC: $CLAIM_ERR"
    [ "$(issue_fields 44)" = "44|$WT|feat/wt|s-me|" ] || die "prune が残した記録を書き直していない: $(cat "$STATE/issues/44.json")"
    # 作業フォルダを比べるときは core.ignorecase に従う
    if [ "$(git -C "$MAIN_DIR" config --get core.ignorecase)" = true ]; then
        upper=$(printf '%s' "$WT" | tr 'abcdefghijklmnopqrstuvwxyz' 'ABCDEFGHIJKLMNOPQRSTUVWXYZ')
        put_issue 45 "$upper" "" s-me
        claim_rc "$WT_DIR" 45 --branch feat/wt --session s-me
        [ "$CLAIM_RC" = 0 ] || die "大文字と小文字だけが違う作業フォルダの自分の予約を断った: $CLAIM_RC: $CLAIM_ERR"
        [ "$(issue_fields 45)" = "45|$WT|feat/wt|s-me|" ] || die "大文字と小文字だけが違う自分の予約に書いていない: $(cat "$STATE/issues/45.json")"
    fi
}

t_claim_without_session_id_writes() {
    # このセッションのIDが空(--session も KP_SESSION_ID も無く、いまの作業フォルダにセッションの記録も無い)なら、
    # いまの作業フォルダの記録は、session_id が空でなくても断らずに書き直す
    unset KP_SESSION_ID
    [ ! -d "$STATE/sessions" ] || [ -z "$(ls "$STATE/sessions")" ] || die "前提: セッションの記録がある"
    put_issue 42 "$MAIN" "" s-other
    claim_rc "$MAIN_DIR" 42 --branch main
    [ "$CLAIM_RC" = 0 ] || die "IDが空のセッションの claim を断った: $CLAIM_RC: $CLAIM_ERR"
    [ "$(issue_fields 42)" = "42|$MAIN|main||" ] || die "IDが空のセッションの claim が記録を書き直していない: $(cat "$STATE/issues/42.json")"
    [ ! -e "$LOCK" ] || die "claim のあとに錠を残した"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_end_then_check_start_takes_reservation() {
    local out before
    # WT のセッション s-wt が先に予約し、WT2 のセッション s-me には started で出る
    put_session s-wt "$WT" "$(fkey "$WT_DIR")" 100
    put_session s-me "$WT2" "$(fkey "$WT2_DIR")" 200
    check_start "$WT_DIR" check-start 42 --session s-wt >/dev/null || die "先の check-start が成り立たない"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}[0]{kinds}')" = '["started"]' ] || die "前提: 先の予約が started で出ない: $out"
    # 所有者が「やめた」と答えたので、s-wt の記録を消してから調べ直す
    ss "$WT2_DIR" end s-wt || die "end の終了コード $?"
    out=$(check_start "$WT2_DIR" check-start 42 --session s-me) || die "$out"
    [ "$(pj "$out" '$d->{leftovers}')" = '[]' ] || die "end のあとも leftovers が空でない: $out"
    [ "$(issue_fields 42)" = "42|$WT2||s-me|" ] || die "予約がこのセッションのものに書き換わっていない: $(cat "$STATE/issues/42.json")"
    before=$(cat "$STATE/issues/42.json")
    claim_rc "$WT_DIR" 42 --branch feat/wt --session s-wt
    [ "$CLAIM_RC" = 1 ] || die "やめたセッションの claim の終了コードが1でない: $CLAIM_RC: $CLAIM_ERR"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "やめたセッションの claim が記録を書き換えた: $(cat "$STATE/issues/42.json")"
}

t_claim_lock_held_refused() {
    local before
    hold_lock
    BASH_ENV="$TMP_ROOT/fastclock.sh" claim_rc "$WT_DIR" 42 --branch feat/wt --session s-me
    [ "$CLAIM_RC" = 69 ] || die "錠がほかに持たれたままなのに claim の終了コードが69でない: $CLAIM_RC: $CLAIM_ERR"
    case "$CLAIM_ERR" in *'[parallel]'*records.lock*) ;; *) die "標準エラーに [parallel] で始まる錠の理由が無い: $CLAIM_ERR" ;; esac
    [ ! -f "$STATE/issues/42.json" ] || die "錠を取れないのに記録を書いた: $(cat "$STATE/issues/42.json")"
    [ -d "$LOCK" ] || die "ほかのセッションの錠を消した"
    put_issue 42 "$WT" "" s-me
    before=$(cat "$STATE/issues/42.json")
    BASH_ENV="$TMP_ROOT/fastclock.sh" claim_rc "$WT_DIR" 42 --branch feat/wt --session s-me
    [ "$CLAIM_RC" = 69 ] || die "錠がほかに持たれたままなのに claim の終了コードが69でない(予約があるとき): $CLAIM_RC"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "錠を取れないのに記録を書き換えた: $(cat "$STATE/issues/42.json")"
    [ -d "$LOCK" ] || die "ほかのセッションの錠を消した(予約があるとき)"
}

t_takeover_lock() {
    local before out rc real_perl
    put_session s-old "$WT" "$(fkey "$WT_DIR")" 100
    put_issue 42 "$WT" feat/wt s-old
    before=$(cat "$STATE/issues/42.json")
    hold_lock
    out=$(BASH_ENV="$TMP_ROOT/fastclock.sh" ss "$WT_DIR" takeover 42 --from "$WT" --session s-new 2>"$WORK/err.txt")
    rc=$?
    [ "$rc" = 69 ] || die "錠がほかに持たれたままなのに takeover の終了コードが69でない: $rc: $out $(cat "$WORK/err.txt")"
    grep -q 'records.lock' "$WORK/err.txt" || die "標準エラーに錠の理由が無い: $(cat "$WORK/err.txt")"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "錠を取れないのに記録を書き換えた: $(cat "$STATE/issues/42.json")"
    [ -d "$LOCK" ] || die "ほかのセッションの錠を消した"
    rmdir "$LOCK"
    real_perl=$(command -v perl)
    mkdir -p "$TMP_ROOT/handedfail"
    # handed_over_from を求める perl(_kp_ss_handed_json)だけが失敗する perl
    cat >"$TMP_ROOT/handedfail/perl" <<EOF
#!/bin/bash
case "\$*" in *'push @out, \$prev'*) echo "fake perl failure" >&2; exit 1 ;; esac
exec "$real_perl" "\$@"
EOF
    chmod +x "$TMP_ROOT/handedfail/perl"
    PATH="$TMP_ROOT/handedfail:$PATH" ss "$WT_DIR" takeover 42 --from "$WT" --session s-new >/dev/null 2>&1
    rc=$?
    [ "$rc" = 69 ] || die "記録を読めないのに takeover の終了コードが69でない: $rc"
    [ ! -e "$LOCK" ] || die "記録を読めなかったときに錠を残した"
    [ "$(cat "$STATE/issues/42.json")" = "$before" ] || die "記録を読めないのに書き換えた"
    # takeover は記録の持ち主を確かめずに書き直す
    ss "$WT_DIR" takeover 42 --from "$WT" --session s-new >/dev/null || die "takeover の終了コード $?"
    [ "$(issue_fields 42)" = "42|$WT|feat/wt|s-new|" ] || die "Issueの記録が書き直されていない: $(cat "$STATE/issues/42.json")"
    [ ! -e "$LOCK" ] || die "引き継いだあとに錠を残した"
}

echo "--- check-start: 同じ作業フォルダの別のセッション(要件5.1・5.2)"
run_test "同じ作業フォルダに別の作業中のセッションの記録があると folder_conflict に出る" t_folder_conflict
run_test "同じ作業フォルダの、Issueの記録の無いセッション(着手していない記録)は folder_conflict に出ない" t_folder_conflict_idle_ignored
run_test "--session が無いときは、いまの作業フォルダのいちばん古い記録を自分として除く" t_folder_conflict_without_session
run_test "end のあとの check-start では folder_conflict が空になる" t_end_clears_conflict
run_test "end はパスを含むIDを受け付けない" t_end_rejects_path

echo "--- check-start: Issueの作りかけ(要件4.1・4.2)"
run_test "別の worktree のコミットしていない変更が leftovers に出て、セッションの記録の有無が active_session に出る" t_leftover_other_worktree
run_test "いまの作業フォルダの作りかけは is_self が真で出る" t_leftover_self
run_test "自分が claim した作りかけは leftovers に出ない" t_leftover_own_claim_excluded
run_test "Issueの記録のブランチを開いた worktree が leftovers に出て、コミットしていない変更があれば changes も付く" t_leftover_issue_branch
run_test "handed_over_from の作業フォルダは leftovers に出ない" t_leftover_handed_over_excluded
run_test "どこでも開かれていないIssueのブランチが branch_only に出る" t_branch_only
run_test "PR がマージ済みのIssueのブランチは branch_only に出ず、着手の予約が書かれる" t_branch_only_merged
run_test "PR がマージ済みのブランチを開いた worktree は、leftovers に出ない" t_leftover_branch_merged
run_test "マージ済みかが分からないときは、これまでどおり branch_only に出る" t_branch_only_merged_unknown

echo "--- check-start: 作業中のセッションの数(要件3.6)"
run_test "capacity に自分以外の作業中のセッションが出る" t_capacity
run_test "capacity は返答している途中のセッションだけを数える(#520)" t_capacity_only_responding
run_test "folder_conflict と leftovers は返答しているかによらない(#520)" t_conflict_and_leftover_ignore_responding

echo "--- claim"
run_test "claim がIssueの記録を書き、prune が残した記録は書き直し、ほかの作業フォルダとセッションの記録は終了コード1で断る" t_claim
run_test "claim は誤った呼び方で記録を書かない" t_claim_usage
run_test "非公開のリポジトリの Issue の着手を、同じ番号の公開の Issue と分けて記録する" t_private_issue
run_test "check-start・claim は docker を呼ばない" t_no_docker_in_check_start

echo "--- 記録の錠"
run_test "錠がほかに持たれたままなら check-start は終了コード69で終わり、その錠を消さない" t_lock_held_refused
run_test "60秒より古い錠は壊して取り直し、check-start は錠を返して終わる" t_lock_stale_broken
run_test "無くなった作業フォルダの記録は錠を取る前に調べ、錠を取る直前に作られた作業フォルダの着手を見落とさない" t_gone_sessions_checked_before_lock
run_test "錠の中の調べが失敗したら、check-start は終了コード69で終わり、錠を残さない" t_lock_released_on_failure

echo "--- check-start の着手の予約"
run_test "何も見つからなければ、check-start はいまの作業フォルダとこのセッションの予約を書く" t_reserve_when_nothing_found
run_test "ほかの worktree の作業中のセッションの予約は started で出て、予約は書き換わらない" t_reserve_other_session_started
run_test "予約したセッションの記録が無ければ leftovers は空で、予約がこのセッションに書き換わる" t_reserve_closed_session_rewritten
run_test "同じセッションの打ち直しでは leftovers が空で、updated_at だけが変わる" t_reserve_same_session_rerun
run_test "予約の session_id が空なら started を出さない" t_reserve_empty_session_id_not_started
run_test "予約を書けなければ終了コード69で、錠が残らない" t_reserve_write_failure
run_test "2つの worktree から同時に check-start を呼ぶと、片方だけが空を返し、予約はそのセッションのもの(10回)" t_reserve_concurrent

echo "--- prune(要件4.5)"
run_test "prune は、作業フォルダが残っている記録を変えず、片付けるものが無ければ docker を呼ばない" t_prune_callable
run_test "worktree を git worktree remove で消したあとも、ブランチが残っていれば issues の記録が folder を空にして残り、check-start の branch_only に出る" t_prune_branch_kept
run_test "ブランチも消したあとは記録が消える" t_prune_branch_gone
run_test "ディレクトリだけを消した worktree は git worktree prune で外れ、そのブランチに git switch できる" t_prune_worktree_prune
run_test "消えた作業フォルダのセッションの記録が消え、残っている作業フォルダの記録は残る" t_prune_sessions
run_test "消えた作業フォルダの鍵のボリュームと DB が消え、残っている作業フォルダのものは消えない" t_prune_volumes_and_db
run_test "db が動いていなければ DB の片付けを飛ばしてボリュームは消し、記録は残す" t_prune_db_not_running
run_test "Docker につながらなければボリュームも DB も消さず、鍵と名前を標準エラーに出し、記録は残す" t_prune_docker_unreachable
run_test "使用中で消せなかったボリュームを名前つきで標準エラーに出し、消せたものだけを消したと出す" t_prune_volume_failures_reported
run_test "取り戻しの条件に当たる残った枠を取り戻し、ui のコンテナを消してからボリュームを消す" t_prune_slots
run_test "check-start は最初に prune を行い、手で打った prune は片付けたことを出す" t_prune_quiet_in_check_start
run_test "作業フォルダの一覧を取れないときは、記録もボリュームも消さない" t_prune_skips_without_worktree_list
run_test "Docker につながらないときは記録が書き換わらずに残って名前が標準エラーに出て、Docker が戻ってから打ち直すとボリュームと DB を消して記録が片付く" t_prune_retry_after_docker_back
run_test "消せなかった作業フォルダのセッションの記録は残り、check-start の capacity.active に出ない" t_prune_kept_not_active
run_test "Docker につながらず記録が残っているときも、ブランチは check-start の branch_only に出る" t_prune_branch_only_while_kept
run_test "記録が残っていても、prune は無くなった作業フォルダのラベルのコンテナを消し、その鍵の枠を取り戻す" t_prune_frees_slots_while_kept
run_test "片付けている間に別のセッションが取った枠は、mv に -T が無くても残り、同じ番号をほかに取られない" t_prune_restores_retaken_slot
run_test "Docker につながらないときと docker rm -f でコンテナを消せないときは、無くなった作業フォルダの鍵の枠を取り戻さない" t_prune_unreachable_keeps_slots
run_test "記録が残っているときに check-start を呼ぶと、標準エラーに消せなかった名前が出て、標準出力の JSON は正しく読める" t_check_start_reports_kept

echo "--- takeover(要件1.1・1.2・4.3〜4.6)"
run_test "別の worktree のコミットしていない変更とブランチが写り、前の worktree の中身は消えない" t_takeover_copies_from_other_worktree
run_test "前の worktree はブランチを手放して detached になる" t_takeover_releases_branch
run_test "古い main にいた前の作業フォルダからの引き継ぎで、新しい main のコミットが取り消されない" t_takeover_keeps_newer_main
run_test "前の HEAD がいまの HEAD の先祖でなければ、何も写さずに終了コード1で止まり、次の手を出す" t_takeover_not_ancestor
run_test "--from がいまの作業フォルダのとき、作りかけが残ったまま記録の session_id だけが書き換わる" t_takeover_from_self
run_test "--branch でリモートにだけあるブランチを取得して切り替える" t_takeover_branch_remote
run_test "引き継いだあとの check-start は前の worktree も自分の作りかけも出さない" t_takeover_then_check_start
run_test "引き継ぎを戻したときは、引き継いだ先の作業フォルダが handed_over_from から外れる" t_takeover_back_unhides_receiver
run_test "写しが食い違って git apply が失敗したら、いまの作業フォルダを元に戻して終了コード1で終わる" t_takeover_apply_conflict_restores
run_test "git apply が失敗したら、前の作業フォルダにブランチを開き直させる" t_takeover_apply_failure_reopens_branch
run_test "いまの作業フォルダに無視されていない git の管理外のファイルがあれば、何もせずに終了コード1で終わる" t_takeover_dirty_refused
run_test "takeover は誤った呼び方で何も変えない" t_takeover_usage
run_test "外の作業フォルダの作りかけは、開いた会話の作業フォルダとセッションを添えて1つだけ出て、開いた会話自身には出ない" t_gate_leftover
run_test "外の作業フォルダでない作りかけの gate_work_origin は null になる" t_gate_origin_only_for_gate_folder
run_test "--from が外の作業フォルダのとき、外の作業フォルダを変更ごと移し、いまの作業フォルダはブランチを手放すだけで、コミットとファイルを変えない" t_takeover_gate
run_test "core.quotePath が true でも、引き継ぎの一覧に日本語のファイル名がそのまま出る" t_takeover_lists_japanese_names
run_test "--from がいまの作業フォルダから開いた外の作業フォルダのとき、記録だけを書き直す" t_takeover_gate_same_folder
run_test "外の作業フォルダを移せなければ終了コード1で理由を出し、記録を変えない" t_takeover_gate_failure

echo "--- claim の断りと、claim と takeover の錠"
run_test "ほかの作業フォルダの予約があると claim は終了コード1で断り、記録を書き換えない" t_claim_refuses_other_reservation
run_test "自分の予約・記録が無いとき・prune が残した記録には claim が書く" t_claim_writes_own_or_free_record
run_test "このセッションのIDが空なら、いまの作業フォルダの記録は session_id が空でなくても claim が書く" t_claim_without_session_id_writes
run_test "end で予約したセッションの記録を消したあとの check-start は、予約をこのセッションに書き換え、先のセッションの claim は断られる" t_end_then_check_start_takes_reservation
run_test "錠がほかに持たれたままなら claim は終了コード69で終わり、記録を書かず、その錠を消さない" t_claim_lock_held_refused
run_test "takeover は錠の中で記録を書き直し、錠を取れなければ終了コード69で終わり、どの経路でも自分の錠を残さない" t_takeover_lock

# 写すテストで置いたファイルを、本体と worktree から消す(git clean は無視されるファイルを消さないため)
clear_include_files() {
    local d
    for d in "$MAIN_DIR" "$WT_DIR"; do
        rm -rf "$d/.gitignore" "$d/.worktreeinclude" "$d/secret.json" "$d/sub" "$d/notignored.txt" "$d/other.txt"
    done
}

put_include_files() {
    clear_include_files
    printf 'secret.json\nsub/\nother.txt\n' >"$MAIN_DIR/.gitignore"
    printf 'secret.json\nsub/conf.env\nnotignored.txt\nother.txt\n' >"$MAIN_DIR/.worktreeinclude"
    printf 'main-secret\n' >"$MAIN_DIR/secret.json"
    mkdir -p "$MAIN_DIR/sub"
    printf 'main-conf\n' >"$MAIN_DIR/sub/conf.env"
    printf 'main-notignored\n' >"$MAIN_DIR/notignored.txt"
    printf 'main-other\n' >"$MAIN_DIR/other.txt"
}

t_folder_kind() {
    local out rc
    out=$(ss "$MAIN_DIR" folder-kind 2>&1)
    [ "$out" = main ] || die "本体のフォルダで main が出ない: $out"
    out=$(ss "$WT_DIR" folder-kind 2>&1)
    [ "$out" = worktree ] || die "worktree で worktree が出ない: $out"
    out=$(ss "$WT_DIR/src" folder-kind 2>&1)
    [ "$out" = worktree ] || die "worktree の下のディレクトリで worktree が出ない: $out"
    out=$(ss "$MAIN_DIR" folder-kind extra 2>/dev/null)
    rc=$?
    [ "$rc" = 64 ] || die "余計な引数で終了コードが64でない: $rc"
    [ -z "$out" ] || die "余計な引数で何かを出した: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_entered_worktree_copies_and_moves_record() {
    local out rc wt_secret wt_conf wt_other wt_notignored
    put_include_files
    printf 'wt-other\n' >"$WT_DIR/other.txt"
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 300
    put_session s-other "$MAIN" "$(fkey "$MAIN_DIR")" 200
    out=$(ss "$WT_DIR" entered-worktree --session s-me 2>"$WORK/err.txt")
    rc=$?
    wt_secret=$(cat "$WT_DIR/secret.json" 2>/dev/null)
    wt_conf=$(cat "$WT_DIR/sub/conf.env" 2>/dev/null)
    wt_other=$(cat "$WT_DIR/other.txt" 2>/dev/null)
    wt_notignored=no
    [ -e "$WT_DIR/notignored.txt" ] && wt_notignored=yes
    clear_include_files
    [ "$rc" = 0 ] || die "終了コードが0でない: $rc: $out $(cat "$WORK/err.txt")"
    [ "$wt_secret" = main-secret ] || die "secret.json が写されていない"
    [ "$wt_conf" = main-conf ] || die "sub/conf.env が写されていない"
    [ "$wt_notignored" = no ] || die "無視されていないファイルを写した"
    [ "$wt_other" = wt-other ] || die "worktree にあるファイルを上書きした"
    printf '%s\n' "$out" | grep -qx '写したファイル:' || die "写したファイルの見出しが無い: $out"
    printf '%s\n' "$out" | grep -qx 'secret.json' || die "一覧に secret.json が無い: $out"
    printf '%s\n' "$out" | grep -qx 'sub/conf.env' || die "一覧に sub/conf.env が無い: $out"
    if printf '%s\n' "$out" | grep -q 'other.txt\|notignored'; then
        die "写していないファイルが一覧にある: $out"
    fi
    out=$(cat "$STATE/sessions/s-me.json")
    [ "$(pj "$out" '$d->{folder}')" = "$WT" ] || die "このセッションの記録の folder が worktree でない: $out"
    [ "$(pj "$out" '$d->{folder_key}')" = "$(fkey "$WT_DIR")" ] || die "このセッションの記録の folder_key が worktree の鍵でない: $out"
    [ "$(pj "$out" '$d->{started_at}')" = 300 ] || die "このセッションの記録のほかの欄が変わった: $out"
    out=$(cat "$STATE/sessions/s-other.json")
    [ "$(pj "$out" '$d->{folder}')" = "$MAIN" ] || die "ほかのセッションの記録を書き直した: $out"
    [ ! -d "$LOCK" ] || die "記録の錠を残した"
    put_include_files
    ss "$WT_DIR" entered-worktree --session s-me >/dev/null 2>&1
    out=$(ss "$WT_DIR" entered-worktree --session s-me 2>&1)
    clear_include_files
    [ "$out" = '写したファイルは無い' ] || die "2回目に写したファイルは無いと出ない: $out"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_entered_worktree_in_main_refused() {
    local out rc wt_secret=no
    put_include_files
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 300
    out=$(ss "$MAIN_DIR" entered-worktree --session s-me 2>"$WORK/err.txt")
    rc=$?
    [ -e "$WT_DIR/secret.json" ] && wt_secret=yes
    clear_include_files
    [ "$rc" = 69 ] || die "本体のフォルダで終了コードが69でない: $rc: $out"
    [ -z "$out" ] || die "本体のフォルダで何かを出した: $out"
    grep -q '^\[parallel\] 写せない:' "$WORK/err.txt" || die "標準エラーに理由が無い: $(cat "$WORK/err.txt")"
    [ "$wt_secret" = no ] || die "本体のフォルダで呼んだのに worktree に写した"
    [ "$(pj "$(cat "$STATE/sessions/s-me.json")" '$d->{folder}')" = "$MAIN" ] || die "本体のフォルダで呼んだのに記録を書き直した"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_entered_worktree_without_session() {
    local out rc
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 300
    out=$(ss "$WT_DIR" entered-worktree 2>"$WORK/err.txt")
    rc=$?
    [ "$rc" = 0 ] || die "セッションのIDが無いときに終了コードが0でない: $rc: $out $(cat "$WORK/err.txt")"
    [ "$out" = '写したファイルは無い' ] || die ".worktreeinclude が無いのに写したファイルは無いと出ない: $out"
    grep -q '^\[parallel\] セッションのIDが渡されなかった' "$WORK/err.txt" || die "標準エラーに書き直さなかったことが無い: $(cat "$WORK/err.txt")"
    [ "$(pj "$(cat "$STATE/sessions/s-me.json")" '$d->{folder}')" = "$MAIN" ] || die "セッションのIDが無いのに記録を書き直した"
    out=$(cd "$WT_DIR" && KP_SESSION_ID=s-me bash "$SESSION" entered-worktree 2>"$WORK/err.txt")
    rc=$?
    [ "$rc" = 0 ] || die "KP_SESSION_ID で渡したときに終了コードが0でない: $rc: $(cat "$WORK/err.txt")"
    [ "$(pj "$(cat "$STATE/sessions/s-me.json")" '$d->{folder}')" = "$WT" ] || die "KP_SESSION_ID で渡したのに記録を書き直さない"
}

t_entered_worktree_no_record() {
    local out rc
    out=$(ss "$WT_DIR" entered-worktree --session s-none 2>"$WORK/err.txt")
    rc=$?
    [ "$rc" = 0 ] || die "記録が無いときに終了コードが0でない: $rc: $out $(cat "$WORK/err.txt")"
    [ ! -e "$STATE/sessions/s-none.json" ] || die "記録が無いのに記録を作った"
}

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
t_entered_worktree_copy_failure() {
    local out rc wt_secret
    put_include_files
    # worktree の sub をファイルにして、sub/conf.env を写せなくする
    printf 'not-a-dir\n' >"$WT_DIR/sub"
    put_session s-me "$MAIN" "$(fkey "$MAIN_DIR")" 300
    out=$(ss "$WT_DIR" entered-worktree --session s-me 2>"$WORK/err.txt")
    rc=$?
    wt_secret=$(cat "$WT_DIR/secret.json" 2>/dev/null)
    clear_include_files
    [ "$rc" = 69 ] || die "写せないファイルがあるのに終了コードが69でない: $rc: $out"
    grep -q '^\[parallel\] 写せない: sub/conf.env' "$WORK/err.txt" || die "標準エラーに写せないファイルが無い: $(cat "$WORK/err.txt")"
    [ "$wt_secret" = main-secret ] || die "写せるファイルを写さなかった"
    [ "$(pj "$(cat "$STATE/sessions/s-me.json")" '$d->{folder}')" = "$WT" ] || die "写せないファイルがあっても記録は書き直す"
}

t_entered_worktree_usage() {
    local out rc a
    for a in 'extra' '--session' '--bogus' '--session ../x'; do
        # shellcheck disable=SC2086 # 空白で引数に分けて渡す
        out=$(ss "$WT_DIR" entered-worktree $a 2>/dev/null)
        rc=$?
        [ "$rc" = 64 ] || die "entered-worktree $a の終了コードが64でない: $rc: $out"
    done
}

echo "--- folder-kind と entered-worktree: 本体のフォルダで開いた会話が worktree に移る(Issue #817)"
run_test "folder-kind は本体のフォルダで main、worktree とその下のディレクトリで worktree を出し、余計な引数は終了コード64" t_folder_kind
run_test "entered-worktree は .worktreeinclude に当たり無視されるファイルのうち worktree に無いものだけを写し、このセッションの記録の作業フォルダを書き直す" t_entered_worktree_copies_and_moves_record
run_test "entered-worktree を本体のフォルダで呼ぶと終了コード69で、写さず記録も書き直さない" t_entered_worktree_in_main_refused
run_test "セッションのIDが無ければ記録を書き直さずに標準エラーに出し、KP_SESSION_ID でも渡せる" t_entered_worktree_without_session
run_test "このセッションの記録が無ければ記録を作らずに終了コード0" t_entered_worktree_no_record
run_test "写せないファイルがあれば、ほかのファイルを写し記録も書き直してから終了コード69" t_entered_worktree_copy_failure
run_test "余計な引数、--session の値が無い、知らないオプション、パスを含むIDは終了コード64" t_entered_worktree_usage

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
