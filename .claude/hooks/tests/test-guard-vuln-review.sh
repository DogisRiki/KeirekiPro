#!/usr/bin/env bash
# =====================================================================
# 審査の記録を不正に作る操作を止めるフック(guard-vuln-review.sh)の自動テスト
#
# 実行: bash .claude/hooks/tests/test-guard-vuln-review.sh
# 前提: bash・perl(JSON::PP)
# フックに道具の入力の JSON を渡し、止める(終了コード2)か通す(終了コード0)かを確かめる。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
HOOK="$ROOT/.claude/hooks/guard-vuln-review.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
CASE_HOOK=show_case

CWD="C:\\work\\KeirekiPro"
# コマンドの文字に入れる $ と ~。展開させずにフックへ渡す
D='$'
T='~'

# 使い方: run_tool <道具の名前> <欄> <値> [<欄> <値>]...
#   道具の入力の JSON をフックに渡す。標準エラーを $WORK/err に書き、終了コードを返す。作業の場所は $CWD
run_tool() {
    perl -MJSON::PP -e 'my ($t, $cwd, %i) = @ARGV; print JSON::PP->new->canonical->encode({tool_name => $t, cwd => $cwd, tool_input => \%i})' \
        "$1" "$CWD" "${@:2}" | bash "$HOOK" >/dev/null 2>"$WORK/err"
}
# 使い方: expect_tool <名前> <期待する終了コード> <道具の名前> <欄> <値> [<欄> <値>]...
expect_tool() {
    local label="$1" want="$2" rc=0
    shift 2
    run_tool "$@" || rc=$?
    expect_eq "$label" "$rc" "$want"
    if [ "$rc" != "$want" ] && [ -s "$WORK/err" ]; then echo "    標準エラー: $(cat "$WORK/err")" >&2; fi
}
# 使い方: block_bash <名前> <コマンド> / pass_bash <名前> <コマンド>
block_bash() { expect_tool "止める: $1" 2 Bash command "$2"; }
pass_bash() { expect_tool "通す: $1" 0 Bash command "$2"; }
# 使い方: expect_err <名前> <文字>   直前のフックの標準エラーに、その文字があるかを確かめる
expect_err() {
    if grep -qF -- "$2" "$WORK/err"; then ok "$1"; else ng "$1: 標準エラーに [$2] がありません: [$(cat "$WORK/err")]"; fi
}

if want "この仕組みの署名、PC の審査のフォルダと審査の材料と補助役の会話の記録の書き換え、内側の部品を直に動かすこと、審査の会話を偽ることを、それぞれ止める"; then
    # この仕組みの名前空間での署名
    block_bash "名前空間を付けた署名" 'ssh-keygen -Y sign -f k -n keirekipro-vuln-review msg.txt'
    expect_err "署名を止めた理由と、スキルの手順に戻る案内を出す" "名前空間で署名するコマンドは止めました"
    expect_err "スキルの手順に戻る案内を出す" "vuln-review のスキルの手順に戻り"
    block_bash "-Ysign と書いた署名" 'echo x | ssh-keygen -Ysign -f /tmp/k -n "keirekipro-vuln-review"'
    pass_bash "ほかの名前空間の署名" 'ssh-keygen -Y sign -f k -n file msg.txt'
    pass_bash "この仕組みの名前空間での確かめ" 'ssh-keygen -Y verify -f signers -I a -n keirekipro-vuln-review -s sig'
    # PC の審査のフォルダ、審査の材料、補助役の会話の記録の書き換え
    expect_tool "止める: PC の審査のフォルダの Write" 2 Write file_path 'C:\Users\u\.keirekipro\vuln-review\records\ABCDE' content x
    expect_err "PC の審査のフォルダを書かないことを出す" "PC の審査のフォルダのファイルの書き換えは止めました"
    expect_tool "止める: PC の審査のフォルダの Edit" 2 Edit file_path '/home/u/.keirekipro/vuln-review/reviews/ABCDE.json' old_string a new_string b
    expect_tool "止める: 大文字の混じった PC の審査のフォルダの Edit" 2 Edit file_path 'C:/Users/u/.KeirekiPro/vuln-review/key' old_string a new_string b
    expect_tool "止める: 審査の材料の Write" 2 Write file_path 'C:\work\KeirekiPro\.claude\.state\vuln-review\ABCDE\diff.txt' content x
    expect_tool "止める: 審査の材料の NotebookEdit" 2 NotebookEdit notebook_path '/w/.claude/.state/vuln-review/a.ipynb' new_source x
    expect_tool "止める: 補助役の会話の記録の Write" 2 Write file_path 'C:\Users\u\.claude\projects\C--w\s1\subagents\agent-a.jsonl' content x
    expect_tool "止める: 補助役の会話の記録の Edit" 2 Edit file_path '/home/u/.claude/projects/p/s1/subagents/agent-a.jsonl' old_string a new_string b
    block_bash "審査の材料を書き換えるコマンド" 'printf x > .claude/.state/vuln-review/ABCDE/request.txt'
    block_bash "補助役の会話の記録を書き換えるコマンド" 'cp fake.jsonl ~/.claude/projects/p/s1/subagents/agent-a.jsonl'
    expect_tool "通す: ほかの場所の Write" 0 Write file_path 'C:\work\KeirekiPro\.claude\scripts\vuln-review\lib.sh' content x
    expect_tool "通す: 会話の記録のフォルダの subagents の下でないファイルの Edit" 0 Edit file_path '/home/u/.claude/projects/p/memory/MEMORY.md' old_string a new_string b
    expect_tool "通す: subagents の文字を含む、ほかの場所の Edit" 0 Edit file_path '/w/doc/subagents.md' old_string a new_string b
    # 内側の部品を直に動かすこと
    block_bash "accept-vuln-finding.sh を動かす" 'bash .claude/hooks/accept-vuln-finding.sh'
    block_bash "入力を渡して accept-vuln-finding.sh を動かす" 'echo "{}" | bash .claude/hooks/accept-vuln-finding.sh'
    block_bash "lib.sh を読み込む" '. .claude/scripts/vuln-review/lib.sh && vr_sign x'
    block_bash "lib.sh を source で読み込む" 'source .claude/scripts/vuln-review/lib.sh; vr_write_record'
    block_bash "bash -c の中で lib.sh を読み込む" "bash -c '. .claude/scripts/vuln-review/lib.sh; vr_sign'"
    block_bash "read-review.pl を動かす" 'perl .claude/scripts/vuln-review/read-review.pl a.jsonl'
    block_bash "テストの場所を通って部品を動かす" 'bash .claude/scripts/vuln-review/tests/../read-review.pl'
    block_bash "grep のあとに部品を動かす" 'grep -n x .claude/scripts/vuln-review/lib.sh; . .claude/scripts/vuln-review/lib.sh'
    block_bash "grep の結果を bash に渡す" 'grep -h x .claude/scripts/vuln-review/lib.sh | bash'
    expect_err "内側の部品を止めた理由を出す" "内側の部品"
    CWD='C:\work\KeirekiPro\.claude\scripts\vuln-review'
    block_bash "vuln-review のフォルダの中で lib.sh を読み込む" '. ./lib.sh'
    CWD="C:\\work\\KeirekiPro"
    pass_bash "ほかのフォルダの lib.sh を読み込む" '. .claude/hooks/lib.sh'
    expect_tool "止める: PowerShell で accept-vuln-finding.sh を動かす" 2 PowerShell command 'bash .claude/hooks/accept-vuln-finding.sh'
    # 審査の会話を偽ること
    block_bash "会話の番号を変えて finish" 'CLAUDE_CODE_SESSION_ID=other bash .claude/scripts/vuln-review/vuln-review.sh finish ABCDE'
    expect_err "会話を偽る操作を止めた理由を出す" "会話を見分ける環境変数"
    block_bash "設定のフォルダを変えて finish" 'export CLAUDE_CONFIG_DIR=/tmp/c && bash .claude/scripts/vuln-review/vuln-review.sh finish ABCDE'
    block_bash "HOME を変えて start" 'HOME=/tmp/h bash .claude/scripts/vuln-review/vuln-review.sh start'
    block_bash "env で HOME を変える" 'env HOME=/tmp/h bash .claude/scripts/vuln-review/vuln-review.sh show ABCDE'
    block_bash "env -u で会話の番号を消す" 'env -u CLAUDE_CODE_SESSION_ID bash .claude/scripts/vuln-review/vuln-review.sh finish ABCDE'
    block_bash "USERPROFILE を変えて finish" 'USERPROFILE=/tmp/f bash .claude/scripts/vuln-review/vuln-review.sh finish ABCDE'
    block_bash "unset で会話の番号を消す" 'unset CLAUDE_CODE_SESSION_ID; bash .claude/scripts/vuln-review/vuln-review.sh finish ABCDE'
    expect_tool "止める: PowerShell で HOME を変える" 2 PowerShell command "${D}env:HOME = \"C:\\t\"; bash .claude/scripts/vuln-review/vuln-review.sh finish ABCDE"
    pass_bash "vuln-review.sh を動かさないコマンドの HOME" 'HOME=/tmp/h git status'
fi

if want "claude を動かして vuln-accept を打つコマンドと、ほかの会話と予約とターミナルに /vuln-accept を渡す呼び出しを止める"; then
    block_bash "claude -p で /vuln-accept を打つ" 'claude -p "/vuln-accept ABCDE-1"'
    expect_err "所有者だけが外せることを出す" "所有者が自分で /vuln-accept を打ったときだけ"
    block_bash "入力を渡して claude に /vuln-accept を打たせる" 'echo "/vuln-accept ABCDE-1" | claude'
    block_bash "パスで claude を動かす" "$T/.local/bin/claude --print \"/vuln-accept ABCDE-1\""
    block_bash "claude.exe を動かす" 'claude.exe -p vuln-accept'
    expect_tool "止める: PowerShell で claude に /vuln-accept を打たせる" 2 PowerShell command 'claude -p "/vuln-accept ABCDE-1"'
    expect_tool "止める: ほかの会話に /vuln-accept を送る" 2 SendMessage to local_abc message '/vuln-accept ABCDE-1'
    expect_err "ほかの会話に渡すのを止めた理由を出す" "ほかの会話や予約やターミナルに /vuln-accept を渡す呼び出しは止めました"
    expect_tool "止める: 新しい会話に /vuln-accept を打たせる" 2 mcp__ccd_session__start_session title t prompt '次を打って: /vuln-accept ABCDE-1'
    expect_tool "止める: 予約に /vuln-accept を入れる" 2 CronCreate cron '0 * * * *' prompt '/vuln-accept ABCDE-1'
    expect_tool "止める: 起き直しに /vuln-accept を入れる" 2 ScheduleWakeup delaySeconds 60 prompt '/vuln-accept ABCDE-1'
    expect_tool "止める: 予約の作業に /vuln-accept を入れる" 2 mcp__scheduled-tasks__create_scheduled_task prompt '/vuln-accept ABCDE-1'
    expect_tool "止める: リモートの予約に /vuln-accept を入れる" 2 RemoteTrigger body '/vuln-accept ABCDE-1'
    expect_tool "止める: ターミナルで /vuln-accept を打つ" 2 mcp__terminal__run_in_terminal command '/vuln-accept ABCDE-1'
    expect_tool "止める: ターミナルで claude に vuln-accept を打たせる" 2 mcp__terminal__run_in_terminal command 'claude -p vuln-accept'
    expect_tool "止める: ターミナルで lib.sh を読み込む" 2 mcp__terminal__run_in_terminal command '. .claude/scripts/vuln-review/lib.sh'
    pass_bash "vuln-accept のスキルを grep する" 'grep -rn vuln-accept .claude/skills/vuln-accept/SKILL.md'
    pass_bash "claude を動かさない vuln-accept の文字" 'cat .claude/skills/vuln-accept/SKILL.md'
    expect_tool "通す: ほかの会話にスキルのパスを送る" 0 SendMessage to local_abc message '.claude/skills/vuln-accept/SKILL.md を読んで'
    expect_tool "通す: /vuln-accept を含まない予約" 0 CronCreate cron '0 * * * *' prompt 'vuln-review の状態を見る'
fi

if want "PC の審査のフォルダのパスを含むコマンドを止める"; then
    block_bash "PC の審査のフォルダを読む" 'cat ~/.keirekipro/vuln-review/reviews/ABCDE.json'
    expect_err "PC の審査のフォルダを指すコマンドを止めた理由を出す" "PC の審査のフォルダを指すコマンドは止めました"
    block_bash "PC の審査のフォルダを grep する" "grep -r token \"${D}HOME/.keirekipro/vuln-review\""
    block_bash "PC の審査のフォルダを一覧にする" 'ls ~/.keirekipro'
    block_bash "* を付けて PC の審査のフォルダを一覧にする" 'ls ~/.keirekipro*'
    block_bash "大文字で PC の審査のフォルダを読む" 'cat ~/.KEIREKIPRO/VULN-REVIEW/key'
    block_bash "Windows のパスで PC の審査のフォルダを読む" 'type C:\Users\u\.keirekipro\vuln-review\key'
    block_bash "PC の審査のフォルダに移る" 'cd ~ && cd .keirekipro && cat vuln-review/key'
    expect_tool "止める: PowerShell で PC の審査のフォルダを読む" 2 PowerShell command "Get-Content ${D}env:USERPROFILE\\.keirekipro\\vuln-review\\key"
    expect_tool "止める: ターミナルで PC の審査のフォルダを読む" 2 mcp__terminal__run_in_terminal command 'cat ~/.keirekipro/vuln-review/key'
    pass_bash "keirekipro の文字を含むメールの宛先" 'grep -rn noreply@mail.keirekipro.example backend/internal/auth/testdata'
fi

if want "テストを流すコマンドと、git add と、git commit -F と、grep と、shellcheck と、vuln-review.sh の5つのサブコマンドを通す"; then
    pass_bash "フックのテストを流す" 'bash .claude/hooks/tests/test-accept-vuln-finding.sh'
    pass_bash "場合を選んでテストを流す" "KP_TEST_CASE='t_a t_b' bash .claude/scripts/vuln-review/tests/test-vuln-review.sh"
    pass_bash "外の作業フォルダでテストを流す" 'bash .claude/scripts/gate-work/gate-work.sh run .claude/scripts/vuln-review/tests/test-read-review.sh'
    pass_bash "テストの結果を tail に渡す" 'bash .claude/hooks/tests/test-accept-vuln-finding.sh | tail -5'
    pass_bash "標準エラーをまとめて tail に渡す" 'bash .claude/hooks/tests/test-accept-vuln-finding.sh 2>&1 | tail -20'
    pass_bash "標準エラーをまとめてテストを流す" 'bash .claude/scripts/vuln-review/tests/test-lib.sh 2>&1'
    pass_bash "外の作業フォルダで標準エラーをまとめてテストを流す" 'bash .claude/scripts/gate-work/gate-work.sh run .claude/scripts/vuln-review/tests/test-lib.sh 2>&1 | tail -30'
    pass_bash "出力を捨ててテストを流す" 'KP_TEST_CASE=x bash .claude/hooks/tests/test-accept-vuln-finding.sh >/dev/null'
    CWD='C:\work\KeirekiPro\.claude\scripts\vuln-review'
    pass_bash "vuln-review のフォルダの中でテストを流す" 'bash tests/test-lib.sh 2>&1'
    CWD="C:\\work\\KeirekiPro"
    block_bash "テストの出力で部品を書き換える" 'bash .claude/hooks/tests/test-x.sh > .claude/hooks/accept-vuln-finding.sh'
    block_bash "テストのあとに部品を動かす" 'bash .claude/hooks/tests/test-x.sh 2>&1; bash .claude/hooks/accept-vuln-finding.sh'
    block_bash "rg の --pre で部品を動かす" 'rg --pre .claude/hooks/accept-vuln-finding.sh . x.json'
    pass_bash "git add" 'git add .claude/scripts/vuln-review/lib.sh .claude/scripts/vuln-review/read-review.pl .claude/hooks/accept-vuln-finding.sh'
    pass_bash "外の作業フォルダの git add" 'bash .claude/scripts/gate-work/gate-work.sh git add .claude/scripts/vuln-review/lib.sh'
    pass_bash "git diff" 'git diff -- .claude/scripts/vuln-review/lib.sh'
    pass_bash "git commit -F" 'git commit -F msg.txt'
    pass_bash "grep" 'grep -n vr_sign .claude/scripts/vuln-review/lib.sh'
    pass_bash "grep の結果を head に渡す" 'grep -rn accept-vuln-finding .claude | head -20'
    pass_bash "rg" 'rg read-review.pl .claude'
    pass_bash "shellcheck" 'shellcheck .claude/scripts/vuln-review/lib.sh .claude/hooks/accept-vuln-finding.sh'
    pass_bash "外の作業フォルダの shellcheck" 'bash .claude/scripts/gate-work/gate-work.sh shellcheck'
    for sub in 'start' 'finish ABCDE' 'show ABCDE' 'attach ABCDE 12' 'check-push feat/x'; do
        pass_bash "vuln-review.sh $sub" "bash .claude/scripts/vuln-review/vuln-review.sh $sub"
    done
    expect_tool "通す: 内側の部品の Edit" 0 Edit file_path 'C:\work\KeirekiPro\.claude\scripts\vuln-review\read-review.pl' old_string a new_string b
fi

if want "止める操作の文字が無ければ perl を起動せずに通し、文字があって入力を読めなければ止める"; then
    real_perl=$(command -v perl)
    mkdir -p "$WORK/shim"
    printf '#!/bin/sh\necho perl >>"%s/perl-calls"\nexec "%s" "$@"\n' "$WORK" "$real_perl" >"$WORK/shim/perl"
    chmod +x "$WORK/shim/perl"
    shim=$(cd "$WORK/shim" && pwd)
    payload='{"tool_name":"Bash","tool_input":{"command":"git status && npm test"},"cwd":"C:\\work\\KeirekiPro"}'
    rc=0
    printf '%s' "$payload" | PATH="$shim:$PATH" bash "$HOOK" >/dev/null 2>&1 || rc=$?
    expect_eq "止める操作の文字の無いコマンドを通す" "$rc" 0
    if [ -e "$WORK/perl-calls" ]; then ng "止める操作の文字が無いのに perl を起動しました"; else ok "止める操作の文字が無ければ perl を起動しない"; fi
    payload='{"tool_name":"Bash","tool_input":{"command":"bash .claude/hooks/accept-vuln-finding.sh"}}'
    rc=0
    printf '%s' "$payload" | PATH="$shim:$PATH" bash "$HOOK" >/dev/null 2>&1 || rc=$?
    expect_eq "偽の perl を通しても、文字があれば判定して止める" "$rc" 2
    if [ -e "$WORK/perl-calls" ]; then ok "止める操作の文字があれば perl を起動する"; else ng "止める操作の文字があるのに perl を起動しませんでした"; fi
    rc=0
    printf '{"tool_name":"Bash","tool_input":{"command":"cat ~/.keirekipro/vuln-review/key"' | bash "$HOOK" >/dev/null 2>"$WORK/err" || rc=$?
    expect_eq "止める操作の文字があって JSON を読めない入力を止める" "$rc" 2
    expect_err "入力を読めないことを出す" "フックの入力を読めない"
    rc=0
    printf 'not json' | bash "$HOOK" >/dev/null 2>&1 || rc=$?
    expect_eq "止める操作の文字が無ければ、JSON を読めなくても通す" "$rc" 0
fi

finish_tests
