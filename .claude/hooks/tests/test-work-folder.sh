#!/bin/bash
# =====================================================================
# work-folder.sh(会話の作業フォルダと、そこから開いた外の作業フォルダを決める部品)のテスト
#
# 実行: bash .claude/hooks/tests/test-work-folder.sh
# 場合を選んで流す: KP_TEST_CASE='t_prints_own_folder' bash .claude/hooks/tests/test-work-folder.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
# 場合ごとに、一時的なフォルダに本体のフォルダと worktree を作る。このリポジトリの記録と作業ツリーには触れない。
# 前提: bash 3.2 以上と perl(JSON::PP)と git 2.38 以上
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
LIB="$ROOT/.claude/hooks/work-folder.sh"
GW="$ROOT/.claude/scripts/gate-work/gate-work.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git が返すパス(Windows では C:/...)と同じ形で比べられるようにする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

pass=0
fail=0

die() {
    printf '%s\n' "$*"
    exit 1
}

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

# 本体のフォルダと、会話の作業フォルダの worktree を作る。決める変数: CONV(会話の作業フォルダ) REC(記録のフォルダ)
setup() { # <場合のフォルダの名前>
    local base="$WORK/$1"
    mkdir -p "$base"
    git init -q "$base/main"
    git -C "$base/main" checkout -q -B main
    printf '.claude/worktrees/\n' >"$base/main/.gitignore"
    git -C "$base/main" add -A
    git -C "$base/main" commit -q -m seed
    git -C "$base/main" worktree add -q "$base/会話" -b feat/x
    CONV=$(git -C "$base/会話" rev-parse --show-toplevel)
    REC="$(git -C "$CONV" rev-parse --path-format=absolute --git-common-dir)/keirekipro-gate-work"
}

# worktree を作って記録を書く
add_outside() { # <ブランチ> <origin_folder> <作った時刻>
    local key="${1//\//-}" folder
    folder="$2/.claude/worktrees/gate-work-$key"
    git -C "$CONV" worktree add -q "$folder" -b "$1"
    mkdir -p "$REC"
    printf '{"branch":"%s","folder":"%s","origin_folder":"%s","created_at":"%s"}\n' "$1" "$folder" "$2" "$3" >"$REC/$key.json"
}

# 部品を読み込んだシェルで関数を呼び、出たものを OUT に入れる
call() { # <会話の作業フォルダ>
    # shellcheck source=.claude/hooks/work-folder.sh
    OUT=$(. "$LIB" && kp_gate_work_folder "$1") || die "部品を読み込めないか、関数が失敗した: $OUT"
}

expect() { # <期待する出力> <説明>
    [ "$OUT" = "$1" ] || die "$2: 期待 '$1' / 実際 '$OUT'"
}

# 部品を読み込んだシェルで kp_toplevel_of を呼び、出たものを OUT、終了コードを RC に入れる
top_of() { # <ディレクトリ>...
    # shellcheck source=.claude/hooks/work-folder.sh
    OUT=$(. "$LIB" && kp_toplevel_of "$@")
    RC=$?
}

t_toplevel_of() {
    setup top
    local main
    main=$(git -C "$WORK/top/main" rev-parse --show-toplevel)
    mkdir -p "$CONV/sub/dir" "$WORK/top/outside"
    top_of "$CONV/sub/dir"
    [ "$RC" = 0 ] || die "下のディレクトリを渡したのに終了コードが0でない: $RC"
    expect "$CONV" "下のディレクトリを渡した"
    top_of "${CONV//\//\\}\\sub"
    expect "$CONV" "\\ 区切りで渡した"
    top_of "" "$WORK/top/no-such-dir" "$WORK/top/outside" "$main" "$CONV"
    [ "$RC" = 0 ] || die "決まる引数があるのに終了コードが0でない: $RC"
    expect "$main" "決まらない引数のあとに、決まる引数が2つある"
    top_of "$CONV" "$main"
    expect "$CONV" "決まる引数が2つある"
    top_of "" "$WORK/top/no-such-dir" "$WORK/top/outside"
    [ "$RC" = 1 ] || die "どの引数からも決まらないのに終了コードが1でない: $RC"
    expect "" "どの引数からも決まらない"
    top_of
    [ "$RC" = 1 ] || die "引数が無いのに終了コードが1でない: $RC"
    expect "" "引数が無い"
}

t_prints_own_folder() {
    # gate-work.sh が書いた本物の記録で確かめる
    setup own
    local want
    want=$(cd "$CONV" && bash "$GW" open) || die "gate-work.sh open が失敗した"
    [ "$want" = "$CONV/.claude/worktrees/gate-work-feat-x" ] || die "外の作業フォルダの場所が見込みと違う: $want"
    call "$CONV"
    expect "$want" "記録の origin_folder が会話の作業フォルダと同じ"
    call "${CONV//\//\\}"
    expect "$want" "\\ 区切りで渡した会話の作業フォルダ"
}

t_ignores_other_conversation() {
    setup other
    local conv2
    git -C "$CONV" worktree add -q "$WORK/other/conv2" -b feat/y
    conv2=$(git -C "$WORK/other/conv2" rev-parse --show-toplevel)
    add_outside feat/z "$conv2" 2026-12-01T00:00:00Z
    call "$CONV"
    expect "" "ほかの会話の作業フォルダの記録だけがある"
    call "$conv2"
    expect "$conv2/.claude/worktrees/gate-work-feat-z" "その記録の会話の作業フォルダ"
}

t_nothing_without_record() {
    setup none
    call "$CONV"
    expect "" "記録のフォルダが無い"
    mkdir -p "$REC"
    echo '{"branch": "feat/z"' >"$REC/feat-z.json"
    printf '{"branch":"feat/w","origin_folder":"%s"}\n' "$CONV" >"$REC/feat-w.json"
    call "$CONV"
    expect "" "JSON として読めない記録と、folder の無い記録だけがある"
    call "$WORK"
    expect "" "git のリポジトリの外"
}

t_ignores_unusable_folder() {
    setup gone
    add_outside feat/z "$CONV" 2026-12-01T00:00:00Z
    call "$CONV"
    expect "$CONV/.claude/worktrees/gate-work-feat-z" "外の作業フォルダが使える"
    # .git が無いフォルダで git を動かすと、git は上のフォルダをたどって会話の作業フォルダを返す
    rm -f "$CONV/.claude/worktrees/gate-work-feat-z/.git"
    call "$CONV"
    expect "" "外の作業フォルダの .git が消えた"
    rm -rf "$CONV/.claude/worktrees/gate-work-feat-z"
    call "$CONV"
    expect "" "外の作業フォルダのフォルダが消えた"
}

t_newest_of_two() {
    setup two
    add_outside feat/a "$CONV" 2026-12-01T00:00:00Z
    add_outside feat/b "$CONV" 2026-12-03T00:00:00Z
    add_outside feat/c "$CONV" 2026-12-02T00:00:00Z
    call "$CONV"
    expect "$CONV/.claude/worktrees/gate-work-feat-b" "記録が複数ある"
}

t_case_of_path() {
    setup Case
    add_outside feat/z "$CONV" 2026-12-01T00:00:00Z
    local lower="${CONV%/Case/*}/case/${CONV##*/Case/}" want="$CONV/.claude/worktrees/gate-work-feat-z"
    # 大文字と小文字を区別するファイルシステムでも流せるように、渡すパスではなく記録の origin_folder を小文字に変える
    printf '{"branch":"feat/z","folder":"%s","origin_folder":"%s","created_at":"2026-12-01T00:00:00Z"}\n' "$want" "$lower" >"$REC/feat-z.json"
    git -C "$CONV" config core.ignorecase true
    call "$CONV"
    expect "$want" "core.ignorecase が真"
    git -C "$CONV" config core.ignorecase false
    call "$CONV"
    expect "" "core.ignorecase が偽"
}

for want in ${KP_TEST_CASE:-}; do
    case "$want" in
        t_*) declare -F "$want" >/dev/null && continue ;;
    esac
    echo "どの場合にも合わない名前: $want" >&2
    exit 2
done

run_test "渡したディレクトリを左から順に調べ、最初に決まった git の最上位を出す。どれからも決まらなければ終了コード1" t_toplevel_of
run_test "記録の origin_folder が会話の作業フォルダと同じで folder があるときだけ、外の作業フォルダの絶対のパスを1行出す" t_prints_own_folder
run_test "ほかの会話の作業フォルダの記録は出さない" t_ignores_other_conversation
run_test "記録が無いか読めなければ何も出さない" t_nothing_without_record
run_test "外の作業フォルダが worktree として使えなければ何も出さない" t_ignores_unusable_folder
run_test "記録が複数あるときは、作った時刻の新しい1つだけを出す" t_newest_of_two
run_test "core.ignorecase が真のときだけ、大文字と小文字の違う書き方を同じ場所とする" t_case_of_path

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
