#!/usr/bin/env bash
# =====================================================================
# run-ai.sh の自動テスト
#
# claude を、PATH の先頭に置いた偽の CLI に替える。偽の CLI は env -i で環境を消されて動くので、自分の場所から $WORK を求め、
# 受け取った引数・環境・標準入力・作業フォルダを $WORK/cap に写し、$WORK/reply の内容を出力して、$WORK/code の番号で終わる。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前(read edit status broken usage single)を入れると、その場合だけを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/run-ai.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
unset CLAUDE_CODE_OAUTH_TOKEN

WORK=$(cd "$WORK" && pwd)
mkdir -p "$WORK/bin" "$WORK/cap"
cat >"$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
here="$(cd "$(dirname "$0")/.." && pwd)"
printf '%s\n' "$@" >"$here/cap/args"
env | sed 's/=.*//' | grep -vxE 'PWD|SHLVL|_|OLDPWD' | sort | tr '\n' ' ' >"$here/cap/env"
pwd >"$here/cap/pwd"
cat >"$here/cap/stdin"
echo "SENTINEL stderr" >&2
cat "$here/reply"
exit "$(cat "$here/code")"
EOF
chmod +x "$WORK/bin/claude"
PATH="$WORK/bin:$PATH"

RT="$WORK/rt"
INSIDE="$RT/job/materials"
OUTSIDE="$WORK/target"
mkdir -p "$INSIDE" "$OUTSIDE"
echo "指示の文" >"$WORK/input.txt"

SUCCESS='{"type":"result","subtype":"success","is_error":false,"result":"SENTINEL 報告"}'

# 使い方: run_ai <mode> <作業フォルダ> <CLI の終了コード> <CLI の出力> [足す引数…]
run_ai() {
    local mode="$1" dir="$2"
    echo "$3" >"$WORK/code"
    printf '%s\n' "$4" >"$WORK/reply"
    shift 4
    find "$WORK/cap" -mindepth 1 -delete
    rm -f "$WORK/out.json"
    RC=0
    RUNNER_TEMP="$RT" GH_TOKEN=gh-token STATE_KEY=state-key CLAUDE_CODE_OAUTH_TOKEN="${KEY-fake-key}" bash "$SCRIPT" --mode "$mode" --dir "$dir" \
        --work "$RT/job" --input "$WORK/input.txt" --output "$WORK/out.json" --timeout 30m --max-turns 9 "$@" \
        >"$WORK/log" 2>&1 || RC=$?
}
field() { jq -c "$1" "$WORK/out.json" 2>/dev/null; }
args() { sed '$d' "$WORK/cap/args" | tr '\n' ' '; }
deny() { jq -c .permissions.deny "$RT/job/settings.json"; }

if want read; then
    run_ai read "$INSIDE" 0 '{"type":"assistant","message":{"model":"claude-opus-5-5","content":[{"type":"tool_use","name":"Read","input":{"file_path":"/m/a.diff"}},{"type":"tool_use","name":"Grep","input":{"path":"/m"}}]}}
{"type":"assistant","message":{"model":"<synthetic>","content":[{"type":"tool_use","name":"Read","input":{"file_path":"b.diff","offset":3,"limit":20}}]}}
'"$SUCCESS" --model opus
    expect_eq "read: 読む道具だけを許し、モデルを渡す" "$(args)" \
        "-p --model opus --output-format stream-json --verbose --tools Read,Grep,Glob --strict-mcp-config --max-turns 9 --setting-sources user --settings "
    expect_eq "read: コマンドの実行と書き換えと、AI の設定のフォルダの読み取りを断る" "$(deny)" \
        "[\"Bash\",\"Edit\",\"Write\",\"WebFetch\",\"WebSearch\",\"Read(//proc/**)\",\"Read(//sys/**)\",\"Read(/$RT/job/home/**)\",\"Read(/$RT/job/config/**)\"]"
    expect_eq "read: 作業フォルダの外の読み書きを断り、フックを動かさない" \
        "$(jq -c '[.disableAllHooks, .permissions.blockReadsOutsideWorkingDirectories, .permissions.blockWritesOutsideWorkingDirectories]' "$RT/job/settings.json")" "[true,true,true]"
    expect_eq "鍵と PATH と HOME と設定のフォルダのほかの環境変数を渡さない" "$(cat "$WORK/cap/env")" "CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CONFIG_DIR HOME PATH "
    expect_eq "作業フォルダで動かし、指示の文を標準入力に渡す" "$(cat "$WORK/cap/pwd" "$WORK/cap/stdin")" "$INSIDE
指示の文"
    expect_eq "結果に、状態と返答を書く" "$RC $(field '[.status, .text]')" '0 ["ok","SENTINEL 報告"]'
    expect_eq "結果に、応答したモデルを書く" "$(field .models)" '["claude-opus-5-5"]'
    expect_eq "結果に、ファイルを読んだ記録だけを書く" "$(field .reads)" \
        '[{"limit":null,"offset":null,"path":"/m/a.diff"},{"limit":20,"offset":3,"path":"b.diff"}]'
    expect_eq "会話と返答をログに出さない" "$(cat "$WORK/log")" ""
    expect_eq "CLI の出力のファイルを残さない" "$(ls "$RT/job")" "config
home
materials
settings.json"
fi

if want edit; then
    run_ai edit "$OUTSIDE" 0 "$SUCCESS"
    expect_eq "edit: 読む道具と書き換える道具を許す" "$(args)" \
        "-p --output-format json --tools Read,Edit,Write,Glob,Grep --strict-mcp-config --permission-mode acceptEdits --max-turns 9 --setting-sources user --settings "
    expect_eq "edit: 作業フォルダが RUNNER_TEMP の外にあれば、RUNNER_TEMP の全体の読み取りを断る" "$(deny)" \
        "[\"Bash\",\"WebFetch\",\"WebSearch\",\"Read(//proc/**)\",\"Read(//sys/**)\",\"Read(/$RT/**)\"]"
    expect_eq "edit: 結果に状態を書く" "$RC $(field .status)" '0 "ok"'
fi

if want status; then
    # 使い方: status_case <期待する状態> <CLI の終了コード> <CLI の出力>
    status_case() {
        for mode in read edit; do
            run_ai "$mode" "$INSIDE" "$2" "$3"
            expect_eq "$mode: $1 になる(終了コード $2、出力 ${3:0:60})" "$RC $(field .status)" "0 \"$1\""
            expect_eq "$mode: $1 でも、会話と返答をログに出さない" "$(cat "$WORK/log")" ""
        done
    }
    status_case auth-failed 1 '{"type":"result","subtype":"success","is_error":true,"result":"Failed to authenticate. API Error: 401"}'
    status_case auth-failed 1 '{"type":"result","subtype":"success","is_error":true,"api_error_status":401,"result":"x"}'
    status_case usage-limit 1 '{"type":"result","subtype":"success","is_error":true,"result":"You'"'"'ve hit your session limit"}'
    status_case usage-limit 1 '{"type":"result","subtype":"success","is_error":true,"api_error_status":429,"result":"x"}'
    status_case max-turns 1 '{"type":"result","subtype":"error_max_turns","is_error":true}'
    status_case error 1 '{"type":"result","subtype":"error_during_execution","is_error":true}'
    status_case error 0 '{"type":"result","subtype":"success","is_error":true,"result":"x"}'
    status_case unreadable 0 'not a json {'
    status_case unreadable 0 ''
    status_case timeout 124 ''
    status_case timeout 137 "$SUCCESS"
    expect_eq "打ち切ったときも、出力された返答を残す" "$(field .text)" '"SENTINEL 報告"'
    run_ai edit "$OUTSIDE" 0 "$SUCCESS
$SUCCESS"
    expect_eq "edit: 結果が2つあれば unreadable になる" "$(field .status)" '"unreadable"'
fi

if want broken; then
    KEY='' run_ai read "$INSIDE" 0 "$SUCCESS"
    expect_eq "鍵が空なら no-key になる" "$RC $(field .status)" '0 "no-key"'
    if [ -e "$WORK/cap/args" ]; then ng "鍵が空なら CLI を呼ばない"; else ok "鍵が空なら CLI を呼ばない"; fi
    echo "::error::署名が違います" >"$RT/verified-claude-failed"
    run_ai read "$INSIDE" 0 "$SUCCESS"
    rm "$RT/verified-claude-failed"
    expect_eq "CLI の署名を確かめられなければ no-cli になる" "$RC $(field '[.status, .detail]')" \
        '0 ["no-cli","Claude の CLI を入れられませんでした: 署名が違います"]'
    if [ -e "$WORK/cap/args" ]; then ng "署名を確かめられない CLI を呼ばない"; else ok "署名を確かめられない CLI を呼ばない"; fi
    mv "$WORK/bin/claude" "$WORK/claude.away"
    run_ai read "$INSIDE" 0 "$SUCCESS"
    mv "$WORK/claude.away" "$WORK/bin/claude"
    expect_eq "CLI が無ければ no-cli になる" "$RC $(field '[.status, .detail]')" '0 ["no-cli","Claude の CLI が PATH にありません"]'
fi

if want usage; then
    run_ai write "$INSIDE" 0 "$SUCCESS"
    expect_eq "知らない --mode" "$RC" 2
    run_ai read "$WORK/none" 0 "$SUCCESS"
    expect_eq "作業フォルダが無い" "$RC" 2
    run_ai read "$INSIDE" 0 "$SUCCESS" --max-turns many
    expect_eq "--max-turns が数でない" "$RC" 2
    run_ai read "$INSIDE" 0 "$SUCCESS" --tools Bash
    expect_eq "知らない引数" "$RC" 2
    run_ai read "$INSIDE" 0 "$SUCCESS" --model
    expect_eq "値の無い引数" "$RC" 2
    if [ -e "$WORK/cap/args" ]; then ng "引数の誤りでは CLI を呼ばない"; else ok "引数の誤りでは CLI を呼ばない"; fi
fi

if want single; then
    # AI の CLI を起動するコマンドがほかのスクリプトかワークフローに書かれると、AI を切り替えるときに変更が漏れる
    root="$(cd "$TESTS_DIR/../../.." && pwd)"
    found=$(cd "$root" && grep -rlE -e '--strict-mcp-config|claude +(-p|--print)( |$)|command -v claude' .github .claude/scripts \
        --include='*.sh' --include='*.pl' --include='*.mjs' --include='*.yaml' --include='*.yml' | grep -v '/tests/')
    expect_eq "AI の CLI を起動するコマンドは run-ai.sh だけにある" "$found" ".github/scripts/run-ai.sh"
fi

finish_tests
