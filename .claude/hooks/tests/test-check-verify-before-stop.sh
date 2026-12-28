#!/bin/bash
# =====================================================================
# check-verify-before-stop.sh(作業の終わりに品質チェックを済ませたかを確かめるフック)のテスト
#
# 実行: bash .claude/hooks/tests/test-check-verify-before-stop.sh
# 場合を選んで流す: KP_TEST_CASE='t_bad_record_blocks t_backend_files_use_backend_record' bash .claude/hooks/tests/test-check-verify-before-stop.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
# 一時的な git のリポジトリ(本体)と worktree を作り、フックに Claude Code の Stop フックの入力(JSON)を渡して、
# 終了コード(0 は通す、2 は止める)と標準エラーを確かめる。
# 品質チェックが通った記録 .claude/.state/gate-run-<領域>-<コマンド>.txt は、run-check.sh と同じく作業フォルダの最上位に置く。
# 本物のリポジトリの記録(.claude/.state と .git/keirekipro-parallel)には触れない。
# 前提: bash・perl(JSON::PP)・git。ホストの Git Bash から流す。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

HOOK="$(cd "$(dirname "$0")/.." && pwd)/check-verify-before-stop.sh"
LIB="$(cd "$(dirname "$0")/../../scripts/parallel" && pwd)/lib.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git が返すパス(Windows では C:/...)と同じ形で比べられるようにする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

MAIN_DIR="$WORK/RepoMain"
WT_DIR="$WORK/RepoWT"
OUTSIDE_DIR="$WORK/outside"
GITC=(-c user.name=t -c user.email=t@example.com -c commit.gpgsign=false)
git init -q "$MAIN_DIR"
git -C "$MAIN_DIR" checkout -q -B main
for area in frontend backend terraform; do
    mkdir -p "$MAIN_DIR/$area/src"
    echo "seed $area" >"$MAIN_DIR/$area/src/a.txt"
    echo "keep $area" >"$MAIN_DIR/$area/src/keep.txt"
done
echo seed >"$MAIN_DIR/README.md"
printf '.claude/.state/\n.claude/worktrees/\nfrontend/coverage/\n' >"$MAIN_DIR/.gitignore"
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
            $d{$k} = $v eq "JSON_TRUE" ? JSON::PP::true : $v eq "JSON_FALSE" ? JSON::PP::false
                : $v =~ /\A\[/ ? decode_json($v) : $v;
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

# ファイルを書き換える。書き足すたびに中身が変わる
change() { # <作業フォルダ> <パス>
    mkdir -p "$(dirname "$1/$2")"
    echo changed >>"$1/$2"
}

# 領域のコマンドのすべてが、いまの中身で通った記録を書く(run-check.sh の手順6と同じ場所と形)
stamp() { # <作業フォルダ> <領域>
    mkdir -p "$1/.claude/.state"
    bash -c '
        . "$1"
        content=$(kp_area_fingerprint "$2" "$3") || exit 1
        commit=$(git -C "$2" rev-parse HEAD) || exit 1
        kp_area_checks "$3" | while IFS= read -r cmd; do
            printf "%s\n%s\n" "$content" "$commit" >"$2/$(kp_area_record "$3" "$cmd")"
        done
    ' _ "$LIB" "$1" "$2" || die "記録を書けない: $2"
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

t_worktree_uses_worktree_changes_and_record() {
    # worktree の変更は worktree の記録で検査済み。本体フォルダの変更には記録が無い
    change "$WT" frontend/src/a.txt
    stamp "$WT" frontend
    change "$MAIN" backend/src/a.txt
    call_hook "$MAIN" "$WT"
    expect_pass
    # worktree の記録が無ければ、本体フォルダに同じ中身の記録があっても止める
    rm -f "$WT"/.claude/.state/gate-run-frontend-*.txt
    change "$MAIN" frontend/src/a.txt
    stamp "$MAIN" frontend
    stamp "$MAIN" backend
    call_hook "$MAIN" "$WT"
    expect_block frontend
    expect_not_in_err backend
}

t_change_after_check_blocks() {
    stamp "$WT" frontend
    change "$WT" frontend/src/a.txt
    call_hook "$MAIN" "$WT"
    expect_block frontend
}

t_main_changes_not_counted_from_worktree() {
    # 本体フォルダにだけ記録の無い変更がある。worktree はきれい
    change "$MAIN" frontend/src/a.txt
    change "$MAIN" terraform/src/a.txt
    call_hook "$MAIN" "$WT"
    expect_pass
    # 同じ状態でも、cwd が本体フォルダなら本体フォルダの変更で止める
    call_hook "$MAIN" "$MAIN"
    expect_block frontend terraform
}

t_main_folder_cwd_uses_main_record() {
    # worktree の記録は変更の前の中身。本体フォルダのセッションは本体フォルダの記録を見る
    stamp "$WT" backend
    change "$MAIN" backend/src/a.txt
    stamp "$MAIN" backend
    call_hook "$MAIN" "$MAIN"
    expect_pass
}

t_ignores_claude_project_dir_when_cwd_given() {
    # CLAUDE_PROJECT_DIR は本体フォルダ(セッションを始めた場所)のまま、cwd が worktree に移った
    change "$MAIN" frontend/src/a.txt
    change "$WT" frontend/src/a.txt
    stamp "$WT" frontend
    call_hook "$MAIN" "$WT"
    expect_pass
    # 逆に、CLAUDE_PROJECT_DIR が worktree でも cwd が本体フォルダなら本体フォルダを見る
    call_hook "$WT" "$MAIN"
    expect_block frontend
}

t_subdir_and_backslash_cwd() {
    stamp "$WT" frontend
    change "$WT" frontend/src/a.txt
    call_hook "$MAIN" "$WT/frontend/src"
    expect_block frontend
    call_hook "$MAIN" "${WT//\//\\}\\backend"
    expect_block frontend
    stamp "$WT" frontend
    call_hook "$MAIN" "$WT/frontend/src"
    expect_pass
    call_hook "$MAIN" "${WT//\//\\}\\backend"
    expect_pass
}

t_no_cwd_uses_claude_project_dir() {
    stamp "$WT" frontend
    change "$WT" frontend/src/a.txt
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
    change "$MAIN" frontend/src/a.txt
    call_hook "$MAIN" "$OUTSIDE_DIR"
    expect_block frontend
    call_hook "$MAIN" "$WORK/no-such-dir"
    expect_block frontend
    # CLAUDE_PROJECT_DIR が下のディレクトリでも最上位を見る
    call_hook "$MAIN/frontend/src" "$OUTSIDE_DIR"
    expect_block frontend
    stamp "$MAIN" frontend
    call_hook "$MAIN" "$OUTSIDE_DIR"
    expect_pass
}

t_no_folder_passes() {
    change "$MAIN" frontend/src/a.txt
    call_hook "" ""
    expect_pass
    call_hook "" "$OUTSIDE_DIR"
    expect_pass
    call_hook "$OUTSIDE_DIR" "$WORK/no-such-dir"
    expect_pass
    call_hook "$OUTSIDE_DIR" ""
    expect_pass
    call_hook "$WORK/no-such-dir" ""
    expect_pass
}

t_stop_hook_active_passes() {
    change "$WT" frontend/src/a.txt
    call_hook "$MAIN" "$WT" stop_hook_active JSON_TRUE
    expect_pass
    call_hook "$MAIN" "$WT" stop_hook_active JSON_FALSE
    expect_block frontend
}

t_each_area_and_clean() {
    call_hook "$MAIN" "$WT"
    expect_pass
    # 3つの領域の外の変更では止めない
    change "$WT" README.md
    call_hook "$MAIN" "$WT"
    expect_pass
    change "$WT" backend/src/a.txt
    change "$WT" terraform/src/new.txt
    stamp "$WT" backend
    call_hook "$MAIN" "$WT"
    expect_block terraform
    expect_not_in_err backend frontend
}

t_bad_record_blocks() {
    local f="$WT/.claude/.state/gate-run-backend-make-check.txt" bad
    change "$WT" backend/src/a.txt
    stamp "$WT" backend
    [ -f "$f" ] || die "記録の場所が違う: $(ls "$WT/.claude/.state")"
    # UNIX 秒の記録と、空の記録では、検査済みとしない
    for bad in "$(($(date +%s) + 1000))" ""; do
        printf '%s\n' "$bad" >"$f"
        call_hook "$MAIN" "$WT"
        expect_block backend
    done
}

t_japanese_and_renamed_paths() {
    stamp "$WT" frontend
    change "$WT" "frontend/src/日本語 ファイル.txt"
    call_hook "$MAIN" "$WT"
    expect_block frontend
    stamp "$WT" frontend
    call_hook "$MAIN" "$WT"
    expect_pass
    reset_folders
    git -C "$WT" mv backend/src/a.txt backend/src/b.txt
    stamp "$WT" backend
    call_hook "$MAIN" "$WT"
    expect_pass
}

t_deleted_after_check_blocks() {
    change "$WT" frontend/src/a.txt
    change "$WT" backend/src/new.txt
    stamp "$WT" frontend
    stamp "$WT" backend
    call_hook "$MAIN" "$WT"
    expect_pass
    # git が追っているファイルを消す
    rm "$WT/frontend/src/keep.txt"
    call_hook "$MAIN" "$WT"
    expect_areas frontend
    # git が追っていないファイルを消す(ほかの変更が残っている)
    change "$WT" backend/src/a.txt
    stamp "$WT" backend
    rm "$WT/backend/src/new.txt"
    call_hook "$MAIN" "$WT"
    expect_areas "frontend, backend"
}

t_only_change_deleted_after_check_blocks() {
    # ただ1つの変更だった新しいファイルを消すと、コミットしていない変更が無くなる
    change "$WT" terraform/src/new.txt
    stamp "$WT" terraform
    call_hook "$MAIN" "$WT"
    expect_pass
    rm "$WT/terraform/src/new.txt"
    [ -z "$(git -C "$WT" status --porcelain)" ] || die "変更が残っている"
    call_hook "$MAIN" "$WT"
    expect_areas terraform
    stamp "$WT" terraform
    call_hook "$MAIN" "$WT"
    expect_pass
}

t_clean_after_commit_or_merge_passes() {
    change "$WT" frontend/src/a.txt
    stamp "$WT" frontend
    git -C "$WT" "${GITC[@]}" commit -q -am checked
    call_hook "$MAIN" "$WT"
    expect_pass
    # コミットが進んで領域の中身が変わったとき(main の取り込みなど)は、変更が無ければ止めない
    change "$WT" frontend/src/keep.txt
    git -C "$WT" "${GITC[@]}" commit -q -am merged
    call_hook "$MAIN" "$WT"
    expect_pass
}

t_renamed_after_check_blocks() {
    # 名前を変えても中身と更新時刻は変わらない。git に伝えたときと伝えないときの両方を確かめる
    stamp "$WT" frontend
    mv "$WT/frontend/src/keep.txt" "$WT/frontend/src/moved.txt"
    call_hook "$MAIN" "$WT"
    expect_areas frontend
    git -C "$WT" add -A
    call_hook "$MAIN" "$WT"
    expect_areas frontend
}

t_moved_out_of_area_blocks() {
    # 領域の外へ移したファイルは、移す前の領域で消えたファイルとして数える
    stamp "$WT" frontend
    git -C "$WT" mv frontend/src/keep.txt keep.txt
    call_hook "$MAIN" "$WT"
    expect_areas frontend
}

t_one_command_on_old_content_blocks() {
    # 途中でファイルを直し、あとのコマンドだけが新しい中身で通った
    local f="$WT/.claude/.state/gate-run-frontend-pnpm-run-lint.txt"
    change "$WT" frontend/src/a.txt
    stamp "$WT" frontend
    cp "$f" "$WORK/lint-old.txt" || die "記録の場所が違う: $(ls "$WT/.claude/.state")"
    change "$WT" frontend/src/a.txt
    stamp "$WT" frontend
    call_hook "$MAIN" "$WT"
    expect_pass
    cp "$WORK/lint-old.txt" "$f"
    call_hook "$MAIN" "$WT"
    expect_areas frontend
    rm "$f"
    call_hook "$MAIN" "$WT"
    expect_areas frontend
}

t_ignored_files_not_counted() {
    # 検査が作る、git が除外するファイルでは、未検査に戻さない
    change "$WT" frontend/src/a.txt
    stamp "$WT" frontend
    change "$WT" frontend/coverage/index.html
    call_hook "$MAIN" "$WT"
    expect_pass
}

t_backend_files_use_backend_record() {
    # git が追っていない新しいフォルダの中の Go のファイルも、backend の領域のファイルとして見分ける
    stamp "$WT" backend
    change "$WT" backend/internal/foo/foo.go
    call_hook "$MAIN" "$WT"
    expect_areas backend
    # いまの中身の backend の記録があれば、backend/ と docker/backend/ の下のどのファイルが変わっていても止めない
    change "$WT" docker/backend/Dockerfile
    change "$WT" backend/db/migrations/V8__add.sql
    change "$WT" backend/db/queries/users.sql
    change "$WT" backend/assets/mail/user-deleted.txt
    change "$WT" backend/testdata/fixtures/resume.json
    stamp "$WT" backend
    call_hook "$MAIN" "$WT"
    expect_pass
    change "$WT" docker/backend/Dockerfile.prod
    call_hook "$MAIN" "$WT"
    expect_areas backend
}

t_old_go_record_not_used() {
    # 別の名前の記録 gate-run-backend-go.txt がいまの中身と同じでも、backend の記録の代わりにしない
    change "$WT" backend/internal/foo/foo.go
    stamp "$WT" backend
    mv "$WT/.claude/.state/gate-run-backend-make-check.txt" "$WT/.claude/.state/gate-run-backend-go.txt" || die "記録の名前を変えられない"
    call_hook "$MAIN" "$WT"
    expect_areas backend
}

t_outside_change_blocks() {
    # 会話の作業フォルダには変更が無い
    open_outside
    call_hook "$MAIN" "$WT"
    expect_pass
    change "$OUT" frontend/src/a.txt
    call_hook "$MAIN" "$WT"
    expect_outside_areas frontend
    expect_areas ""
    expect_err_has "gate-work.sh run"
}

t_outside_uses_outside_record() {
    open_outside
    # 会話の作業フォルダの記録は、同じ中身でも、外の作業フォルダの変更の記録にならない
    change "$OUT" backend/src/a.txt
    change "$WT" backend/src/a.txt
    stamp "$WT" backend
    call_hook "$MAIN" "$WT"
    expect_outside_areas backend
    expect_areas ""
    stamp "$OUT" backend
    call_hook "$MAIN" "$WT"
    expect_pass
    change "$OUT" backend/src/a.txt
    call_hook "$MAIN" "$WT"
    expect_outside_areas backend
}

t_both_folders_listed() {
    open_outside
    change "$WT" backend/src/a.txt
    change "$WT" frontend/src/a.txt
    stamp "$WT" frontend
    change "$OUT" terraform/src/a.txt
    call_hook "$MAIN" "$WT"
    expect_areas backend
    expect_outside_areas terraform
    # 会話の作業フォルダの変更だけが残るときは、外の作業フォルダの文を出さない
    stamp "$OUT" terraform
    call_hook "$MAIN" "$WT"
    expect_areas backend
    expect_outside_areas ""
    expect_not_in_err "gate-work.sh"
}

# background_tasks の値(JSON の配列)を作る。形は Claude Code 2.1.356 が Stop フックに渡したものと同じにする
running() { # <実行中のコマンド>...
    perl -MJSON::PP -e '
        print JSON::PP->new->canonical->encode(
            [map { { id => "b1", type => "shell", status => "running", description => "d", command => $_ } } @ARGV]);
    ' -- "$@"
}

t_running_check_passes() {
    local cmd
    change "$WT" frontend/src/a.txt
    change "$WT" backend/src/a.txt
    for cmd in \
        'bash .claude/scripts/parallel/run-check.sh frontend pnpm run coverage' \
        'bash .claude/scripts/parallel/run-check.sh --wait backend make check > be.log 2>&1; echo done' \
        "R=\"bash .claude/scripts/parallel/run-check.sh --wait frontend pnpm run\"; \$R format && \$R lint" \
        "C=.claude/scripts/parallel/run-check.sh; bash \"\$C\" --wait backend make check" \
        "bash -c 'bash .claude/scripts/parallel/run-check.sh backend make check'" \
        'cd "C:/my repo" && bash "C:/my repo/.claude/scripts/parallel/run-check.sh" backend make check'; do
        call_hook "$MAIN" "$WT" background_tasks "$(running 'sleep 60' "$cmd")"
        [ "$RC" = 0 ] || die "実行中の品質チェックを見つけられない: $cmd($ERR)"
    done
}

t_running_outside_check_passes() {
    local cmd
    open_outside
    change "$OUT" backend/src/a.txt
    for cmd in \
        'bash .claude/scripts/gate-work/gate-work.sh run .claude/scripts/parallel/run-check.sh backend make check' \
        'bash "C:/repo/.claude/scripts/gate-work/gate-work.sh" run .claude/scripts/parallel/run-check.sh backend make check' \
        "G=\"bash .claude/scripts/gate-work/gate-work.sh\"; \$G run .claude/scripts/parallel/run-check.sh backend make check"; do
        call_hook "$MAIN" "$WT" background_tasks "$(running "$cmd")"
        [ "$RC" = 0 ] || die "実行中の品質チェックを見つけられない: $cmd($ERR)"
    done
}

t_finished_check_blocks() {
    local tasks
    change "$WT" backend/src/a.txt
    call_hook "$MAIN" "$WT" background_tasks '[]'
    expect_areas backend
    tasks=$(running 'bash .claude/scripts/parallel/run-check.sh backend make check')
    call_hook "$MAIN" "$WT" background_tasks "${tasks/running/completed}"
    expect_areas backend
}

t_other_background_task_blocks() {
    local cmd
    change "$WT" backend/src/a.txt
    for cmd in \
        'bash .claude/scripts/ship/wait-checks.sh 42' \
        'cat .claude/scripts/parallel/run-check.sh' \
        "C=.claude/scripts/parallel/run-check.sh; cat \"\$C\"" \
        'grep -rn "bash .claude/scripts/parallel/run-check.sh" .claude backend' \
        'bash .claude/scripts/parallel/tests/test-run-check.sh' \
        'bash .claude/scripts/parallel/run-check.sh.bak backend make check'; do
        call_hook "$MAIN" "$WT" background_tasks "$(running "$cmd")"
        [ "$RC" = 2 ] || die "品質チェックでないコマンドで通した: $cmd"
    done
    call_hook "$MAIN" "$WT" background_tasks \
        '[{"type":"subagent","status":"running","description":"bash .claude/scripts/parallel/run-check.sh backend make check"}]'
    expect_areas backend
}

for want in ${KP_TEST_CASE:-}; do
    case "$want" in
        t_*) declare -F "$want" >/dev/null && continue ;;
    esac
    echo "どの場合にも合わない名前: $want" >&2
    exit 2
done

echo "--- 作業フォルダの決め方(要件2.5)"
run_test "cwd が worktree のとき worktree の変更と記録を見る" t_worktree_uses_worktree_changes_and_record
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
run_test "検査のあとに書き換えたファイルがあれば止める" t_change_after_check_blocks
run_test "記録が中身の値でなければ止める" t_bad_record_blocks
run_test "日本語の名前のファイルと名前を変えたファイルも、検査が通れば通す" t_japanese_and_renamed_paths

echo "--- 検査していない中身を検査済みと扱わない(#1315)"
run_test "検査のあとにファイルを消すと止める" t_deleted_after_check_blocks
run_test "検査のあとに、ただ1つの変更だった新しいファイルを消すと止める" t_only_change_deleted_after_check_blocks
run_test "検査のあとにコミットか取り込みをして変更が無ければ通す" t_clean_after_commit_or_merge_passes
run_test "検査のあとにファイルの名前を変えると止める" t_renamed_after_check_blocks
run_test "検査のあとにファイルを領域の外へ移すと止める" t_moved_out_of_area_blocks
run_test "コマンドの1つでも、いまの中身で通っていなければ止める" t_one_command_on_old_content_blocks
run_test "git が除外するファイルが増えても、検査済みのままにする" t_ignored_files_not_counted

echo "--- backend の領域の記録"
run_test "backend の変更に backend の記録を求める" t_backend_files_use_backend_record
run_test "移行のあいだの Go 版の記録を backend の記録の代わりにしない" t_old_go_record_not_used

echo "--- 外の作業フォルダ"
run_test "外の作業フォルダにコミットしていない変更があると止める" t_outside_change_blocks
run_test "外の作業フォルダの記録を同じ決まりで調べる" t_outside_uses_outside_record
run_test "会話の作業フォルダと外の作業フォルダの両方の領域を、分けて挙げる" t_both_folders_listed

echo "--- バックグラウンドで実行中の品質チェック"
run_test "品質チェックの実行中は、記録が無くても通す" t_running_check_passes
run_test "外の作業フォルダの品質チェックの実行中は、記録が無くても通す" t_running_outside_check_passes
run_test "品質チェックが終わったあとは、記録が無ければ止める" t_finished_check_blocks
run_test "品質チェックでないコマンドだけを実行しているときは止める" t_other_background_task_blocks

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
