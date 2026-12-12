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

KNOWN_CASES="t_open_detaches_and_creates t_open_twice_same t_open_rejects_uncommitted t_open_failure_restores t_open_other_branch t_status_shows_record_and_changes t_status_shows_mismatch t_close_removes t_close_rejects_uncommitted t_close_cleans_mismatch t_open_rejects_missing_folder t_status_shows_missing_folder t_close_cleans_missing_folder t_open_rejects_broken_folder t_status_shows_broken_folder t_close_cleans_broken_empty_folder t_close_rejects_broken_folder_with_files t_close_from_other_after_origin_gone t_close_from_other_after_origin_pruned t_other_rejects_live_origin t_close_from_other_cleans_missing t_close_from_other_origin_broken t_close_from_other_rejects_broken_with_files t_status_lists_origin_gone t_unreadable_record_present t_missing_record_open t_missing_record_close t_unreadable_record_without_worktree t_partial_record t_key_collision_keeps_other_record t_open_record_write_failure_restores t_close_message_on_branch"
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
run_test "記録が読めず外の作業フォルダが使えるとき、status が食い違いを示し、close は変更があれば拒み、open が記録を書き直す(要件2の1)" t_unreadable_record_present
run_test "記録が無く外の作業フォルダが使えるとき、open が記録を書き直して場所を出す(要件1の1)" t_missing_record_open
run_test "記録が無く外の作業フォルダが使えるとき、close が外す(要件2の1)" t_missing_record_close
run_test "読めない記録だけが残るとき、status が記録の場所を示し、close が消す(要件2の1)" t_unreadable_record_without_worktree
run_test "欄の欠けた記録を、open と status と close が同じに読めない記録として扱う(要件2の1)" t_partial_record
run_test "記録の名前が重なるブランチの open と close と status は拒み、もとの記録を残す(要件2の1)" t_key_collision_keeps_other_record
run_test "open が記録を書けないとき、外の作業フォルダを外して会話の作業フォルダをもとのブランチに戻す(要件2の1)" t_open_record_write_failure_restores
run_test "会話の作業フォルダがブランチの上にいるとき、close は detached HEAD のままだと書かない(要件2の1)" t_close_message_on_branch

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
