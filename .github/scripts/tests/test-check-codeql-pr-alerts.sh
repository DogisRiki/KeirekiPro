#!/usr/bin/env bash
# =====================================================================
# check-codeql-pr-alerts.sh の自動テスト(codeql.yaml の codeql-complete から実行)
#
# gh をスタブにし、終了コードと標準出力を確かめる。
#   0 = マージを止める警告が0件 / 1 = 1件以上 / 2 = 判定不能
#
# gh のスタブは、本物の API の形の警告の一覧の JSON に、スクリプトが渡す --jq の式を
# 本物の jq で当てて返す。整形済みの値を返すスタブにすると、応答の読み方を壊しても
# 緑のままになるためである。--paginate のときに2ページに分けて返す場合も持つ。
# 所有者は、本物の .github/CODEOWNERS から読ませる(今は DogisRiki)。
#
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 実行には jq が要る(Linux のコンテナか CI で流す)。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-codeql-pr-alerts.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
STUB_LISTS='main ref=refs/heads/main
pr ref=refs/pull/*/merge'
# shellcheck source=.github/scripts/tests/lib-test-codeql-alerts.sh
. "$(dirname "$0")/lib-test-codeql-alerts.sh"

PR=42

# 本物の API の形の警告を1件作る。
# 引数: 番号 state dismissed_by の login(空なら null) most_recent_instance.state 重さ(空なら項目なし)
alert() {
    local by="null" sev=""
    [ -n "$3" ] && by="{\"login\":\"$3\",\"type\":\"User\"}"
    [ -n "$5" ] && sev=",\"security_severity_level\":\"$5\""
    printf '{"number":%s,"state":"%s","dismissed_by":%s,"dismissed_reason":null,"rule":{"id":"go/secret-rule-%s","name":"secret-rule-name","description":"secret-description","severity":"error"%s},"tool":{"name":"CodeQL"},"most_recent_instance":{"ref":"refs/heads/x","state":"%s","location":{"path":"backend/internal/secret/secret_path.go","start_line":77},"message":{"text":"secret-message"}}}' \
        "$1" "$2" "$by" "$1" "$sev" "$4"
}

set_main() { printf '[%s]' "$1" >"$STUB_DIR/main.json"; }
set_pr() { printf '[%s]' "$1" >"$STUB_DIR/pr.json"; }
set_pr_page2() { printf '[%s]' "$1" >"$STUB_DIR/pr.page2.json"; }

run() {
    bash "$SCRIPT" "$PR" >"$WORK/out" 2>"$WORK/err.log"
    RC=$?
}

# どの場合でも、標準出力には「<番号> <重さ>」の行のほかを出さず、
# 標準出力と標準エラーに警告の場所と中身を出さない
check_no_leak() {
    if grep -qvE '^[0-9]+ (critical|high|medium)$' "$WORK/out"; then
        fail "$1: 標準出力に警告の番号と重さのほかの文字列が出た"
        sed 's/^/    stdout: /' "$WORK/out"
    fi
    if grep -q 'secret' "$WORK/out" "$WORK/err.log"; then
        fail "$1: 警告の場所か中身が出た"
    fi
}

check_out() {
    local actual
    actual=$(cat "$WORK/out")
    if [ "$actual" = "$1" ]; then
        echo "PASS: $2"
    else
        fail "$2"
        echo "    期待: $1"
        echo "    実際: $actual"
    fi
}

if want introduced; then
    set_pr "$(alert 3 open "" open critical),$(alert 1 open "" open high),$(alert 2 open "" open medium)"
    check 1 "PR が持ち込んだ critical と high と medium の開いた警告で終了コード1になり、番号と重さだけを出す: 終了コード1で終わる"
    check_out "1 high
2 medium
3 critical" "PR が持ち込んだ critical と high と medium の開いた警告で終了コード1になり、番号と重さだけを出す: 3件の番号と重さを番号の順に出す"
fi

if want main-existing; then
    set_main "$(alert 5 open "" open high)"
    set_pr "$(alert 5 open "" open high)"
    check 0 "main の一覧で fixed でない警告と同じ番号の警告では終了コード0になる"

    set_main "$(alert 5 open "" fixed high)"
    check 1 "main の一覧で fixed の警告と同じ番号の警告は、PR が持ち込んだ警告として終了コード1になる"
    check_out "5 high" "main で fixed の警告は、PR が持ち込んだ警告として番号と重さを出す"
fi

if want low-only; then
    set_pr "$(alert 7 open "" open low),$(alert 8 open "" open "")"
    check 0 "low と重さの無い警告だけでは終了コード0になる"
fi

if want owner-dismissed; then
    set_pr "$(alert 9 dismissed DogisRiki open high)"
    check 0 "所有者が却下した警告は、most_recent_instance.state が open のままでも数えない"
fi

if want other-dismissed; then
    set_pr "$(alert 11 dismissed DogisRiki-bot dismissed high),$(alert 12 dismissed "github-actions[bot]" dismissed medium),$(alert 13 dismissed "" dismissed critical)"
    check 1 "Claude のアカウントと github-actions[bot] と却下した人の無い却下を数える: 終了コード1で終わる"
    check_out "11 high
12 medium
13 critical" "Claude のアカウントと github-actions[bot] と却下した人の無い却下を数える: 3件の番号と重さを出す"
fi

if want api-failure; then
    set_pr "$(alert 1 open "" open high)"
    STUB_FAIL="pr"
    check 2 "API が失敗すると終了コード2で終わる: PR の一覧"
    STUB_FAIL="main"
    check 2 "API が失敗すると終了コード2で終わる: main の一覧"
    STUB_FAIL=""
fi

if want paginate; then
    set_pr "$(alert 1 open "" open low)"
    set_pr_page2 "$(alert 21 open "" open high)"
    check 1 "2ページにまたがる警告を数え漏らさない: 2ページ目の警告で終了コード1になる"
    check_out "21 high" "2ページにまたがる警告を数え漏らさない: 2ページ目の警告の番号と重さを出す"
    # スタブは --paginate の有無によらず2ページを返すため、全部のページを読む指定は呼び出しの記録で確かめる
    check_calls "--paginate repos/owner/repo/code-scanning/alerts?tool_name=CodeQL&per_page=100&ref=refs/pull/42/merge" "2ページにまたがる警告を数え漏らさない: PR の一覧を CodeQL の警告に絞って、全部のページを読む"
    check_calls "--paginate repos/owner/repo/code-scanning/alerts?tool_name=CodeQL&per_page=100&ref=refs/heads/main" "2ページにまたがる警告を数え漏らさない: main の一覧を CodeQL の警告に絞って、全部のページを読む"
fi

finish_tests
