#!/bin/bash
# =====================================================================
# 外の作業フォルダのスクリプト(.claude/scripts/gate-work/gate-work.sh)のテスト
#
# 実行: bash .claude/scripts/gate-work/tests/test-gate-work.sh
# 場合を選んで流す: KP_TEST_CASE='t_open_detaches_and_creates' bash .claude/scripts/gate-work/tests/test-gate-work.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
#
# 場合ごとに、一時的なフォルダに bare の origin と clone を作り、clone でブランチ feat/x を取り出す。
# このリポジトリの git の設定と作業ツリーには触れない。
#
# 前提: bash 3.2 以上と perl(JSON::PP)と git 2.38 以上
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
GW="$ROOT/.claude/scripts/gate-work/gate-work.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git(Windows では Git for Windows)に渡すので、Windows ではドライブ文字の形にする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# 開発者の PC の git の設定を、テストに持ち込まない
: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
unset GIT_DIR GIT_WORK_TREE

KNOWN_CASES="t_open_detaches_and_creates t_open_twice_same t_open_rejects_uncommitted t_open_failure_restores t_open_other_branch t_status_shows_record_and_changes t_status_shows_mismatch t_close_removes t_close_rejects_uncommitted t_close_cleans_mismatch t_open_rejects_missing_folder t_status_shows_missing_folder t_close_cleans_missing_folder t_open_rejects_broken_folder t_status_shows_broken_folder t_close_cleans_broken_empty_folder t_close_rejects_broken_folder_with_files t_close_from_other_after_origin_gone t_close_from_other_after_origin_pruned t_other_rejects_live_origin t_close_from_other_cleans_missing t_close_from_other_origin_broken t_close_from_other_rejects_broken_with_files t_status_lists_origin_gone t_takeover_moves_from_other t_takeover_own_folder t_takeover_rewrites_missing_record t_takeover_rejects_unusable t_takeover_rejects_existing_destination t_takeover_record_write_failure_restores t_takeover_detaches_branch t_takeover_rejects_uncommitted t_takeover_rejects_second_outside t_history_kept t_unreadable_record_present t_missing_record_open t_missing_record_close t_unreadable_record_without_worktree t_partial_record t_key_collision_keeps_other_record t_open_record_write_failure_restores t_close_message_on_branch t_git_runs_in_outside t_git_rejects_other_subcommands t_git_rejects_output_file t_git_fetch_only_origin t_git_merge_only_origin t_git_merge_conflict_then_commit t_commit_and_push t_push_stops_without_record t_push_with_record t_push_never_forces t_commit_push_reject_main t_commit_rejects_other_forms t_run_uses_outside_folder t_run_rejects_outside t_run_rejects_symlink_outside t_shellcheck_runs_in_outside t_container_args t_container_rejects_other_options t_subcommands_need_usable_outside t_subcommands_reject_two_outsides t_open_rejects_non_branch"
if [ -n "${KP_TEST_CASE:-}" ]; then
    for c in $KP_TEST_CASE; do
        case " $KNOWN_CASES " in
            *" $c "*) ;;
            *)
                echo "知らない場合の名前: $c" >&2
                exit 2
                ;;
        esac
    done
fi

pass=0
fail=0

run_test() { # <テスト名> <関数>
    local name="$1" fn="$2" out
    if [ -n "${KP_TEST_CASE:-}" ]; then
        case " $KP_TEST_CASE " in *" $fn "*) ;; *) return 0 ;; esac
    fi
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# ---------------------------------------------------------------------
# テストの共通の準備の処理

# 記録の欄を読む perl のコード。引数: <記録のファイル> <欄の名前>
IFS= read -r -d '' READ_FIELD <<'PERL' || true
use strict;
use warnings;
use JSON::PP;
my ($file, $key) = @ARGV;
open my $fh, '<:raw', $file or die "$file: $!\n";
my $r = JSON::PP->new->decode(do { local $/; <$fh> });
print defined $r->{$key} ? $r->{$key} : '';
PERL

# 場合ごとのフォルダに、bare の origin と、そこから作った clone を作り、clone でブランチ feat/x を取り出す。
# feat/x は main より1つ先のコミットを持ち、origin にも push してある。
# 決める変数: CASE_DIR ORIGIN CLONE CLONE_GIT TOP OUT_DIR REC FEAT_COMMIT
setup_case() { # <場合の名前>
    CASE_DIR="$WORK/$1"
    ORIGIN="$CASE_DIR/origin.git"
    CLONE="$CASE_DIR/clone"
    local seed="$CASE_DIR/seed"
    mkdir -p "$CASE_DIR" || return 1
    git init -q --bare -b main "$ORIGIN" || return 1
    git init -q -b main "$seed" || return 1
    printf 'readme\n' >"$seed/README.md"
    printf '.claude/worktrees/\n' >"$seed/.gitignore"
    git -C "$seed" add -A || return 1
    git -C "$seed" commit -q -m seed || return 1
    git -C "$seed" push -q "$ORIGIN" main || return 1
    git clone -q "$ORIGIN" "$CLONE" || return 1
    git -C "$CLONE" switch -q -c feat/x || return 1
    printf 'feat\n' >"$CLONE/feat.txt"
    git -C "$CLONE" add feat.txt || return 1
    git -C "$CLONE" commit -q -m feat || return 1
    git -C "$CLONE" push -q -u origin feat/x || return 1
    CLONE_GIT=$(git -C "$CLONE" rev-parse --path-format=absolute --git-common-dir) || return 1
    TOP=$(git -C "$CLONE" rev-parse --show-toplevel) || return 1
    OUT_DIR="$TOP/.claude/worktrees/gate-work-feat-x"
    REC="$CLONE_GIT/keirekipro-gate-work/feat-x.json"
    FEAT_COMMIT=$(git -C "$CLONE" rev-parse HEAD) || return 1
}

# スクリプトを、<フォルダ> を今の場所にして動かす。終了コードを G_RC に、標準出力と標準エラーを G_OUT と G_ERR のファイルに置く
run_gw() { # <フォルダ> <サブコマンド> [<引数>]...
    local dir="$1"
    shift
    G_OUT="$CASE_DIR/out.txt"
    G_ERR="$CASE_DIR/err.txt"
    (cd "$dir" && bash "$GW" "$@") >"$G_OUT" 2>"$G_ERR"
    G_RC=$?
}

expect_rc() { # <終了コード> <説明>
    [ "$G_RC" = "$1" ] && return 0
    echo "$2: 終了コードが $G_RC で、$1 ではない"
    echo "標準出力:"
    cat "$G_OUT"
    echo "標準エラー:"
    cat "$G_ERR"
    return 1
}

expect_out_is() { # <期待する標準出力> <説明>
    local got
    got=$(cat "$G_OUT")
    [ "$got" = "$1" ] && return 0
    echo "$2: 標準出力が [$got] で、[$1] ではない"
    return 1
}

expect_out_has() { # <含むはずの文字> <説明>
    grep -qF -- "$1" "$G_OUT" && return 0
    echo "$2: 標準出力に [$1] が無い"
    echo "標準出力:"
    cat "$G_OUT"
    return 1
}

# 標準エラーが [gate-work] で始まる理由を書いていること
expect_reason() { # <説明>
    grep -q '^\[gate-work\] ' "$G_ERR" && return 0
    echo "$1: 標準エラーに [gate-work] で始まる理由が無い"
    echo "標準エラー:"
    cat "$G_ERR"
    return 1
}

# <フォルダ> が <ブランチ> を取り出していること
expect_on_branch() { # <フォルダ> <ブランチ> <説明>
    local b
    b=$(git -C "$1" symbolic-ref -q --short HEAD)
    [ "$b" = "$2" ] && return 0
    echo "$3: $1 の取り出しているブランチが [$b] で、[$2] ではない"
    return 1
}

# <フォルダ> が <コミット> の detached HEAD であること
expect_detached_at() { # <フォルダ> <コミット> <説明>
    if git -C "$1" symbolic-ref -q HEAD >/dev/null; then
        echo "$3: $1 が detached HEAD でない"
        return 1
    fi
    [ "$(git -C "$1" rev-parse HEAD)" = "$2" ] && return 0
    echo "$3: $1 の HEAD が $2 でない"
    return 1
}

# git に登録された worktree の中に <フォルダ> があるかを、ある 1 か無い 0 で出す
registered() { # <フォルダ>
    if git -C "$CLONE" worktree list --porcelain | grep -qxF "worktree $1"; then echo 1; else echo 0; fi
}

field() { # <欄の名前>
    perl -e "$READ_FIELD" "$REC" "$1"
}

# ---------------------------------------------------------------------
# 場合

t_open_detaches_and_creates() {
    setup_case open_detaches || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    expect_out_is "$OUT_DIR" "open が出す外の作業フォルダの絶対のパス" || return 1
    expect_detached_at "$CLONE" "$FEAT_COMMIT" "open のあとの会話の作業フォルダ" || return 1
    expect_on_branch "$OUT_DIR" feat/x "外の作業フォルダ" || return 1
    [ "$(registered "$OUT_DIR")" = 1 ] || { echo "外の作業フォルダが git の worktree に登録されていない"; return 1; }
    [ -f "$REC" ] || { echo "記録 $REC が無い"; return 1; }
    [ "$(field branch)" = feat/x ] || { echo "記録の branch が [$(field branch)]"; return 1; }
    [ "$(field folder)" = "$OUT_DIR" ] || { echo "記録の folder が [$(field folder)]"; return 1; }
    [ "$(field origin_folder)" = "$TOP" ] || { echo "記録の origin_folder が [$(field origin_folder)]"; return 1; }
    field created_at | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' ||
        { echo "記録の created_at が ISO 8601 でない: [$(field created_at)]"; return 1; }
}

t_open_twice_same() {
    setup_case open_twice || return 1
    run_gw "$CLONE" open
    expect_rc 0 "1回目の open" || return 1
    local rec_before wt_before
    rec_before=$(cat "$REC")
    wt_before=$(git -C "$CLONE" worktree list --porcelain)
    run_gw "$CLONE" open
    expect_rc 0 "2回目の open" || return 1
    expect_out_is "$OUT_DIR" "2回目の open が出す場所" || return 1
    [ "$(cat "$REC")" = "$rec_before" ] || { echo "2回目の open が記録を書き直した"; return 1; }
    [ "$(git -C "$CLONE" worktree list --porcelain)" = "$wt_before" ] || { echo "2回目の open が worktree を変えた"; return 1; }
    expect_detached_at "$CLONE" "$FEAT_COMMIT" "2回目の open のあとの会話の作業フォルダ" || return 1
}

t_open_rejects_uncommitted() {
    setup_case open_uncommitted || return 1
    # 変更したファイル
    printf 'changed\n' >>"$CLONE/README.md"
    run_gw "$CLONE" open
    expect_rc 1 "変更したファイルがあるときの open" || return 1
    expect_reason "変更したファイルがあるときの open" || return 1
    expect_on_branch "$CLONE" feat/x "拒んだあとの会話の作業フォルダ" || return 1
    [ ! -e "$OUT_DIR" ] || { echo "拒んだのに外の作業フォルダができた"; return 1; }
    [ ! -e "$REC" ] || { echo "拒んだのに記録ができた"; return 1; }
    git -C "$CLONE" checkout -q -- README.md || return 1
    # まだ git に入れていない新しいファイル
    printf 'new\n' >"$CLONE/new.txt"
    run_gw "$CLONE" open
    expect_rc 1 "新しいファイルがあるときの open" || return 1
    expect_reason "新しいファイルがあるときの open" || return 1
    expect_on_branch "$CLONE" feat/x "拒んだあとの会話の作業フォルダ" || return 1
    [ ! -e "$OUT_DIR" ] && [ ! -e "$REC" ] && return 0
    echo "拒んだのに外の作業フォルダか記録ができた"
    return 1
}

t_open_failure_restores() {
    setup_case open_failure || return 1
    # 外の作業フォルダの場所に、git worktree add が使えないファイルを先に置く
    mkdir -p "$OUT_DIR" || return 1
    printf 'junk\n' >"$OUT_DIR/junk.txt"
    run_gw "$CLONE" open
    [ "$G_RC" != 0 ] || { echo "git worktree add が失敗するのに open が終了コード0で終わった"; return 1; }
    expect_reason "途中で失敗した open" || return 1
    expect_on_branch "$CLONE" feat/x "途中で失敗した open のあとの会話の作業フォルダ" || return 1
    [ ! -e "$REC" ] || { echo "途中で失敗したのに記録が残った"; return 1; }
    [ "$(registered "$OUT_DIR")" = 0 ] || { echo "途中で失敗したのに worktree が登録された"; return 1; }
}

t_open_other_branch() {
    setup_case open_other || return 1
    git -C "$CLONE" branch feat/y || return 1
    run_gw "$CLONE" open feat/y
    expect_rc 0 "取り出していないブランチの open" || return 1
    expect_out_is "$TOP/.claude/worktrees/gate-work-feat-y" "open が出す場所" || return 1
    expect_on_branch "$CLONE" feat/x "取り出していないブランチの open のあとの会話の作業フォルダ" || return 1
    expect_on_branch "$TOP/.claude/worktrees/gate-work-feat-y" feat/y "外の作業フォルダ" || return 1
    [ -f "$CLONE_GIT/keirekipro-gate-work/feat-y.json" ] || { echo "feat/y の記録が無い"; return 1; }
}

t_status_shows_record_and_changes() {
    setup_case status_changes || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    printf 'changed\n' >>"$OUT_DIR/README.md"
    run_gw "$CLONE" status
    expect_rc 0 "status" || return 1
    expect_out_has "feat/x" "status のブランチ" || return 1
    expect_out_has "$OUT_DIR" "status の外の作業フォルダ" || return 1
    expect_out_has " M README.md" "status の外の作業フォルダの変更" || return 1
}

t_status_shows_mismatch() {
    setup_case status_mismatch || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    # 記録を残したまま、外の作業フォルダを外す
    git -C "$CLONE" worktree remove --force "$OUT_DIR" || return 1
    run_gw "$CLONE" status
    expect_rc 0 "食い違いのある status" || return 1
    expect_out_has "食い違い" "記録と worktree の食い違い" || return 1
    expect_out_has "close" "片付け方の案内" || return 1
}

t_close_removes() {
    setup_case close_removes || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    run_gw "$CLONE" close
    expect_rc 0 "close" || return 1
    [ ! -e "$OUT_DIR" ] || { echo "close のあとに外の作業フォルダが残った"; return 1; }
    [ "$(registered "$OUT_DIR")" = 0 ] || { echo "close のあとに worktree の登録が残った"; return 1; }
    [ ! -e "$REC" ] || { echo "close のあとに記録が残った"; return 1; }
    expect_detached_at "$CLONE" "$FEAT_COMMIT" "close のあとの会話の作業フォルダ" || return 1
}

t_close_rejects_uncommitted() {
    setup_case close_uncommitted || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    printf 'changed\n' >>"$OUT_DIR/README.md"
    run_gw "$CLONE" close
    expect_rc 1 "コミットしていない変更があるときの close" || return 1
    expect_reason "コミットしていない変更があるときの close" || return 1
    [ "$(registered "$OUT_DIR")" = 1 ] || { echo "拒んだのに外の作業フォルダが外れた"; return 1; }
    [ -f "$REC" ] || { echo "拒んだのに記録が消えた"; return 1; }
}

t_close_cleans_mismatch() {
    setup_case close_mismatch || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    git -C "$CLONE" worktree remove --force "$OUT_DIR" || return 1
    run_gw "$CLONE" close
    expect_rc 0 "食い違いのある close" || return 1
    [ ! -e "$REC" ] || { echo "食い違いのある close のあとに記録が残った"; return 1; }
    expect_out_has "記録だけを消しました" "git に登録されていない外の作業フォルダの close" || return 1
}

# open のあとに、外の作業フォルダのフォルダを git を通さずに消し、git の登録だけを残す
remove_folder_only() {
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    rm -rf "$OUT_DIR" || return 1
    [ "$(registered "$OUT_DIR")" = 1 ] || { echo "フォルダを消したあとに git の登録が残っていない"; return 1; }
}

t_open_rejects_missing_folder() {
    setup_case open_missing || return 1
    remove_folder_only || return 1
    run_gw "$CLONE" open feat/x
    expect_rc 1 "フォルダの消えた外の作業フォルダの open" || return 1
    expect_reason "フォルダの消えた外の作業フォルダの open" || return 1
    grep -qF "close" "$G_ERR" || { echo "open の理由に close の案内が無い"; cat "$G_ERR"; return 1; }
    [ ! -s "$G_OUT" ] || { echo "open が消えたフォルダのパスを出した: $(cat "$G_OUT")"; return 1; }
}

t_status_shows_missing_folder() {
    setup_case status_missing || return 1
    remove_folder_only || return 1
    run_gw "$CLONE" status
    expect_rc 0 "フォルダの消えた外の作業フォルダの status" || return 1
    expect_out_has "食い違い" "フォルダが消えて登録が残る食い違い" || return 1
    expect_out_has "close" "片付け方の案内" || return 1
}

t_close_cleans_missing_folder() {
    setup_case close_missing || return 1
    remove_folder_only || return 1
    run_gw "$CLONE" close
    expect_rc 0 "フォルダの消えた外の作業フォルダの close" || return 1
    [ "$(registered "$OUT_DIR")" = 0 ] || { echo "close のあとに git の登録が残った"; return 1; }
    [ ! -e "$REC" ] || { echo "close のあとに記録が残った"; return 1; }
    expect_detached_at "$CLONE" "$FEAT_COMMIT" "close のあとの会話の作業フォルダ" || return 1
}

# open のあとに、外の作業フォルダの中身を .git も含めて消し、空のフォルダと git の登録だけを残す
empty_folder_only() {
    remove_folder_only || return 1
    mkdir "$OUT_DIR" || return 1
    [ "$(git -C "$OUT_DIR" rev-parse --show-toplevel)" = "$TOP" ] ||
        { echo "準備: .git の無いフォルダの git の最上位が会話の作業フォルダでない"; return 1; }
}

t_open_rejects_broken_folder() {
    setup_case open_broken || return 1
    empty_folder_only || return 1
    run_gw "$CLONE" open feat/x
    expect_rc 1 ".git の消えた外の作業フォルダの open" || return 1
    expect_reason ".git の消えた外の作業フォルダの open" || return 1
    grep -qF "close" "$G_ERR" || { echo "open の理由に close の案内が無い"; cat "$G_ERR"; return 1; }
    [ ! -s "$G_OUT" ] || { echo "open が使えないフォルダのパスを出した: $(cat "$G_OUT")"; return 1; }
}

t_status_shows_broken_folder() {
    setup_case status_broken || return 1
    empty_folder_only || return 1
    printf 'changed\n' >>"$CLONE/README.md"
    run_gw "$CLONE" status
    expect_rc 0 ".git の消えた外の作業フォルダの status" || return 1
    expect_out_has "食い違い" ".git が消えて登録が残る食い違い" || return 1
    expect_out_has "close" "片付け方の案内" || return 1
    if grep -qF "README.md" "$G_OUT"; then
        echo "status が会話の作業フォルダの変更を、外の作業フォルダの変更として出した"
        return 1
    fi
}

t_close_cleans_broken_empty_folder() {
    setup_case close_broken_empty || return 1
    empty_folder_only || return 1
    # 会話の作業フォルダの変更は、外の作業フォルダの片付けを止めない
    printf 'changed\n' >>"$CLONE/README.md"
    run_gw "$CLONE" close
    expect_rc 0 "空のフォルダだけが残るときの close" || return 1
    [ ! -e "$OUT_DIR" ] || { echo "close のあとに空のフォルダが残った"; return 1; }
    [ "$(registered "$OUT_DIR")" = 0 ] || { echo "close のあとに git の登録が残った"; return 1; }
    [ ! -e "$REC" ] || { echo "close のあとに記録が残った"; return 1; }
    expect_detached_at "$CLONE" "$FEAT_COMMIT" "close のあとの会話の作業フォルダ" || return 1
}

t_close_rejects_broken_folder_with_files() {
    setup_case close_broken_files || return 1
    empty_folder_only || return 1
    printf 'left\n' >"$OUT_DIR/left.txt"
    run_gw "$CLONE" close
    expect_rc 1 ".git が消えてファイルが残るときの close" || return 1
    expect_reason ".git が消えてファイルが残るときの close" || return 1
    grep -qF "$OUT_DIR を消してから" "$G_ERR" || { echo "close の理由に、確かめて消すフォルダの案内が無い"; cat "$G_ERR"; return 1; }
    [ -f "$OUT_DIR/left.txt" ] || { echo "close が残っていたファイルを消した"; return 1; }
    [ "$(registered "$OUT_DIR")" = 1 ] || { echo "拒んだのに git の登録が外れた"; return 1; }
    [ -f "$REC" ] || { echo "拒んだのに記録が消えた"; return 1; }
}

# ---------------------------------------------------------------------
# 会話の作業フォルダが2つある場合
#
# clone の .claude/worktrees/ の下に、会話の作業フォルダ A(feat/x を取り出す)と B(main の detached HEAD)を作る。
# 決める変数: A B A_OUT B_OUT(A と B から開いた feat/x の外の作業フォルダ)
setup_two() { # <場合の名前>
    setup_case "$1" || return 1
    A="$TOP/.claude/worktrees/a"
    B="$TOP/.claude/worktrees/b"
    A_OUT="$A/.claude/worktrees/gate-work-feat-x"
    B_OUT="$B/.claude/worktrees/gate-work-feat-x"
    git -C "$CLONE" switch -q main || return 1
    git -C "$CLONE" worktree add -q "$A" feat/x || return 1
    git -C "$CLONE" worktree add -q --detach "$B" main || return 1
    run_gw "$A" open
    expect_rc 0 "準備: A からの open" || return 1
    expect_out_is "$A_OUT" "準備: A からの open が出す場所" || return 1
}

# 外の作業フォルダの登録と記録が、どちらも消えていること
expect_cleaned() { # <外の作業フォルダ> <説明>
    [ "$(registered "$1")" = 0 ] || { echo "$2: git の登録が残った"; return 1; }
    [ ! -e "$REC" ] || { echo "$2: 記録が残った"; return 1; }
}

# 外の作業フォルダの登録と記録が、どちらも残っていること
expect_kept() { # <外の作業フォルダ> <説明>
    [ "$(registered "$1")" = 1 ] || { echo "$2: git の登録が消えた"; return 1; }
    [ -f "$REC" ] || { echo "$2: 記録が消えた"; return 1; }
}

expect_reason_has() { # <含むはずの文字> <説明>
    expect_reason "$2" || return 1
    grep -qF -- "$1" "$G_ERR" && return 0
    echo "$2: 理由に [$1] が無い"
    cat "$G_ERR"
    return 1
}

t_close_from_other_after_origin_gone() {
    setup_two other_gone || return 1
    rm -rf "$A" || return 1
    [ "$(registered "$A_OUT")" = 1 ] || { echo "準備: git の登録が残っていない"; return 1; }
    run_gw "$B" open feat/x
    expect_rc 1 "A の消えたあとの B からの open" || return 1
    expect_reason_has "close feat/x" "A の消えたあとの B からの open" || return 1
    run_gw "$B" close feat/x
    expect_rc 0 "A の消えたあとの B からの close" || return 1
    expect_cleaned "$A_OUT" "A の消えたあとの B からの close" || return 1
    run_gw "$B" open feat/x
    expect_rc 0 "片付けたあとの B からの open" || return 1
    expect_out_is "$B_OUT" "片付けたあとの B からの open が出す場所" || return 1
}

t_close_from_other_after_origin_pruned() {
    setup_two other_pruned || return 1
    rm -rf "$A" || return 1
    git -C "$CLONE" worktree prune || return 1
    run_gw "$B" close feat/x
    expect_rc 0 "登録も消えたあとの B からの close" || return 1
    expect_cleaned "$A_OUT" "登録も消えたあとの B からの close" || return 1
}

t_other_rejects_live_origin() {
    setup_two other_live || return 1
    run_gw "$B" close feat/x
    expect_rc 1 "A が使えるときの B からの close" || return 1
    expect_reason_has "$A" "A が使えるときの B からの close" || return 1
    expect_kept "$A_OUT" "A が使えるときの B からの close" || return 1
    [ -f "$A_OUT/feat.txt" ] || { echo "B からの close が A の外の作業フォルダを消した"; return 1; }
    run_gw "$B" open feat/x
    expect_rc 1 "A が使えるときの B からの open" || return 1
    expect_reason_has "$A" "A が使えるときの B からの open" || return 1
    [ ! -s "$G_OUT" ] || { echo "B からの open が場所を出した"; return 1; }
}

t_close_from_other_cleans_missing() {
    setup_two other_missing || return 1
    rm -rf "$A_OUT" || return 1
    run_gw "$B" close feat/x
    expect_rc 0 "外の作業フォルダだけが消えたときの B からの close" || return 1
    expect_cleaned "$A_OUT" "外の作業フォルダだけが消えたときの B からの close" || return 1
}

t_close_from_other_origin_broken() {
    setup_two other_origin_broken || return 1
    rm -f "$A/.git" || return 1
    printf 'changed\n' >>"$A_OUT/README.md"
    run_gw "$B" open feat/x
    expect_rc 1 "A の .git が消えたときの B からの open" || return 1
    expect_reason_has "close feat/x" "A の .git が消えたときの B からの open" || return 1
    run_gw "$B" close feat/x
    expect_rc 1 "変更があるときの B からの close" || return 1
    expect_reason_has "README.md" "変更があるときの B からの close" || return 1
    expect_kept "$A_OUT" "変更があるときの B からの close" || return 1
    git -C "$A_OUT" checkout -q -- README.md || return 1
    run_gw "$B" close feat/x
    expect_rc 0 "変更が無いときの B からの close" || return 1
    expect_cleaned "$A_OUT" "変更が無いときの B からの close" || return 1
}

t_close_from_other_rejects_broken_with_files() {
    setup_two other_broken_files || return 1
    rm -f "$A_OUT/.git" || return 1
    run_gw "$B" close feat/x
    expect_rc 1 "ファイルが残るときの B からの close" || return 1
    expect_reason_has "$A_OUT を消してから" "ファイルが残るときの B からの close" || return 1
    expect_kept "$A_OUT" "ファイルが残るときの B からの close" || return 1
    [ -f "$A_OUT/feat.txt" ] || { echo "B からの close がファイルを消した"; return 1; }
}

t_status_lists_origin_gone() {
    setup_two status_origin_gone || return 1
    run_gw "$B" status
    expect_rc 0 "A が使えるときの B の status" || return 1
    if grep -qF "feat/x" "$G_OUT"; then echo "B の status が、A で使っている外の作業フォルダを出した"; return 1; fi
    rm -rf "$A" || return 1
    run_gw "$B" status
    expect_rc 0 "A の消えたあとの B の status" || return 1
    expect_out_has "食い違い" "A の消えたあとの B の status" || return 1
    expect_out_has "close feat/x" "A の消えたあとの B の status の案内" || return 1
}

# takeover が失敗したとき、外の作業フォルダが A の下に変更ごと残っていること
expect_still_at_a() { # <説明>
    expect_rc 1 "$1" || return 1
    expect_reason "$1" || return 1
    [ ! -s "$G_OUT" ] || { echo "$1: 失敗したのに標準出力に出した"; cat "$G_OUT"; return 1; }
    [ "$(registered "$A_OUT")" = 1 ] || { echo "$1: A の外の作業フォルダの git の登録が消えた"; return 1; }
    [ "$(registered "$B_OUT")" = 0 ] || { echo "$1: B の下に git の登録ができた"; return 1; }
}

t_takeover_moves_from_other() {
    setup_two takeover_moves || return 1
    local before
    printf 'changed\n' >>"$A_OUT/README.md"
    printf 'staged\n' >"$A_OUT/staged.txt"
    git -C "$A_OUT" add staged.txt || return 1
    printf 'new\n' >"$A_OUT/untracked.txt"
    before=$(git -C "$A_OUT" status --porcelain)
    run_gw "$B" takeover feat/x
    expect_rc 0 "B からの takeover" || return 1
    expect_out_is "$B_OUT" "B からの takeover が出す場所" || return 1
    [ ! -e "$A_OUT" ] || { echo "A の下に外の作業フォルダが残った"; return 1; }
    [ "$(registered "$A_OUT")" = 0 ] || { echo "A の下の外の作業フォルダの git の登録が残った"; return 1; }
    [ "$(registered "$B_OUT")" = 1 ] || { echo "B の下の外の作業フォルダが git に登録されていない"; return 1; }
    expect_on_branch "$B_OUT" feat/x "移したあとの外の作業フォルダ" || return 1
    [ "$(git -C "$B_OUT" status --porcelain)" = "$before" ] ||
        { echo "コミットしていない変更が変わった"; git -C "$B_OUT" status --porcelain; return 1; }
    [ "$(cat "$B_OUT/untracked.txt")" = new ] || { echo "git の管理外のファイルの中身が変わった"; return 1; }
    [ "$(field branch)" = feat/x ] || { echo "記録の branch が [$(field branch)]"; return 1; }
    [ "$(field folder)" = "$B_OUT" ] || { echo "記録の folder が [$(field folder)]"; return 1; }
    [ "$(field origin_folder)" = "$B" ] || { echo "記録の origin_folder が [$(field origin_folder)]"; return 1; }
    expect_detached_at "$B" "$(git -C "$CLONE" rev-parse main)" "takeover のあとの B" || return 1
    run_gw "$B" git rev-parse --abbrev-ref HEAD
    expect_rc 0 "takeover のあとの B からの git" || return 1
    expect_out_is feat/x "takeover のあとの B からの git" || return 1
}

# 履歴の行を <branch> <origin_folder> で出す。時刻が ISO 8601 でない行は bad にする
history_rows() {
    perl -MJSON::PP -ne '
        my $d = JSON::PP->new->decode($_);
        my $ok = $d->{created_at} =~ /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/ && keys(%$d) == 3;
        print $ok ? "$d->{branch} $d->{origin_folder}\n" : "bad\n";
    ' "$CLONE_GIT/keirekipro-gate-work/history.jsonl"
}

t_history_kept() {
    setup_two history || return 1
    run_gw "$B" takeover feat/x
    expect_rc 0 "B からの takeover" || return 1
    run_gw "$B" close feat/x
    expect_rc 0 "B からの close" || return 1
    [ ! -e "$REC" ] || { echo "close のあとに記録が残った"; return 1; }
    [ "$(history_rows)" = "$(printf 'feat/x %s\nfeat/x %s' "$A" "$B")" ] ||
        { echo "履歴が違う"; history_rows; return 1; }
}

t_takeover_own_folder() {
    setup_case takeover_own || return 1
    run_gw "$CLONE" open
    expect_rc 0 "準備: open" || return 1
    printf 'changed\n' >>"$OUT_DIR/README.md"
    cp "$REC" "$CASE_DIR/rec-before.json" || return 1
    run_gw "$CLONE" takeover feat/x
    expect_rc 0 "同じ会話の作業フォルダからの takeover" || return 1
    expect_out_is "$OUT_DIR" "同じ会話の作業フォルダからの takeover が出す場所" || return 1
    cmp -s "$REC" "$CASE_DIR/rec-before.json" || { echo "記録が変わった"; return 1; }
    [ "$(git -C "$OUT_DIR" status --porcelain)" = " M README.md" ] || { echo "変更が変わった"; return 1; }
}

t_takeover_rewrites_missing_record() {
    setup_two takeover_norecord || return 1
    rm -f "$REC" || return 1
    run_gw "$B" takeover feat/x
    expect_rc 0 "記録の無い外の作業フォルダの takeover" || return 1
    expect_out_is "$B_OUT" "記録の無い外の作業フォルダの takeover が出す場所" || return 1
    [ "$(field origin_folder)" = "$B" ] || { echo "記録の origin_folder が [$(field origin_folder)]"; return 1; }
    rm -f "$REC" || return 1
    run_gw "$B" takeover feat/x
    expect_rc 0 "記録の無い自分の外の作業フォルダの takeover" || return 1
    [ "$(field folder)" = "$B_OUT" ] || { echo "記録の folder が [$(field folder)]"; return 1; }
}

t_takeover_rejects_unusable() {
    setup_two takeover_unusable || return 1
    run_gw "$B" takeover feat/none
    expect_rc 1 "外の作業フォルダの無いブランチの takeover" || return 1
    expect_reason "外の作業フォルダの無いブランチの takeover" || return 1
    run_gw "$B" takeover
    expect_rc 1 "ブランチを省いた takeover" || return 1
    printf 'left\n' >"$A_OUT/left.txt"
    mv "$A_OUT/.git" "$CASE_DIR/dotgit" || return 1
    run_gw "$B" takeover feat/x
    expect_still_at_a ".git が消えた外の作業フォルダの takeover" || return 1
    expect_reason_has "close feat/x" ".git が消えた外の作業フォルダの takeover" || return 1
    [ -f "$A_OUT/left.txt" ] || { echo "残っていたファイルが消えた"; return 1; }
    rm -rf "$A_OUT" || return 1
    run_gw "$B" takeover feat/x
    expect_still_at_a "消えた外の作業フォルダの takeover" || return 1
    expect_reason_has "close feat/x" "消えた外の作業フォルダの takeover" || return 1
}

t_takeover_rejects_existing_destination() {
    setup_two takeover_dest || return 1
    mkdir -p "$B_OUT" || return 1
    printf 'left\n' >"$B_OUT/left.txt"
    run_gw "$B" takeover feat/x
    expect_still_at_a "移す先にフォルダがあるときの takeover" || return 1
    expect_reason_has "$B_OUT" "移す先にフォルダがあるときの takeover" || return 1
    [ "$(ls -A "$B_OUT")" = left.txt ] || { echo "移す先のフォルダの中身が変わった"; return 1; }
    [ "$(field folder)" = "$A_OUT" ] || { echo "記録の folder が [$(field folder)]"; return 1; }
}

t_takeover_record_write_failure_restores() {
    setup_two takeover_write_failure || return 1
    printf 'changed\n' >>"$A_OUT/README.md"
    # 記録のファイルの場所に空でないフォルダを置き、記録を書けなくする
    rm -f "$REC" && mkdir -p "$REC/keep" || return 1
    run_gw "$B" takeover feat/x
    expect_still_at_a "記録を書けないときの takeover" || return 1
    expect_reason_has "戻しました" "記録を書けないときの takeover" || return 1
    [ "$(git -C "$A_OUT" status --porcelain)" = " M README.md" ] || { echo "戻したあとの変更が変わった"; return 1; }
    [ ! -e "$B_OUT" ] || { echo "B の下にフォルダが残った"; return 1; }
}

# 引き継いだ作業の集計が、B で取り出していたブランチの作業として数えられないように、B はブランチを手放す
t_takeover_detaches_branch() {
    setup_two takeover_branch || return 1
    local main
    main=$(git -C "$CLONE" rev-parse main) || return 1
    git -C "$B" switch -q -c feat/m || return 1
    # 移せなかったときと、記録を書けなかったときは、B をもとのブランチに戻す
    git -C "$CLONE" worktree lock "$A_OUT" || return 1
    run_gw "$B" takeover feat/x
    [ "$G_RC" != 0 ] || { echo "動かせない外の作業フォルダの takeover が成功した"; return 1; }
    [ "$(registered "$A_OUT")" = 1 ] || { echo "動かせない外の作業フォルダの takeover が登録を変えた"; return 1; }
    expect_on_branch "$B" feat/m "移せなかったあとの B" || return 1
    git -C "$CLONE" worktree unlock "$A_OUT" || return 1
    mv "$REC" "$CASE_DIR/rec.json" && mkdir -p "$REC/keep" || return 1
    run_gw "$B" takeover feat/x
    expect_still_at_a "B がブランチを取り出していて、記録を書けないときの takeover" || return 1
    expect_on_branch "$B" feat/m "記録を書けなかったあとの B" || return 1
    rm -rf "$REC" && mv "$CASE_DIR/rec.json" "$REC" || return 1
    run_gw "$B" takeover feat/x
    expect_rc 0 "B がブランチを取り出しているときの takeover" || return 1
    expect_detached_at "$B" "$main" "B がブランチを取り出しているときの takeover のあとの B" || return 1
    [ "$(git -C "$CLONE" rev-parse feat/m)" = "$main" ] || { echo "feat/m のコミットが変わった"; return 1; }
    # 引き継いだあとでブランチを取り出していても、引き継ぎ直すと手放す
    git -C "$B" switch -q feat/m || return 1
    run_gw "$B" takeover feat/x
    expect_rc 0 "引き継ぎ直しの takeover" || return 1
    expect_detached_at "$B" "$main" "引き継ぎ直しの takeover のあとの B" || return 1
}

t_takeover_rejects_uncommitted() {
    setup_two takeover_uncommitted || return 1
    git -C "$B" switch -q -c feat/m || return 1
    printf 'changed\n' >>"$B/README.md"
    run_gw "$B" takeover feat/x
    expect_still_at_a "B にコミットしていない変更があるときの takeover" || return 1
    expect_reason_has "README.md" "B にコミットしていない変更があるときの takeover" || return 1
    expect_on_branch "$B" feat/m "拒んだあとの B" || return 1
    [ "$(git -C "$B" status --porcelain)" = " M README.md" ] || { echo "B の変更が変わった"; return 1; }
}

t_takeover_rejects_second_outside() {
    setup_two takeover_second || return 1
    local m_out="$B/.claude/worktrees/gate-work-feat-m"
    git -C "$B" switch -q -c feat/m || return 1
    run_gw "$B" open
    expect_rc 0 "準備: B からの open" || return 1
    printf 'changed\n' >>"$m_out/README.md"
    run_gw "$B" takeover feat/x
    expect_still_at_a "B に別のブランチの外の作業フォルダがあるときの takeover" || return 1
    expect_reason_has "feat/m" "B に別のブランチの外の作業フォルダがあるときの takeover" || return 1
    [ "$(field folder)" = "$A_OUT" ] || { echo "記録の folder が [$(field folder)]"; return 1; }
    [ "$(git -C "$m_out" status --porcelain)" = " M README.md" ] || { echo "B の外の作業フォルダの変更が変わった"; return 1; }
    run_gw "$B" git rev-parse --abbrev-ref HEAD
    expect_out_is feat/m "拒んだあとの B からの git" || return 1
    run_gw "$A" git rev-parse --abbrev-ref HEAD
    expect_out_is feat/x "拒んだあとの A からの git" || return 1
}

# ---------------------------------------------------------------------
# 記録が読めない場合と、無い場合

t_unreadable_record_present() {
    setup_case unreadable_present || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    printf '{broken' >"$REC"
    printf 'changed\n' >>"$OUT_DIR/README.md"
    run_gw "$CLONE" status
    expect_rc 0 "記録が読めないときの status" || return 1
    expect_out_has "食い違い" "記録が読めないときの status" || return 1
    expect_out_has "open feat/x" "記録が読めないときの status の案内" || return 1
    run_gw "$CLONE" close feat/x
    expect_rc 1 "記録が読めず変更があるときの close" || return 1
    expect_reason_has "README.md" "記録が読めず変更があるときの close" || return 1
    run_gw "$CLONE" open feat/x
    expect_rc 0 "記録が読めないときの open" || return 1
    expect_out_is "$OUT_DIR" "記録が読めないときの open が出す場所" || return 1
    [ "$(field folder)" = "$OUT_DIR" ] && [ "$(field origin_folder)" = "$TOP" ] && [ "$(field branch)" = feat/x ] ||
        { echo "open が記録を書き直していない: $(cat "$REC")"; return 1; }
    grep -qF changed "$OUT_DIR/README.md" || { echo "open が外の作業フォルダの変更を消した"; return 1; }
}

t_missing_record_open() {
    setup_case missing_record_open || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    rm -f "$REC"
    run_gw "$CLONE" open feat/x
    expect_rc 0 "記録が無いときの open" || return 1
    expect_out_is "$OUT_DIR" "記録が無いときの open が出す場所" || return 1
    [ "$(field folder)" = "$OUT_DIR" ] || { echo "open が記録を書き直していない"; return 1; }
}

t_missing_record_close() {
    setup_case missing_record_close || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    rm -f "$REC"
    run_gw "$CLONE" close
    expect_rc 0 "記録が無いときの close" || return 1
    expect_cleaned "$OUT_DIR" "記録が無いときの close" || return 1
    [ ! -e "$OUT_DIR" ] || { echo "close のあとに外の作業フォルダが残った"; return 1; }
}

t_unreadable_record_without_worktree() {
    setup_case unreadable_only || return 1
    mkdir -p "${REC%/*}" || return 1
    printf '{broken' >"$REC"
    run_gw "$CLONE" status
    expect_rc 0 "読めない記録だけがあるときの status" || return 1
    expect_out_has "$REC" "読めない記録だけがあるときの status" || return 1
    run_gw "$CLONE" close feat/x
    expect_rc 0 "読めない記録だけがあるときの close" || return 1
    [ ! -e "$REC" ] || { echo "close のあとに読めない記録が残った"; return 1; }
    expect_on_branch "$CLONE" feat/x "close のあとの会話の作業フォルダ" || return 1
}

t_partial_record() {
    setup_case partial_record || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    printf '{"branch":"feat/x","folder":"%s","origin_folder":"%s","created_at":""}\n' "$OUT_DIR" "$TOP" >"$REC"
    run_gw "$CLONE" status feat/x
    expect_rc 0 "欄の欠けた記録の status" || return 1
    expect_out_has "食い違い" "欄の欠けた記録の status" || return 1
    run_gw "$CLONE" open
    expect_rc 0 "欄の欠けた記録の open" || return 1
    [ -n "$(field created_at)" ] || { echo "open が欄の欠けた記録を書き直していない"; return 1; }
    run_gw "$CLONE" close
    expect_rc 0 "書き直した記録の close" || return 1
    expect_cleaned "$OUT_DIR" "書き直した記録の close" || return 1
}

t_key_collision_keeps_other_record() {
    setup_case key_collision || return 1
    git -C "$CLONE" branch feat-x || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    local sub
    for sub in open close status; do
        run_gw "$CLONE" "$sub" feat-x
        expect_rc 1 "記録の名前が重なるブランチの $sub" || return 1
        expect_reason_has "feat/x" "記録の名前が重なるブランチの $sub" || return 1
    done
    expect_kept "$OUT_DIR" "記録の名前が重なるブランチを渡したあと" || return 1
    [ "$(field branch)" = feat/x ] || { echo "ほかのブランチの記録を書き換えた"; return 1; }
}

t_open_record_write_failure_restores() {
    setup_case record_write_failure || return 1
    # 記録のフォルダの場所に普通のファイルを置き、記録を書けなくする
    printf 'x\n' >"${REC%/*}"
    run_gw "$CLONE" open
    [ "$G_RC" != 0 ] || { echo "記録を書けないのに open が終了コード0で終わった"; return 1; }
    expect_reason "記録を書けない open" || return 1
    expect_on_branch "$CLONE" feat/x "記録を書けない open のあとの会話の作業フォルダ" || return 1
    [ "$(registered "$OUT_DIR")" = 0 ] || { echo "記録を書けないのに worktree の登録が残った"; return 1; }
    [ ! -e "$OUT_DIR" ] || { echo "記録を書けないのに外の作業フォルダが残った"; return 1; }
}

t_close_message_on_branch() {
    setup_case close_message || return 1
    git -C "$CLONE" branch feat/y || return 1
    run_gw "$CLONE" open feat/y
    expect_rc 0 "open" || return 1
    run_gw "$CLONE" close feat/y
    expect_rc 0 "close" || return 1
    if grep -qF "detached HEAD" "$G_OUT"; then echo "ブランチの上にいるのに close が detached HEAD と書いた"; return 1; fi
    expect_on_branch "$CLONE" feat/x "close のあとの会話の作業フォルダ" || return 1
}

# ---------------------------------------------------------------------
# 外の作業フォルダで git とテストとコンテナを動かすサブコマンド

# setup_case に加えて、feat/x の外の作業フォルダを開く
setup_open() { # <場合の名前>
    setup_case "$1" || return 1
    run_gw "$CLONE" open
    expect_rc 0 "準備の open" || return 1
}

# 拒んで終了コード1と理由を返すこと
expect_refused() { # <サブコマンド> [<引数>]...
    run_gw "$CLONE" "$@"
    expect_rc 1 "$*" || return 1
    expect_reason "$*" || return 1
}

# 受け取った引数を1行に1つ書き、今の場所も書く偽の docker を作り、PATH の先頭に置く。
# 終了コードは FAKE_DOCKER_RC で決める
setup_fake_docker() {
    mkdir -p "$CASE_DIR/bin" || return 1
    cat >"$CASE_DIR/bin/docker" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$FAKE_DOCKER_LOG"
{ pwd -W 2>/dev/null || pwd; } >"$FAKE_DOCKER_LOG.cwd"
exit "${FAKE_DOCKER_RC:-0}"
SH
    chmod +x "$CASE_DIR/bin/docker" || return 1
    export FAKE_DOCKER_LOG="$CASE_DIR/docker.txt"
    PATH="$(cd "$CASE_DIR/bin" && pwd):$PATH"
}

expect_docker_args() { # <期待する引数。1行に1つ> <説明>
    [ "$(cat "$FAKE_DOCKER_LOG" 2>/dev/null)" = "$1" ] && return 0
    echo "$2: docker が受け取った引数が違う"
    echo "期待:"
    printf '%s\n' "$1"
    echo "実際:"
    cat "$FAKE_DOCKER_LOG"
    return 1
}

# origin の main を、別の作業フォルダから1つ進める
advance_origin_main() { # <ファイル> <中身>
    printf '%s\n' "$2" >"$CASE_DIR/seed/$1"
    git -C "$CASE_DIR/seed" add "$1" || return 1
    git -C "$CASE_DIR/seed" commit -q -m next || return 1
    git -C "$CASE_DIR/seed" push -q "$ORIGIN" main || return 1
}

t_git_runs_in_outside() {
    setup_open git_runs || return 1
    printf 'out\n' >"$OUT_DIR/out.txt"
    run_gw "$CLONE" git status --short
    expect_rc 0 "git status" || return 1
    expect_out_is "?? out.txt" "git status が出す外の作業フォルダの変更" || return 1
    run_gw "$CLONE" git add out.txt
    expect_rc 0 "git add" || return 1
    run_gw "$CLONE" git diff --cached --name-only
    expect_out_is "out.txt" "git add のあとの git diff" || return 1
    [ -z "$(git -C "$CLONE" status --porcelain)" ] || { echo "会話の作業フォルダが変わった"; return 1; }
    run_gw "$CLONE" git rev-parse --abbrev-ref HEAD
    expect_out_is "feat/x" "git rev-parse" || return 1
    run_gw "$CLONE" git ls-files feat.txt
    expect_out_is "feat.txt" "git ls-files" || return 1
    run_gw "$CLONE" git log -1 --format=%s
    expect_out_is "feat" "git log" || return 1
    run_gw "$CLONE" git show --format=%s --name-only HEAD
    expect_out_has "feat.txt" "git show" || return 1
    run_gw "$CLONE" git merge-base origin/main HEAD
    expect_out_is "$(git -C "$CLONE" rev-parse origin/main)" "git merge-base" || return 1
    # git の終了コードをそのまま返す
    run_gw "$CLONE" git rev-parse --verify no-such-ref
    expect_rc 128 "失敗する git rev-parse" || return 1
    expect_reason "失敗する git rev-parse" || return 1
}

t_git_rejects_other_subcommands() {
    setup_open git_others || return 1
    expect_refused git || return 1
    expect_refused git commit -m x || return 1
    expect_refused git push origin feat/x || return 1
    expect_refused git config user.name x || return 1
    expect_refused git reset --hard origin/main || return 1
    expect_refused git -C "$CLONE" status || return 1
    [ "$(git -C "$OUT_DIR" rev-parse HEAD)" = "$FEAT_COMMIT" ] || { echo "拒んだのに外の作業フォルダの HEAD が動いた"; return 1; }
}

t_git_rejects_output_file() {
    setup_open git_output || return 1
    local sub
    for sub in diff log show; do
        expect_refused git "$sub" "--output=$CLONE/README.md" || return 1
        expect_refused git "$sub" --output "$CLONE/README.md" || return 1
    done
    [ -z "$(git -C "$CLONE" status --porcelain)" ] || { echo "会話の作業フォルダのファイルを書き換えた"; return 1; }
    # --no-index のとき、git は -S のあとの -- を探す文字と読み、そのあとの --output を指定として受け付ける
    run_gw "$CLONE" git diff --no-index -S -- "--output=$CASE_DIR/written.txt" README.md feat.txt
    [ ! -e "$CASE_DIR/written.txt" ] || { echo "git diff が外の作業フォルダの外にファイルを書いた"; return 1; }
    expect_rc 1 "git diff --no-index -S -- --output" || return 1
    expect_reason_has "ファイルに書く指定" "git diff --no-index -S -- --output" || return 1
}

t_git_fetch_only_origin() {
    setup_open git_fetch || return 1
    local main_before
    main_before=$(git -C "$CLONE" rev-parse origin/main)
    expect_refused git fetch "$ORIGIN" main || return 1
    expect_refused git fetch . feat/x:refs/remotes/origin/main || return 1
    expect_refused git fetch origin feat/x:refs/remotes/origin/main || return 1
    expect_refused git fetch origin +feat/x || return 1
    expect_refused git fetch --refmap=feat/x:refs/remotes/origin/main origin feat/x || return 1
    expect_refused git fetch --upload-pack=x origin || return 1
    [ "$(git -C "$CLONE" rev-parse origin/main)" = "$main_before" ] || { echo "拒んだのに origin/main が動いた"; return 1; }
    advance_origin_main next.txt next || return 1
    run_gw "$CLONE" git fetch -q origin main
    expect_rc 0 "git fetch origin main" || return 1
    [ "$(git -C "$CLONE" rev-parse origin/main)" = "$(git -C "$ORIGIN" rev-parse main)" ] ||
        { echo "git fetch origin main が origin/main を進めていない"; return 1; }
    run_gw "$CLONE" git fetch
    expect_rc 0 "引数の無い git fetch" || return 1
}

t_git_merge_only_origin() {
    setup_open git_merge || return 1
    git -C "$CLONE" branch other origin/main || return 1
    git -C "$CLONE" push -q origin other || return 1
    advance_origin_main next.txt next || return 1
    git -C "$CLONE" fetch -q || return 1
    expect_refused git merge || return 1
    expect_refused git merge other || return 1
    expect_refused git merge origin/other || return 1
    expect_refused git merge "$(git -C "$CLONE" rev-parse origin/main)" || return 1
    expect_refused git merge origin/main origin/feat/x || return 1
    expect_refused git merge -s ours origin/main || return 1
    [ "$(git -C "$OUT_DIR" rev-parse HEAD)" = "$FEAT_COMMIT" ] || { echo "拒んだのに外の作業フォルダの HEAD が動いた"; return 1; }
    run_gw "$CLONE" git merge origin/feat/x
    expect_rc 0 "git merge origin/feat/x" || return 1
    run_gw "$CLONE" git merge --no-edit origin/main
    expect_rc 0 "git merge origin/main" || return 1
    [ -f "$OUT_DIR/next.txt" ] || { echo "git merge origin/main が外の作業フォルダに取り込んでいない"; return 1; }
    expect_detached_at "$CLONE" "$FEAT_COMMIT" "取り込みのあとの会話の作業フォルダ" || return 1
}

t_git_merge_conflict_then_commit() {
    setup_open git_merge_conflict || return 1
    advance_origin_main README.md theirs || return 1
    printf 'ours\n' >"$OUT_DIR/README.md"
    printf 'ours\n' >"$CASE_DIR/msg.txt"
    run_gw "$CLONE" git add README.md
    run_gw "$CLONE" commit -F "$CASE_DIR/msg.txt"
    expect_rc 0 "取り込みの前の commit" || return 1
    run_gw "$CLONE" git fetch -q
    run_gw "$CLONE" git merge origin/main
    expect_rc 1 "衝突する git merge" || return 1
    run_gw "$CLONE" git merge --abort
    expect_rc 0 "git merge --abort" || return 1
    run_gw "$CLONE" git merge origin/main
    expect_rc 1 "2回目の衝突する git merge" || return 1
    printf 'both\n' >"$OUT_DIR/README.md"
    run_gw "$CLONE" git add README.md
    expect_rc 0 "衝突を直したあとの git add" || return 1
    printf 'merge\n' >"$CASE_DIR/msg.txt"
    run_gw "$CLONE" commit -F "$CASE_DIR/msg.txt"
    expect_rc 0 "衝突を直したあとの commit" || return 1
    git -C "$OUT_DIR" merge-base --is-ancestor origin/main HEAD ||
        { echo "commit のあとも origin/main を取り込んでいない"; return 1; }
}

t_commit_and_push() {
    setup_open commit_push || return 1
    local commit
    printf 'out\n' >"$OUT_DIR/out.txt"
    run_gw "$CLONE" git add out.txt
    # メッセージのファイルの相対のパスは、呼んだときの今の場所から読む
    mkdir -p "$CLONE/.claude/worktrees/msg" || return 1
    printf '外の変更\n' >"$CLONE/.claude/worktrees/msg/m.txt"
    run_gw "$CLONE/.claude/worktrees" commit -F msg/m.txt
    expect_rc 0 "相対のパスの commit" || return 1
    commit=$(git -C "$OUT_DIR" rev-parse HEAD)
    [ "$(git -C "$OUT_DIR" log -1 --format=%s)" = "外の変更" ] || { echo "コミットのメッセージが違う"; return 1; }
    [ "$(git -C "$OUT_DIR" rev-parse HEAD~1)" = "$FEAT_COMMIT" ] || { echo "外の作業フォルダのブランチにコミットしていない"; return 1; }
    expect_detached_at "$CLONE" "$FEAT_COMMIT" "commit のあとの会話の作業フォルダ" || return 1
    run_gw "$CLONE" push
    expect_rc 0 "push" || return 1
    # 同じ作業フォルダの vuln-review.sh の check-push を呼び、origin の main に仕組みが無いので通る
    expect_out_has "RESULT: not-installed" "push の前の check-push" || return 1
    [ "$(git -C "$ORIGIN" rev-parse feat/x)" = "$commit" ] || { echo "push が origin のブランチに届いていない"; return 1; }
}

t_push_never_forces() {
    setup_open push_no_force || return 1
    local base other
    # origin の feat/x を、手元に無い別のコミットにする
    base=$(git -C "$ORIGIN" rev-parse main) || return 1
    other=$(git -C "$ORIGIN" commit-tree -p "$base" -m other "$base^{tree}") || return 1
    git -C "$ORIGIN" update-ref refs/heads/feat/x "$other" || return 1
    run_gw "$CLONE" push
    [ "$G_RC" != 0 ] || { echo "origin のブランチが別のコミットなのに push が終了コード0で終わった"; return 1; }
    expect_reason "拒まれた push" || return 1
    expect_refused push --force || return 1
    expect_refused push origin +feat/x || return 1
    [ "$(git -C "$ORIGIN" rev-parse feat/x)" = "$other" ] || { echo "push が origin のブランチを上書きした"; return 1; }
    # 名前が + で始まるブランチを、強制の push の指定として git に渡さない
    run_gw "$CLONE" close
    git -C "$CLONE" branch p "$FEAT_COMMIT" || return 1
    git -C "$CLONE" branch +p "$FEAT_COMMIT" || return 1
    git -C "$ORIGIN" update-ref refs/heads/p "$other" || return 1
    run_gw "$CLONE" open +p
    expect_rc 0 "名前が + で始まるブランチの open" || return 1
    run_gw "$CLONE" push
    expect_rc 0 "名前が + で始まるブランチの push" || return 1
    [ "$(git -C "$ORIGIN" rev-parse refs/heads/p)" = "$other" ] ||
        { echo "名前が + で始まるブランチの push が別のブランチを上書きした"; return 1; }
    [ "$(git -C "$ORIGIN" rev-parse refs/heads/+p)" = "$FEAT_COMMIT" ] ||
        { echo "名前が + で始まるブランチが origin に届いていない"; return 1; }
}

t_commit_push_reject_main() {
    setup_case commit_main || return 1
    run_gw "$CLONE" open main
    expect_rc 0 "main の open" || return 1
    local out="$TOP/.claude/worktrees/gate-work-main" before
    before=$(git -C "$ORIGIN" rev-parse main)
    printf 'x\n' >"$out/x.txt"
    run_gw "$CLONE" git add x.txt
    expect_rc 0 "main の外の作業フォルダの git add" || return 1
    printf 'm\n' >"$CASE_DIR/msg.txt"
    expect_refused commit -F "$CASE_DIR/msg.txt" || return 1
    [ "$(git -C "$out" rev-parse HEAD)" = "$before" ] || { echo "main にコミットした"; return 1; }
    git -C "$out" commit -q -m x || return 1
    expect_refused push || return 1
    [ "$(git -C "$ORIGIN" rev-parse main)" = "$before" ] || { echo "main を push した"; return 1; }
    # ブランチを取り出していないとき
    git -C "$out" switch -q --detach || return 1
    printf 'y\n' >>"$out/x.txt"
    git -C "$out" add x.txt || return 1
    before=$(git -C "$out" rev-parse HEAD)
    expect_refused commit -F "$CASE_DIR/msg.txt" || return 1
    expect_refused push || return 1
    [ "$(git -C "$out" rev-parse HEAD)" = "$before" ] || { echo "ブランチを取り出していないのにコミットした"; return 1; }
}

# 偽の vuln-review.sh。引数と、呼ばれたときの git の最上位と、origin のブランチのコミットを calls に足し、
# 同じフォルダの check-rc に書いた終了コードで終わる
IFS= read -r -d '' FAKE_VR <<'SH' || true
#!/bin/bash
here=$(dirname "$0")
printf '%s|%s|%s\n' "$*" "$(git rev-parse --show-toplevel)" "$(git ls-remote origin "refs/heads/$2" | cut -c1-40)" >>"$here/calls"
echo "RESULT: fake"
echo "偽の check-push の理由" >&2
exit "$(cat "$here/check-rc")"
SH

# gate-work.sh の写しと偽の vuln-review.sh を、会話の作業フォルダの git が無視する場所に並べて置く。
# 外の作業フォルダのブランチに1つコミットを足す。決める変数: FAKE_VR_DIR NEW_COMMIT
setup_fake_check_push() { # <場合の名前>
    setup_open "$1" || return 1
    local base="$CLONE/.claude/worktrees/gw-copy/.claude/scripts"
    mkdir -p "$base/gate-work" "$base/vuln-review" || return 1
    cp "$GW" "$base/gate-work/gate-work.sh" || return 1
    FAKE_VR_DIR="$base/vuln-review"
    printf '%s' "$FAKE_VR" >"$FAKE_VR_DIR/vuln-review.sh"
    printf 'new\n' >"$OUT_DIR/new.txt"
    git -C "$OUT_DIR" add new.txt || return 1
    git -C "$OUT_DIR" commit -q -m new || return 1
    NEW_COMMIT=$(git -C "$OUT_DIR" rev-parse HEAD) || return 1
}

# 写しの gate-work.sh を、会話の作業フォルダを今の場所にして、相対のパスで動かす。結果の置き方は run_gw と同じ
run_gw_copy() { # <偽の check-push の終了コード> <サブコマンド> [<引数>]...
    printf '%s\n' "$1" >"$FAKE_VR_DIR/check-rc"
    shift
    G_OUT="$CASE_DIR/out.txt"
    G_ERR="$CASE_DIR/err.txt"
    (cd "$CLONE" && bash .claude/worktrees/gw-copy/.claude/scripts/gate-work/gate-work.sh "$@") >"$G_OUT" 2>"$G_ERR"
    G_RC=$?
}

# 偽の check-push が、外の作業フォルダのブランチの名前で、会話の作業フォルダの中で、push の前に1回だけ呼ばれたこと
expect_check_push_called() { # <説明>
    local want="check-push feat/x|$TOP|$FEAT_COMMIT" got
    got=$(cat "$FAKE_VR_DIR/calls" 2>/dev/null)
    [ "$got" = "$want" ] && return 0
    echo "$1: check-push の呼ばれ方が [$got] で、[$want] ではない"
    return 1
}

t_push_stops_without_record() {
    local rc
    for rc in 1 2; do
        setup_fake_check_push "push_check_$rc" || return 1
        run_gw_copy "$rc" push
        expect_rc "$rc" "check-push が終了コード $rc のときの push" || return 1
        expect_reason_has "check-push が終了コード $rc で終わったので、push しませんでした" "check-push が終了コード $rc のときの push" || return 1
        grep -qF '偽の check-push の理由' "$G_ERR" || { echo "check-push の理由を出していない"; cat "$G_ERR"; return 1; }
        expect_check_push_called "check-push が終了コード $rc のとき" || return 1
        [ "$(git -C "$ORIGIN" rev-parse feat/x)" = "$FEAT_COMMIT" ] ||
            { echo "check-push が終了コード $rc なのに push した"; return 1; }
    done
}

t_push_with_record() {
    setup_fake_check_push push_check_ok || return 1
    run_gw_copy 0 push
    expect_rc 0 "check-push が終了コード0のときの push" || return 1
    expect_check_push_called "check-push が終了コード0のとき" || return 1
    [ "$(git -C "$ORIGIN" rev-parse feat/x)" = "$NEW_COMMIT" ] || { echo "check-push が終了コード0なのに push していない"; return 1; }
}

t_commit_rejects_other_forms() {
    setup_open commit_forms || return 1
    printf 'out\n' >"$OUT_DIR/out.txt"
    run_gw "$CLONE" git add out.txt
    printf 'm\n' >"$CASE_DIR/msg.txt"
    expect_refused commit || return 1
    expect_refused commit -m x || return 1
    expect_refused commit -F || return 1
    expect_refused commit -F "$CASE_DIR/no-such-file" || return 1
    expect_refused commit -F "$CASE_DIR/msg.txt" --amend || return 1
    [ "$(git -C "$OUT_DIR" rev-parse HEAD)" = "$FEAT_COMMIT" ] || { echo "拒んだのにコミットした"; return 1; }
}

t_run_uses_outside_folder() {
    setup_open run_cwd || return 1
    mkdir -p "$OUT_DIR/sub" || return 1
    cat >"$OUT_DIR/sub/s.sh" <<'SH'
{ pwd -W 2>/dev/null || pwd; }
git rev-parse --show-toplevel
printf '[%s]\n' "$@"
exit 10
SH
    run_gw "$CLONE" run sub/s.sh "a b" --session=x
    expect_rc 10 "run" || return 1
    expect_reason "終了コードが0でない run" || return 1
    expect_out_is "$OUT_DIR
$OUT_DIR
[a b]
[--session=x]" "run で動かしたスクリプトの今の場所と引数" || return 1
    printf 'exit 0\n' >"$OUT_DIR/sub/ok.sh"
    run_gw "$CLONE" run ./sub/../sub/ok.sh
    expect_rc 0 "外の作業フォルダの中を指す .. を含むパスの run" || return 1
}

t_run_rejects_outside() {
    setup_open run_outside || return 1
    mkdir -p "$OUT_DIR/sub" "${OUT_DIR}2" || return 1
    printf 'echo ran >"%s"\n' "$CASE_DIR/ran" >"$CASE_DIR/evil.sh"
    cp "$CASE_DIR/evil.sh" "$OUT_DIR/../evil.sh" || return 1
    cp "$CASE_DIR/evil.sh" "${OUT_DIR}2/evil.sh" || return 1
    cp "$CASE_DIR/evil.sh" "$OUT_DIR/sub/evil.txt" || return 1
    expect_refused run || return 1
    expect_refused run ../evil.sh || return 1
    expect_refused run sub/../../evil.sh || return 1
    expect_refused run ../gate-work-feat-x2/evil.sh || return 1
    expect_refused run "$CASE_DIR/evil.sh" || return 1
    expect_refused run sub/evil.txt || return 1
    expect_refused run sub/no-such.sh || return 1
    [ ! -e "$CASE_DIR/ran" ] || { echo "動かしてはいけないスクリプトを動かした"; return 1; }
}

# 外の作業フォルダの中から外を指すシンボリックリンク。シンボリックリンクを作れない Windows の PC では、
# ln が写しを作るので、リンクになったときに見る。Linux のコンテナでは必ずリンクになる
t_run_rejects_symlink_outside() {
    setup_open run_symlink || return 1
    mkdir -p "$CASE_DIR/away" || return 1
    printf 'echo ran >"%s"\n' "$CASE_DIR/ran" >"$CASE_DIR/away/evil.sh"
    ln -s "$CASE_DIR/away/evil.sh" "$OUT_DIR/link.sh" || return 1
    ln -s "$CASE_DIR/away" "$OUT_DIR/linkdir" || return 1
    if [ -L "$OUT_DIR/link.sh" ]; then
        expect_refused run link.sh || return 1
        expect_refused run linkdir/evil.sh || return 1
        [ ! -e "$CASE_DIR/ran" ] || { echo "リンクの先のスクリプトを動かした"; return 1; }
    fi
}

t_shellcheck_runs_in_outside() {
    setup_open shellcheck || return 1
    setup_fake_docker || return 1
    printf 'echo a\n' >"$OUT_DIR/a.sh"
    printf 'echo gone\n' >"$OUT_DIR/gone.sh"
    git -C "$OUT_DIR" add a.sh gone.sh || return 1
    rm -f "$OUT_DIR/gone.sh"
    printf 'echo b\n' >"$OUT_DIR/b c.sh"
    run_gw "$CLONE" shellcheck
    expect_rc 0 "shellcheck" || return 1
    # git ls-files は、まだ git に入れていないファイルを先に出す
    expect_docker_args "run
--rm
-v
$OUT_DIR:/mnt
koalaman/shellcheck:v0.11.0
b c.sh
a.sh" "shellcheck" || return 1
    [ "$(cat "$FAKE_DOCKER_LOG.cwd")" = "$OUT_DIR" ] || { echo "shellcheck の今の場所が外の作業フォルダでない"; return 1; }
    export FAKE_DOCKER_RC=1
    run_gw "$CLONE" shellcheck
    [ "$G_RC" != 0 ] || { echo "shellcheck の失敗が終了コードに出ていない"; return 1; }
    expect_reason "失敗した shellcheck" || return 1
    expect_refused shellcheck a.sh || return 1
}

t_container_args() {
    setup_open container_args || return 1
    setup_fake_docker || return 1
    run_gw "$CLONE" container -e A=1 -e "B=x y" --platform linux/amd64 alpine:3 'apk add bash && bash /w/a.sh'
    expect_rc 0 "container" || return 1
    expect_docker_args "run
--rm
-v
$OUT_DIR:/w:ro
-e
A=1
-e
B=x y
--platform
linux/amd64
alpine:3
sh
-c
apk add bash && bash /w/a.sh" "container" || return 1
    run_gw "$CLONE" container alpine:3 true
    expect_rc 0 "指定の無い container" || return 1
    expect_docker_args "run
--rm
-v
$OUT_DIR:/w:ro
alpine:3
sh
-c
true" "指定の無い container" || return 1
    export FAKE_DOCKER_RC=3
    run_gw "$CLONE" container alpine:3 false
    expect_rc 3 "失敗した container" || return 1
    expect_reason "失敗した container" || return 1
}

t_container_rejects_other_options() {
    setup_open container_rejects || return 1
    setup_fake_docker || return 1
    local sock=/var/run/docker.sock:/var/run/docker.sock
    expect_refused container || return 1
    expect_refused container alpine:3 || return 1
    expect_refused container -v "$sock" alpine:3 true || return 1
    expect_refused container -v alpine:3 true || return 1
    expect_refused container "-v$sock" alpine:3 true || return 1
    expect_refused container "--volume=$sock" alpine:3 true || return 1
    expect_refused container -e A=1 --privileged alpine:3 true || return 1
    expect_refused container --platform=linux/amd64 alpine:3 true || return 1
    expect_refused container --platform --privileged alpine:3 true || return 1
    expect_refused container -e HOME alpine:3 true || return 1
    expect_refused container -e --privileged=1 alpine:3 true || return 1
    expect_refused container alpine:3 sh -c true || return 1
    expect_refused container "" true || return 1
    [ ! -e "$FAKE_DOCKER_LOG" ] || { echo "拒んだのに docker を動かした"; return 1; }
}

refuse_all() { # <説明>
    expect_refused git status || { echo "$1"; return 1; }
    expect_refused commit -F "$CASE_DIR/msg.txt" || { echo "$1"; return 1; }
    expect_refused push || { echo "$1"; return 1; }
    expect_refused run s.sh || { echo "$1"; return 1; }
    expect_refused shellcheck || { echo "$1"; return 1; }
    expect_refused container alpine:3 true || { echo "$1"; return 1; }
    [ ! -e "$CASE_DIR/ran" ] || { echo "$1: スクリプトを動かした"; return 1; }
    [ ! -e "$FAKE_DOCKER_LOG" ] || { echo "$1: docker を動かした"; return 1; }
}

# 外の作業フォルダが無いか使えないときに、どのサブコマンドも会話の作業フォルダを操作しないこと
t_subcommands_need_usable_outside() {
    setup_case need_outside || return 1
    setup_fake_docker || return 1
    printf 'm\n' >"$CASE_DIR/msg.txt"
    refuse_all "外の作業フォルダを開いていないとき" || return 1
    run_gw "$CLONE" open
    expect_rc 0 "open" || return 1
    printf 'echo ran >"%s"\n' "$CASE_DIR/ran" >"$OUT_DIR/s.sh"
    # 記録が無いとき。見張りのプログラムが外の作業フォルダと認めないので、open で記録を書き直すまで使わせない
    mv "$REC" "$CASE_DIR/rec.json" || return 1
    refuse_all "記録が無いとき" || return 1
    expect_reason_has "open feat/x" "記録が無いとき" || return 1
    mv "$CASE_DIR/rec.json" "$REC" || return 1
    # .git が消えて、git が上の会話の作業フォルダを操作するとき
    rm -f "$OUT_DIR/.git"
    refuse_all ".git が消えたとき" || return 1
    expect_reason_has "close feat/x" ".git が消えたとき" || return 1
    expect_detached_at "$CLONE" "$FEAT_COMMIT" ".git が消えたあとの会話の作業フォルダ" || return 1
}

t_subcommands_reject_two_outsides() {
    setup_open two_outsides || return 1
    git -C "$CLONE" branch feat/y || return 1
    run_gw "$CLONE" open feat/y
    expect_rc 0 "2つ目の open" || return 1
    expect_refused git status || return 1
    expect_reason_has "feat/x" "外の作業フォルダが2つあるとき" || return 1
    expect_reason_has "feat/y" "外の作業フォルダが2つあるとき" || return 1
    expect_reason_has "複数あり" "外の作業フォルダが2つあるとき" || return 1
    run_gw "$CLONE" close feat/y
    run_gw "$CLONE" git rev-parse --abbrev-ref HEAD
    expect_out_is "feat/x" "1つに戻したあとの git" || return 1
}

t_open_rejects_non_branch() {
    setup_case open_non_branch || return 1
    git -C "$CLONE" tag v1 || return 1
    local n
    for n in HEAD v1 origin/feat/x no-such; do
        expect_refused open "$n" || return 1
        expect_on_branch "$CLONE" feat/x "open $n のあとの会話の作業フォルダ" || return 1
        [ "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" = 1 ] || { echo "open $n が worktree を作った"; return 1; }
        [ ! -e "${REC%/*}" ] || { echo "open $n が記録を書いた"; return 1; }
    done
    # origin にだけあるブランチは、手元のブランチを作って取り出す
    git -C "$ORIGIN" branch feat/r main || return 1
    git -C "$CLONE" fetch -q || return 1
    run_gw "$CLONE" open feat/r
    expect_rc 0 "origin にだけあるブランチの open" || return 1
    expect_on_branch "$TOP/.claude/worktrees/gate-work-feat-r" feat/r "origin にだけあるブランチの外の作業フォルダ" || return 1
}

run_test "open が会話の作業フォルダを同じコミットの detached HEAD にし、外の作業フォルダにブランチを取り出して、その絶対のパスを出す(要件1の1)" t_open_detaches_and_creates
run_test "2回目の open は何もせずに同じ場所を出す(要件1の1)" t_open_twice_same
run_test "コミットしていない変更があると open が拒む(要件2の1)" t_open_rejects_uncommitted
run_test "open が途中で失敗すると会話の作業フォルダをもとのブランチに戻す(要件2の1)" t_open_failure_restores
run_test "会話の作業フォルダで取り出していないブランチの open は、会話の作業フォルダを変えない(要件2の1)" t_open_other_branch
run_test "status が記録の中身と外の作業フォルダの変更を出す(要件1の1)" t_status_shows_record_and_changes
run_test "status が記録と worktree の食い違いを示し、close を案内する(要件2の1)" t_status_shows_mismatch
run_test "close が外の作業フォルダを外して記録を消し、会話の作業フォルダは detached HEAD のまま残す(要件2の1)" t_close_removes
run_test "外の作業フォルダにコミットしていない変更があると close が拒む(要件2の1)" t_close_rejects_uncommitted
run_test "記録と worktree が食い違うとき、close が記録を消す(要件2の1)" t_close_cleans_mismatch
run_test "外の作業フォルダのフォルダが消えて git の登録だけが残るとき、open は消えたパスを出さずに close を案内して拒む(要件2の1)" t_open_rejects_missing_folder
run_test "外の作業フォルダのフォルダが消えて git の登録だけが残るとき、status が食い違いを示し、close を案内する(要件2の1)" t_status_shows_missing_folder
run_test "外の作業フォルダのフォルダが消えて git の登録だけが残るとき、close が登録と記録を消し、会話の作業フォルダは detached HEAD のまま残す(要件2の1)" t_close_cleans_missing_folder
run_test "外の作業フォルダの .git が消えてフォルダが残るとき、open は使えないパスを出さずに close を案内して拒む(要件2の1)" t_open_rejects_broken_folder
run_test "外の作業フォルダの .git が消えてフォルダが残るとき、status が食い違いを示し、会話の作業フォルダの変更を出さない(要件2の1)" t_status_shows_broken_folder
run_test "外の作業フォルダの .git が消えて空のフォルダだけが残るとき、close がフォルダと登録と記録を消す(要件2の1)" t_close_cleans_broken_empty_folder
run_test "外の作業フォルダの .git が消えてファイルが残るとき、close はファイルも登録も記録も消さずに拒む(要件2の1)" t_close_rejects_broken_folder_with_files
run_test "記録を作った会話の作業フォルダごと消えたとき、別の会話の作業フォルダから close で片付けて open できる(要件2の1)" t_close_from_other_after_origin_gone
run_test "記録を作った会話の作業フォルダも git の登録も消えたとき、別の会話の作業フォルダの close が記録を消す(要件2の1)" t_close_from_other_after_origin_pruned
run_test "記録を作った会話の作業フォルダが使えるとき、別の会話の作業フォルダの open と close は拒む(要件2の1)" t_other_rejects_live_origin
run_test "外の作業フォルダだけが消えたとき、別の会話の作業フォルダの close が片付ける(要件2の1)" t_close_from_other_cleans_missing
run_test "記録を作った会話の作業フォルダの .git が消えたとき、別の会話の作業フォルダの close は変更があれば拒み、無ければ外す(要件2の1)" t_close_from_other_origin_broken
run_test "外の作業フォルダの .git が消えてファイルが残るとき、別の会話の作業フォルダの close も拒む(要件2の1)" t_close_from_other_rejects_broken_with_files
run_test "ブランチを省いた status は、会話の作業フォルダの消えた記録を食い違いとして示し、使っている記録は出さない(要件2の1)" t_status_lists_origin_gone
run_test "takeover が、別の会話の作業フォルダから開いた外の作業フォルダを、コミットしていない変更ごといまの会話の作業フォルダの下に移し、記録を書き直す(要件1の1)" t_takeover_moves_from_other
run_test "open と takeover が履歴に1行ずつ足し、close が記録を消しても履歴を残す" t_history_kept
run_test "同じ会話の作業フォルダからの takeover は、何も変えずに場所を出す(要件1の1)" t_takeover_own_folder
run_test "takeover が、無くなった記録を書き直す(要件1の1)" t_takeover_rewrites_missing_record
run_test "外の作業フォルダが無いか使えないときの takeover は拒む(要件1の1)" t_takeover_rejects_unusable
run_test "移す先にフォルダがあるときの takeover は拒み、何も移さない(要件1の1)" t_takeover_rejects_existing_destination
run_test "takeover は、記録を書けないとき外の作業フォルダを元の場所に戻す(要件1の1)" t_takeover_record_write_failure_restores
run_test "takeover が、ブランチを取り出している会話の作業フォルダを同じコミットの detached HEAD にし、失敗したときはもとのブランチに戻す" t_takeover_detaches_branch
run_test "takeover が、会話の作業フォルダにコミットしていない変更があるとき、何も動かさずに拒む" t_takeover_rejects_uncommitted
run_test "takeover が、会話の作業フォルダに別のブランチの外の作業フォルダがあるとき、何も動かさずに拒む" t_takeover_rejects_second_outside
run_test "記録が読めず外の作業フォルダが使えるとき、status が食い違いを示し、close は変更があれば拒み、open が記録を書き直す(要件2の1)" t_unreadable_record_present
run_test "記録が無く外の作業フォルダが使えるとき、open が記録を書き直して場所を出す(要件1の1)" t_missing_record_open
run_test "記録が無く外の作業フォルダが使えるとき、close が外す(要件2の1)" t_missing_record_close
run_test "読めない記録だけが残るとき、status が記録の場所を示し、close が消す(要件2の1)" t_unreadable_record_without_worktree
run_test "欄の欠けた記録を、open と status と close が同じに読めない記録として扱う(要件2の1)" t_partial_record
run_test "記録の名前が重なるブランチの open と close と status は拒み、もとの記録を残す(要件2の1)" t_key_collision_keeps_other_record
run_test "open が記録を書けないとき、外の作業フォルダを外して会話の作業フォルダをもとのブランチに戻す(要件2の1)" t_open_record_write_failure_restores
run_test "会話の作業フォルダがブランチの上にいるとき、close は detached HEAD のままだと書かない(要件2の1)" t_close_message_on_branch
run_test "git の status や add などが外の作業フォルダで動き、会話の作業フォルダを変えない(要件1の1)" t_git_runs_in_outside
run_test "git の決めたもののほかのサブコマンドを拒む(要件1の1)" t_git_rejects_other_subcommands
run_test "git diff と log と show の出力をファイルに書く指定を拒む(要件2の1)" t_git_rejects_output_file
run_test "git fetch は origin だけから取り、ref の書き先の指定を拒む(要件2の1)" t_git_fetch_only_origin
run_test "git merge は origin/main と origin/<ブランチ> だけを受け付ける(要件1の1)" t_git_merge_only_origin
run_test "git merge の衝突を直して commit で終えられ、--abort で取り消せる(要件1の1)" t_git_merge_conflict_then_commit
run_test "commit が外の作業フォルダのブランチにコミットし、push が origin のブランチに届く(要件1の1)" t_commit_and_push
run_test "push が強制の push をしない(要件1の1)" t_push_never_forces
run_test "合う記録が無ければ push せず、check-push の理由を出す(要件5の1)" t_push_stops_without_record
run_test "合う記録があれば push する(要件5の1)" t_push_with_record
run_test "commit と push が、外の作業フォルダのブランチが main のときとブランチを取り出していないときに拒む(要件1の1)" t_commit_push_reject_main
run_test "commit が -F とメッセージのファイルのほかの形を拒む(要件1の1)" t_commit_rejects_other_forms
run_test "run が cwd を外の作業フォルダにしてスクリプトを動かし、終了コードをそのまま返す(要件1の2)" t_run_uses_outside_folder
run_test "run が外の作業フォルダの外のパスを拒む(要件1の2)" t_run_rejects_outside
run_test "run が外の作業フォルダの外を指すシンボリックリンクを拒む(要件1の2)" t_run_rejects_symlink_outside
run_test "shellcheck が外の作業フォルダで動く(要件1の2)" t_shellcheck_runs_in_outside
run_test "container が偽の docker に、外の作業フォルダを :ro でつなぐ引数と、渡した -e と --platform を渡す(要件1の2)" t_container_args
run_test "container が -v などのほかの指定を拒む(要件1の2)" t_container_rejects_other_options
run_test "外の作業フォルダが無いか使えないとき、どのサブコマンドも会話の作業フォルダを操作せずに拒む(要件2の1)" t_subcommands_need_usable_outside
run_test "外の作業フォルダが2つあるとき、サブコマンドが拒んで両方のブランチを示す(要件1の1)" t_subcommands_reject_two_outsides
run_test "open がブランチでない名前を拒み、origin にだけあるブランチは取り出す(要件1の1)" t_open_rejects_non_branch

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
