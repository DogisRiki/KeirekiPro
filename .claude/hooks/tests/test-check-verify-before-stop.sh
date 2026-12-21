#!/bin/bash
# =====================================================================
# check-verify-before-stop.sh(作業の終わりに品質チェックを済ませたかを確かめるフック)のテスト
#
# 実行: bash .claude/hooks/tests/test-check-verify-before-stop.sh
# 場合を選んで流す: KP_TEST_CASE='t_bad_record_blocks t_backend_files_use_backend_record' bash .claude/hooks/tests/test-check-verify-before-stop.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
# 一時的な git のリポジトリ(本体)と worktree を作り、フックに Claude Code の Stop フックの入力(JSON)を渡して、
# 終了コード(0 は通す、2 は止める)と標準エラーを確かめる。
# 品質チェックが通った記録 .claude/.state/gate-run-<領域>.txt は、run-check.sh と同じく作業フォルダの最上位に置く。
# 本物のリポジトリの記録(.claude/.state と .git/keirekipro-parallel)には触れない。
# 前提: bash・perl(JSON::PP)・git・GNU touch(-d @<UNIX 秒>)。ホストの Git Bash から流す。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

HOOK="$(cd "$(dirname "$0")/.." && pwd)/check-verify-before-stop.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git が返すパス(Windows では C:/...)と同じ形で比べられるようにする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# --- 一時的なリポジトリ(本体と worktree)
MAIN_DIR="$WORK/RepoMain"
WT_DIR="$WORK/RepoWT"
OUTSIDE_DIR="$WORK/outside"
GITC=(-c user.name=t -c user.email=t@example.com -c commit.gpgsign=false)
git init -q "$MAIN_DIR"
git -C "$MAIN_DIR" checkout -q -B main
for area in frontend backend terraform; do
    mkdir -p "$MAIN_DIR/$area/src"
    echo seed >"$MAIN_DIR/$area/src/a.txt"
done
echo seed >"$MAIN_DIR/README.md"
printf '.claude/.state/\n.claude/worktrees/\n' >"$MAIN_DIR/.gitignore"
git -C "$MAIN_DIR" add -A
git -C "$MAIN_DIR" "${GITC[@]}" commit -q -m seed
SEED=$(git -C "$MAIN_DIR" rev-parse HEAD)
git -C "$MAIN_DIR" worktree add -q "$WT_DIR" -b feat/wt
mkdir -p "$OUTSIDE_DIR"
MAIN=$(git -C "$MAIN_DIR" rev-parse --show-toplevel)
WT=$(git -C "$WT_DIR" rev-parse --show-toplevel)
# worktree の会話から開いた外の作業フォルダ(gate-work.sh が作る場所)と、その記録
OUT="$WT/.claude/worktrees/gate-work-feat-out"
REC_DIR="$(git -C "$MAIN" rev-parse --path-format=absolute --git-common-dir)/keirekipro-gate-work"

# 変更の時刻と記録の時刻の基準(いまより十分前にして、いまの時刻と比べても食い違わないようにする)
T0=$(($(date +%s) - 100000))

pass=0
fail=0

die() {
    printf '%s\n' "$*"
    exit 1
}

# 外の作業フォルダを片付け、2つの作業フォルダを、最初のコミットの状態に戻し、記録を消す(場合の中で足したコミットも戻す)
reset_folders() {
    local d
    if [ -d "$OUT" ]; then
        git -C "$MAIN" worktree remove --force "$OUT"
        git -C "$MAIN" branch -q -D feat/out
    fi
    rm -rf "$REC_DIR"
    for d in "$MAIN" "$WT"; do
        git -C "$d" reset -q --hard "$SEED"
        git -C "$d" clean -q -fdx
    done
}

run_test() { # <テスト名> <関数>
    local name="$1" fn="$2" out
    if [ -n "${KP_TEST_CASE:-}" ]; then
        case " $KP_TEST_CASE " in *" $fn "*) ;; *) return 0 ;; esac
    fi
    reset_folders
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# Stop フックの入力の JSON を作る(cwd が空なら cwd の欄を入れない)
payload() { # <cwd> [<追加のキー> <値>]...
    perl -MJSON::PP -e '
        my ($cwd, @rest) = @ARGV;
        my %d = (session_id => "s-1", hook_event_name => "Stop",
                 transcript_path => "/tmp/transcript.jsonl", permission_mode => "default",
                 stop_reason => "end_turn", last_assistant_message => "done");
        $d{cwd} = $cwd if length $cwd;
        while (@rest) {
            my $k = shift @rest; my $v = shift @rest;
            $d{$k} = $v eq "JSON_TRUE" ? JSON::PP::true : $v eq "JSON_FALSE" ? JSON::PP::false : $v;
        }
        print JSON::PP->new->canonical->encode(\%d);
    ' -- "$@"
}

# フックを呼ぶ。CLAUDE_PROJECT_DIR は第1引数の値にする(空なら設定しない)。
# 終了コードを $RC、標準エラーを $ERR に入れる
call_hook() { # <CLAUDE_PROJECT_DIR> <cwd> [<追加のキー> <値>]...
    local cpd="$1"
    shift
    if [ -n "$cpd" ]; then
        payload "$@" | CLAUDE_PROJECT_DIR="$cpd" bash "$HOOK" >"$WORK/stdout.txt" 2>"$WORK/stderr.txt"
    else
        payload "$@" | env -u CLAUDE_PROJECT_DIR bash "$HOOK" >"$WORK/stdout.txt" 2>"$WORK/stderr.txt"
    fi
    RC=$?
    ERR=$(cat "$WORK/stderr.txt")
}

# ファイルを書き換え、更新時刻を決めた時刻にする
change() { # <作業フォルダ> <パス> <UNIX 秒>
    mkdir -p "$(dirname "$1/$2")"
    echo "changed $3" >>"$1/$2"
    touch -d "@$3" "$1/$2"
}

# 品質チェックが通った記録を書く(run-check.sh の手順6と同じ場所と形)
stamp() { # <作業フォルダ> <領域> <中身>
    mkdir -p "$1/.claude/.state"
    printf '%s\n' "$3" >"$1/.claude/.state/gate-run-$2.txt"
}

# worktree の会話から外の作業フォルダを開いた状態(gate-work.sh open のあとと同じ worktree と記録)を作る
open_outside() {
    git -C "$WT" worktree add -q "$OUT" -b feat/out "$SEED"
    mkdir -p "$REC_DIR"
    printf '{"branch":"feat/out","folder":"%s","origin_folder":"%s","created_at":"2026-12-01T00:00:00Z"}\n' "$OUT" "$WT" >"$REC_DIR/feat-out.json"
}

expect_pass() {
    [ "$RC" = 0 ] || die "通すはずが止めた: 終了コード $RC($ERR)"
}

expect_block() { # <止める理由に出るはずの領域>...
    local a
    [ "$RC" = 2 ] || die "止めるはずが終了コード $RC だった($ERR)"
    case "$ERR" in
        *"品質ゲート未実行の変更があります"*) ;;
        *) die "止める理由の文が出ていない: $ERR" ;;
    esac
    case "$ERR" in
        *"答えを待っている問いが何についての問いかを1行で書いてください"*) ;;
        *) die "問いを書き直すよう促す文が出ていない: $ERR" ;;
    esac
    for a in "$@"; do
        case "$ERR" in
            *"$a"*) ;;
            *) die "止める理由に $a が出ていない: $ERR" ;;
        esac
    done
}

# 止めたうえで、止める理由に挙がった領域の一覧が、与えた一覧(", " 区切り)と同じかを確かめる
# (expect_block は名前を含むかだけを見るので、止める理由にほかの領域が混ざっていないことまで確かめるため)
expect_areas() { # <領域の一覧>
    local got
    [ "$RC" = 2 ] || die "止めるはずが終了コード $RC だった($ERR)"
    got=$(printf '%s\n' "$ERR" | sed -n 's/^品質ゲート未実行の変更があります: //p')
    [ "$got" = "$1" ] || die "止める理由の領域: 期待 '$1' / 実際 '$got'($ERR)"
}

# 外の作業フォルダのことで止めた理由に挙がった領域の一覧が、与えた一覧と同じかを確かめる(空なら、外の作業フォルダの行が無いこと)
expect_outside_areas() { # <領域の一覧>
    local got
    [ "$RC" = 2 ] || die "止めるはずが終了コード $RC だった($ERR)"
    got=$(printf '%s\n' "$ERR" | sed -n "s|^外の作業フォルダ $OUT に、品質ゲート未実行の変更があります: ||p")
    [ "$got" = "$1" ] || die "外の作業フォルダの領域: 期待 '$1' / 実際 '$got'($ERR)"
}

expect_not_in_err() { # <出てはいけない領域>...
    local a
    for a in "$@"; do
        case "$ERR" in
            *"$a"*) die "止める理由に $a が出ている: $ERR" ;;
        esac
    done
}

expect_err_has() { # <止める理由に出るはずの文字列>
    case "$ERR" in
        *"$1"*) ;;
        *) die "止める理由に $1 が出ていない: $ERR" ;;
    esac
}

# ---------------------------------------------------------------------
# 作業フォルダの決め方(要件2.5)

t_worktree_uses_worktree_changes_and_record() {
    # worktree の変更より worktree の記録が新しい。本体フォルダには記録が無く、本体フォルダの変更は記録より新しい
    change "$WT" frontend/src/a.txt $((T0 + 10))
    stamp "$WT" frontend $((T0 + 20))
    change "$MAIN" backend/src/a.txt $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_pass
    # worktree の記録が無ければ、本体フォルダの記録がいくら新しくても止める
    rm -f "$WT/.claude/.state/gate-run-frontend.txt"
    stamp "$MAIN" frontend $((T0 + 99999))
    stamp "$MAIN" backend $((T0 + 99999))
    call_hook "$MAIN" "$WT"
    expect_block frontend
    expect_not_in_err backend
}

t_main_record_newer_but_worktree_change_newer_blocks() {
    stamp "$MAIN" frontend $((T0 + 99999))
    stamp "$WT" frontend $((T0 + 10))
    change "$WT" frontend/src/a.txt $((T0 + 20))
    call_hook "$MAIN" "$WT"
    expect_block frontend
}

t_main_changes_not_counted_from_worktree() {
    # 本体フォルダにだけ記録の無い変更がある。worktree はきれい
    change "$MAIN" frontend/src/a.txt $((T0 + 10))
    change "$MAIN" terraform/src/a.txt $((T0 + 10))
    call_hook "$MAIN" "$WT"
    expect_pass
    # 同じ状態でも、cwd が本体フォルダなら本体フォルダの変更で止める
    call_hook "$MAIN" "$MAIN"
    expect_block frontend terraform
}

t_main_folder_cwd_uses_main_record() {
    change "$MAIN" backend/src/a.txt $((T0 + 10))
    stamp "$MAIN" backend $((T0 + 20))
    # worktree の記録は古い。本体フォルダのセッションは本体フォルダの記録を見る
    stamp "$WT" backend $((T0 + 1))
    call_hook "$MAIN" "$MAIN"
    expect_pass
}

t_ignores_claude_project_dir_when_cwd_given() {
    # CLAUDE_PROJECT_DIR は本体フォルダ(セッションを始めた場所)のまま、cwd が worktree に移った
    change "$MAIN" frontend/src/a.txt $((T0 + 10))
    change "$WT" frontend/src/a.txt $((T0 + 10))
    stamp "$WT" frontend $((T0 + 20))
    call_hook "$MAIN" "$WT"
    expect_pass
    # 逆に、CLAUDE_PROJECT_DIR が worktree でも cwd が本体フォルダなら本体フォルダを見る
    call_hook "$WT" "$MAIN"
    expect_block frontend
}

t_subdir_and_backslash_cwd() {
    change "$WT" frontend/src/a.txt $((T0 + 20))
    stamp "$WT" frontend $((T0 + 10))
    # 下のディレクトリでも最上位の変更と記録を見る(git status のパスは最上位からの相対)
    call_hook "$MAIN" "$WT/frontend/src"
    expect_block frontend
    call_hook "$MAIN" "${WT//\//\\}\\backend"
    expect_block frontend
    stamp "$WT" frontend $((T0 + 30))
    call_hook "$MAIN" "$WT/frontend/src"
    expect_pass
    call_hook "$MAIN" "${WT//\//\\}\\backend"
    expect_pass
}

t_no_cwd_uses_claude_project_dir() {
    change "$WT" frontend/src/a.txt $((T0 + 20))
    stamp "$WT" frontend $((T0 + 10))
    # cwd が無いときは CLAUDE_PROJECT_DIR を使う
    call_hook "$WT" ""
    expect_block frontend
    call_hook "$MAIN" ""
    expect_pass
    # CLAUDE_PROJECT_DIR が下のディレクトリでも最上位を見る
    call_hook "$WT/frontend" ""
    expect_block frontend
}

t_cwd_unresolved_falls_back_to_project_dir() {
    # Claude が作業フォルダの外へ cd したまま終えても、CLAUDE_PROJECT_DIR の作業フォルダの変更で止める
    change "$MAIN" frontend/src/a.txt $((T0 + 20))
    # git のリポジトリの外
    call_hook "$MAIN" "$OUTSIDE_DIR"
    expect_block frontend
    # 無いディレクトリ
    call_hook "$MAIN" "$WORK/no-such-dir"
    expect_block frontend
    # CLAUDE_PROJECT_DIR が下のディレクトリでも最上位を見る
    call_hook "$MAIN/frontend/src" "$OUTSIDE_DIR"
    expect_block frontend
    # CLAUDE_PROJECT_DIR の作業フォルダの記録が新しければ通す
    stamp "$MAIN" frontend $((T0 + 30))
    call_hook "$MAIN" "$OUTSIDE_DIR"
    expect_pass
}

t_no_folder_passes() {
    change "$MAIN" frontend/src/a.txt $((T0 + 20))
    # cwd も CLAUDE_PROJECT_DIR も無い
    call_hook "" ""
    expect_pass
    # cwd がリポジトリの外で、CLAUDE_PROJECT_DIR が無い
    call_hook "" "$OUTSIDE_DIR"
    expect_pass
    # cwd が無いディレクトリで、CLAUDE_PROJECT_DIR もリポジトリの外
    call_hook "$OUTSIDE_DIR" "$WORK/no-such-dir"
    expect_pass
    # cwd が無く、CLAUDE_PROJECT_DIR がリポジトリの外または無いディレクトリ
    call_hook "$OUTSIDE_DIR" ""
    expect_pass
    call_hook "$WORK/no-such-dir" ""
    expect_pass
}

# ---------------------------------------------------------------------
# 今までの動きを変えていないこと

t_stop_hook_active_passes() {
    change "$WT" frontend/src/a.txt $((T0 + 20))
    call_hook "$MAIN" "$WT" stop_hook_active JSON_TRUE
    expect_pass
    call_hook "$MAIN" "$WT" stop_hook_active JSON_FALSE
    expect_block frontend
}

t_each_area_and_clean() {
    # 変更が無ければ通す
    call_hook "$MAIN" "$WT"
    expect_pass
    # 3つの領域の外の変更では止めない
    change "$WT" README.md $((T0 + 20))
    call_hook "$MAIN" "$WT"
    expect_pass
    # 記録の無い領域だけを挙げる
    change "$WT" backend/src/a.txt $((T0 + 20))
    change "$WT" terraform/src/new.txt $((T0 + 20))
    stamp "$WT" backend $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_block terraform
    expect_not_in_err backend frontend
}

t_bad_record_blocks() {
    change "$WT" backend/src/a.txt $((T0 + 20))
    stamp "$WT" backend "2026-10-05 12:00"
    call_hook "$MAIN" "$WT"
    expect_block backend
    stamp "$WT" backend ""
    call_hook "$MAIN" "$WT"
    expect_block backend
}

t_japanese_and_renamed_paths() {
    stamp "$WT" frontend $((T0 + 10))
    change "$WT" "frontend/src/日本語 ファイル.txt" $((T0 + 20))
    call_hook "$MAIN" "$WT"
    expect_block frontend
    reset_folders
    # リネームの新しいパスの時刻で判定し、旧パスは読み飛ばす
    stamp "$WT" backend $((T0 + 10))
    git -C "$WT" mv backend/src/a.txt backend/src/b.txt
    touch -d "@$((T0 + 20))" "$WT/backend/src/b.txt"
    call_hook "$MAIN" "$WT"
    expect_block backend
    stamp "$WT" backend $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_pass
}

# ---------------------------------------------------------------------
# backend の領域の記録(backend-go-replacement の要件6.3)

t_backend_files_use_backend_record() {
    # git が追っていない新しいフォルダの中の Go のファイルも、backend の領域のファイルとして見分ける
    change "$WT" backend/internal/foo/foo.go $((T0 + 20))
    stamp "$WT" backend $((T0 + 10))
    call_hook "$MAIN" "$WT"
    expect_areas backend
    # backend の記録が新しければ、backend/ と docker/backend/ の下のどのファイルが変わっても止めない
    change "$WT" docker/backend/Dockerfile $((T0 + 20))
    change "$WT" backend/db/migrations/V8__add.sql $((T0 + 20))
    change "$WT" backend/db/queries/users.sql $((T0 + 20))
    change "$WT" backend/assets/mail/user-deleted.txt $((T0 + 20))
    change "$WT" backend/testdata/fixtures/resume.json $((T0 + 20))
    stamp "$WT" backend $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_pass
    # backend の記録より新しい docker/backend/ の下のファイルがあれば止める
    change "$WT" docker/backend/Dockerfile.prod $((T0 + 40))
    call_hook "$MAIN" "$WT"
    expect_areas backend
}

t_old_go_record_not_used() {
    # 移行のあいだの Go 版の記録 gate-run-backend-go.txt が新しくても、backend の記録の代わりにしない
    change "$WT" backend/internal/foo/foo.go $((T0 + 20))
    stamp "$WT" backend-go $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_areas backend
}

# ---------------------------------------------------------------------
# 外の作業フォルダ(gate-config-change-without-hand-placing の要件1.2)

t_outside_change_blocks() {
    # 会話の作業フォルダには変更が無い
    open_outside
    call_hook "$MAIN" "$WT"
    expect_pass
    change "$OUT" frontend/src/a.txt $((T0 + 20))
    call_hook "$MAIN" "$WT"
    expect_outside_areas frontend
    expect_areas ""
    expect_err_has "gate-work.sh run"
}

t_outside_uses_outside_record() {
    open_outside
    change "$OUT" backend/src/a.txt $((T0 + 20))
    # 会話の作業フォルダの記録は、外の作業フォルダの変更の記録にならない
    stamp "$WT" backend $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_outside_areas backend
    stamp "$OUT" backend $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_pass
    stamp "$OUT" backend $((T0 + 10))
    call_hook "$MAIN" "$WT"
    expect_outside_areas backend
    stamp "$OUT" backend "2026-12-01 00:00:00"
    call_hook "$MAIN" "$WT"
    expect_outside_areas backend
}

t_both_folders_listed() {
    open_outside
    change "$WT" backend/src/a.txt $((T0 + 20))
    change "$WT" frontend/src/a.txt $((T0 + 20))
    stamp "$WT" frontend $((T0 + 30))
    change "$OUT" terraform/src/a.txt $((T0 + 20))
    call_hook "$MAIN" "$WT"
    expect_areas backend
    expect_outside_areas terraform
    # 会話の作業フォルダの変更だけが残るときは、外の作業フォルダの文を出さない
    stamp "$OUT" terraform $((T0 + 30))
    call_hook "$MAIN" "$WT"
    expect_areas backend
    expect_outside_areas ""
    expect_not_in_err "gate-work.sh"
}

# ---------------------------------------------------------------------

# 知らない名前を選んだら、何も流さずに失敗する
for want in ${KP_TEST_CASE:-}; do
    case "$want" in
        t_*) declare -F "$want" >/dev/null && continue ;;
    esac
    echo "どの場合にも合わない名前: $want" >&2
    exit 2
done

echo "--- 作業フォルダの決め方(要件2.5)"
run_test "cwd が worktree のとき worktree の変更と記録を見る" t_worktree_uses_worktree_changes_and_record
run_test "本体フォルダの記録が新しくても worktree の変更が新しければ止める" t_main_record_newer_but_worktree_change_newer_blocks
run_test "cwd が worktree のとき本体フォルダの変更を数えない" t_main_changes_not_counted_from_worktree
run_test "cwd が本体フォルダのとき本体フォルダの記録を見る" t_main_folder_cwd_uses_main_record
run_test "cwd があれば CLAUDE_PROJECT_DIR を使わない" t_ignores_claude_project_dir_when_cwd_given
run_test "cwd が下のディレクトリでも \\ 区切りでも最上位を見る" t_subdir_and_backslash_cwd
run_test "cwd が無いとき CLAUDE_PROJECT_DIR を使う" t_no_cwd_uses_claude_project_dir
run_test "cwd から作業フォルダが決まらなければ CLAUDE_PROJECT_DIR の作業フォルダで止める" t_cwd_unresolved_falls_back_to_project_dir
run_test "cwd からも CLAUDE_PROJECT_DIR からも決まらないときだけ通す" t_no_folder_passes

echo "--- 今までの動き"
run_test "stop_hook_active が真なら通す" t_stop_hook_active_passes
run_test "変更のある領域のうち記録の無い領域だけで止める" t_each_area_and_clean
run_test "記録が UNIX 秒で読めなければ止める" t_bad_record_blocks
run_test "日本語のファイル名とリネームの新しいパスで判定する" t_japanese_and_renamed_paths

echo "--- backend の領域の記録(backend-go-replacement の要件6.3)"
run_test "backend の変更に backend の記録を求める" t_backend_files_use_backend_record
run_test "移行のあいだの Go 版の記録を backend の記録の代わりにしない" t_old_go_record_not_used

echo "--- 外の作業フォルダ(gate-config-change-without-hand-placing の要件1.2)"
run_test "外の作業フォルダにコミットしていない変更があると止める" t_outside_change_blocks
run_test "外の作業フォルダの gate-run-<領域>.txt を同じ決まりで調べる" t_outside_uses_outside_record
run_test "会話の作業フォルダと外の作業フォルダの両方の領域を、分けて挙げる" t_both_folders_listed

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
