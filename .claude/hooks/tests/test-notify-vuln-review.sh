#!/usr/bin/env bash
# =====================================================================
# 審査を待つ PR を会話の始めに知らせるフック(notify-vuln-review.sh)の自動テスト
#
# 実行: bash .claude/hooks/tests/test-notify-vuln-review.sh
# 前提: bash・git・ssh-keygen・perl(JSON::PP)
# 一時のリポジトリの origin の main に、所有者の PC と開発者の PC を書いた一覧を入れておく。
# PC の審査のフォルダは KP_VULN_REVIEW_HOME で一時のフォルダにする。
# gh は、$WORK/gh/pr-list に書いた答えを返す偽のプログラムに置き換えるので、ネットワークを使わない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
HOOK="$ROOT/.claude/hooks/notify-vuln-review.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
CASE_HOOK=show_case
export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# 偽の gh。gh pr list … に $WORK/gh/pr-list の中身を答え、引数を $WORK/gh/calls に足す。
# $WORK/gh/fail があれば失敗する
mkdir -p "$WORK/bin" "$WORK/gh"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-} ${2:-}" = "pr list" ]; then
    printf '%s\n' "$*" >>"$GH_DATA/calls"
    [ ! -f "$GH_DATA/fail" ] || exit 1
    cat "$GH_DATA/pr-list"
    exit 0
fi
echo "偽の gh: 答えを用意していない呼び出し: $*" >&2
exit 1
EOF
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"
export GH_DATA="$WORK/gh"

NAMESPACE=keirekipro-vuln-review
OWNER_HOME="$WORK/owner"
DEV_HOME="$WORK/developer"
STRANGER_HOME="$WORK/stranger"
for home in "$OWNER_HOME" "$DEV_HOME" "$STRANGER_HOME"; do
    mkdir -p "$home" && (cd "$home" && ssh-keygen -q -t ed25519 -N '' -C '' -f key </dev/null >/dev/null) || exit 1
done

# origin の main に、所有者の PC と開発者の PC を書いた一覧を入れる
(cd "$WORK" && git init -q --bare -b main origin.git && git clone -q origin.git work 2>/dev/null) || exit 1
(
    cd "$WORK/work" &&
        git config user.name test && git config user.email test@example.invalid &&
        git config commit.gpgsign false && git config core.autocrlf false &&
        mkdir -p .github/vuln-review &&
        {
            echo "owner-main-pc namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$OWNER_HOME/key.pub")"
            echo "developer-sub-pc namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$DEV_HOME/key.pub")"
        } >.github/vuln-review/allowed_signers &&
        git add . && git commit -q -m main && git push -q origin main 2>/dev/null && git fetch -q origin
) || exit 1

# 使い方: pr <番号> <仕組みが作ったなら true> <外の人のリポジトリなら true> <ブランチ> <ラベルの名前をつないだ文字> <検査の JSON>
#   gh pr list --json number,author,isCrossRepository,headRefName,labels,statusCheckRollup の要素を1つ出す
pr() {
    perl -MJSON::PP -e '
        my ($n, $bot, $cross, $branch, $labels, $checks) = @ARGV;
        print JSON::PP->new->canonical->encode({
            number => $n + 0,
            author => { login => ($bot eq "true" ? "app/dependabot" : "someone"), is_bot => ($bot eq "true" ? JSON::PP::true : JSON::PP::false) },
            isCrossRepository => ($cross eq "true" ? JSON::PP::true : JSON::PP::false),
            headRefName => $branch,
            labels => [ map { +{ name => $_ } } grep { length } split /,/, $labels ],
            statusCheckRollup => JSON::PP->new->decode($checks),
        });
    ' "$@"
}
RED='[{"__typename":"CheckRun","name":"vuln-review","status":"COMPLETED","conclusion":"FAILURE"},{"__typename":"CheckRun","name":"ci","status":"COMPLETED","conclusion":"SUCCESS"}]'
GREEN='[{"__typename":"CheckRun","name":"vuln-review","status":"COMPLETED","conclusion":"SUCCESS"}]'
RUNNING='[{"__typename":"CheckRun","name":"vuln-review","status":"IN_PROGRESS","conclusion":""}]'
OTHER_RED='[{"__typename":"CheckRun","name":"ci","status":"COMPLETED","conclusion":"FAILURE"}]'
STATUS_RED='[{"__typename":"StatusContext","context":"vuln-review","state":"FAILURE"}]'

# 使い方: pr_list <要素の JSON> ...   偽の gh が答える PR の一覧を書く
pr_list() {
    local IFS=,
    printf '[%s]\n' "$*" >"$GH_DATA/pr-list"
}

# 使い方: run_hook <PC の審査のフォルダ> [GITHUB_ACTIONS の値]
#   SessionStart の入力をフックに渡す。標準出力を $WORK/out、標準エラーを $WORK/err に書き、終了コードを返す
run_hook() {
    rm -f "$GH_DATA/calls"
    perl -MJSON::PP -e '
        print JSON::PP->new->canonical->encode({
            session_id => "session-1", hook_event_name => "SessionStart", source => "startup", cwd => $ARGV[0] });
    ' "$WORK/work" | KP_VULN_REVIEW_HOME="$1" GITHUB_ACTIONS="${2:-false}" bash "$HOOK" >"$WORK/out" 2>"$WORK/err"
}
# 使い方: expect_silent <名前> <PC の審査のフォルダ> [GITHUB_ACTIONS の値]   何も出さずに終了コード0で終わることを確かめる
expect_silent() {
    local rc=0
    run_hook "$2" "${3:-false}" || rc=$?
    expect_eq "$1" "$rc [$(cat "$WORK/out")] [$(cat "$WORK/err")]" "0 [] []"
}
# Claude に渡す文(hookSpecificOutput の additionalContext)を出す
context() {
    perl -MJSON::PP -e '
        my $d = eval { JSON::PP->new->decode(do { local $/; <STDIN> }) } or exit 1;
        exit 1 unless ($d->{hookSpecificOutput}{hookEventName} // "") eq "SessionStart";
        print $d->{hookSpecificOutput}{additionalContext} // "";
    ' <"$WORK/out"
}
# 使い方: expect_numbers <名前> <PC の審査のフォルダ> <期待する番号の並び>
#   フックが終了コード0で終わり、Claude に渡す文の番号の行が期待どおりであることを確かめる
expect_numbers() {
    local rc=0 text
    run_hook "$2" || rc=$?
    text=$(context) || text="(JSON の形が違います: $(cat "$WORK/out"))"
    expect_eq "$1" "$rc $(printf '%s\n' "$text" | sed -n 's/^審査を待つ PR: //p')" "0 $3"
}

if want "仕組みが作った PR の vuln-review が赤なら、番号と、裏で審査を始める指示を渡す"; then
    pr_list "$(pr 11 true false dependabot/npm_and_yarn/a '' "$RED")" \
        "$(pr 12 true false auto/update-b '' "$GREEN")" \
        "$(pr 13 true false auto/update-c '' "$RUNNING")" \
        "$(pr 14 true false auto/update-d '' "$OTHER_RED")" \
        "$(pr 15 true false auto/update-e '' '[]')" \
        "$(pr 16 true false auto/update-f '' "$STATUS_RED")"
    expect_numbers "所有者の PC では、赤の PR の番号だけを渡す" "$OWNER_HOME" "#11 #16"
    context >"$WORK/context"
    if grep -qF "最初の返事で、これらの PR の番号を1文で知らせ" "$WORK/context"; then ok "番号を1文で知らせる指示を渡す"; else ng "番号を知らせる指示がありません: [$(cat "$WORK/context")]"; fi
    if grep -qF "返事を待たずに、vuln-review のスキルの「仕組みが作った PR を審査するとき」に従って" "$WORK/context"; then ok "返事を待たずにスキルの手順に従う指示を渡す"; else ng "スキルの手順に従う指示がありません: [$(cat "$WORK/context")]"; fi
    if grep -qF "会話の相手の依頼を先に進め、審査は裏で動かして" "$WORK/context"; then ok "審査を裏で動かす指示を渡す"; else ng "審査を裏で動かす指示がありません: [$(cat "$WORK/context")]"; fi
    expect_eq "gh で開いた PR の一覧を1回読む" "$(cat "$GH_DATA/calls")" \
        "pr list --state open --limit 100 --json number,author,isCrossRepository,headRefName,labels,statusCheckRollup"
    expect_numbers "開発者の PC でも渡す" "$DEV_HOME" "#11 #16"
    pr_list "$(pr 12 true false auto/update-b '' "$GREEN")"
    expect_silent "赤の PR が無ければ、何も出さない" "$OWNER_HOME"
    pr_list
    expect_silent "開いた PR が無ければ、何も出さない" "$OWNER_HOME"
    pr_list "$(pr 11 true false auto/update-a '' "$RED")"
    expect_silent "CI の中では何もしない" "$OWNER_HOME" true
    expect_eq "CI の中では GitHub を読まない" "$(cat "$GH_DATA/calls" 2>/dev/null)" ""
fi

if want "準備の無い PC と、一覧に無い PC と、GitHub を読めないときは、何も出さずに終了コード0で終わる"; then
    pr_list "$(pr 11 true false auto/update-a '' "$RED")"
    mkdir -p "$WORK/nosetup"
    expect_silent "準備の無い PC では何も出さない" "$WORK/nosetup"
    expect_eq "準備の無い PC では GitHub を読まない" "$(cat "$GH_DATA/calls" 2>/dev/null)" ""
    expect_silent "一覧に無い PC では何も出さない" "$STRANGER_HOME"
    expect_eq "一覧に無い PC では GitHub を読まない" "$(cat "$GH_DATA/calls" 2>/dev/null)" ""
    : >"$GH_DATA/fail"
    expect_silent "GitHub を読めないときは何も出さない" "$OWNER_HOME"
    rm -f "$GH_DATA/fail"
    printf 'not json\n' >"$GH_DATA/pr-list"
    expect_silent "GitHub の答えの形が違うときは何も出さない" "$OWNER_HOME"
    rc=0
    printf 'not json' | KP_VULN_REVIEW_HOME="$OWNER_HOME" GITHUB_ACTIONS=false bash "$HOOK" >"$WORK/out" 2>"$WORK/err" || rc=$?
    expect_eq "入力の JSON を読めないときは何も出さない" "$rc [$(cat "$WORK/out")] [$(cat "$WORK/err")]" "0 [] []"
    rc=0
    printf '{"hook_event_name":"SessionStart","cwd":"%s"}' "$WORK/nowhere" | KP_VULN_REVIEW_HOME="$OWNER_HOME" GITHUB_ACTIONS=false bash "$HOOK" >"$WORK/out" 2>"$WORK/err" || rc=$?
    expect_eq "作業の場所が git のリポジトリでないときは何も出さない" "$rc [$(cat "$WORK/out")] [$(cat "$WORK/err")]" "0 [] []"
fi

if want "Dependabot の PR を知らせ、人の PR と、外の人の PR と、canary の PR を知らせない"; then
    pr_list "$(pr 21 true false dependabot/npm_and_yarn/x '' "$RED")" \
        "$(pr 22 false false feat/human '' "$RED")" \
        "$(pr 23 true true dependabot/npm_and_yarn/y '' "$RED")" \
        "$(pr 24 true false canary/unreviewed-code '' "$RED")" \
        "$(pr 25 true false auto/update-z 'canary' "$RED")" \
        "$(pr 26 true false auto/update-w 'dependencies,automerge' "$RED")"
    expect_numbers "Dependabot の PR と、canary でないラベルの PR だけを知らせる" "$OWNER_HOME" "#21 #26"
fi

finish_tests
