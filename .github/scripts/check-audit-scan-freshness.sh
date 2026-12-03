#!/usr/bin/env bash
# =====================================================================
# 定期実行の鮮度判定(audit-weekly CI から実行)
#
# 判定: 引数のワークフローの直近の成功実行を1件取得し、
#       成功が一度も存在しない → exit 1(逸脱あり)
#       直近の成功がしきい値日数以上前 → exit 1(最終成功日時を報告)
#       しきい値未満 → exit 0(逸脱なし)
#       API失敗・応答を解釈できない → exit 2(判定不能。fail closed)
#
# 終了コード:
#   0 = 逸脱なし / 1 = 逸脱あり / 2 = 判定不能
#   1 は逸脱を報告したうえでの明示的な exit 1 だけが返す。引数・必須環境変数の
#   欠落と、ガードしていないコマンドの想定外の失敗もすべて 2 に倒す。
#   1 に混ぜると、判定が一度も完了していないのに「逸脱あり」として扱われる。
#
# なぜ必要か:
#   稼働中イメージの定期脆弱性スキャン(container-scan-scheduled.yaml)が
#   止まっても、実行されなかったことは誰にも通知されない。定期実行の失敗通知も
#   cronを最後に書き換えた利用者にしか届かない
#   (https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows)。
#   このため「起きなかったこと」を人間が画面を開いて確認していた(旧・週次8)。
#   この検査がそれを置き換え、鮮度切れを週次監査の逸脱としてIssueで知らせる。
#
# しきい値日数の決め方(定期スキャンは2日):
#   しきい値は実行の間隔に1日を足した日数にし、ちょうどの日数も赤にする
#   (「しきい値以上」=赤。境界を含む)。正常なら直近成功からの経過は
#   間隔+実行遅延に収まり、しきい値に届いたら1回分が丸ごと欠けたとみなす。
#   定期スキャンは毎日動くので2日とする(#820。それまでは週1回で8日)。
#
# なぜ判定不能を赤にするのか:
#   判定できないまま通すと、検査があるのに守られていない状態が静かに続く。
#   判定不能の赤は、失敗したrunのre-runで再判定する。新規のworkflow_dispatch
#   で流し直すと、同じ週次監査内のスキップ検知の対象期間に未走査の穴が空く
#   ため、報告文面でre-runを指示する。
#
# 表示名(3つ目の引数)について:
#   定期スキャン以外の定期実行(例: 月1回の棚卸し)にも同じ判定を使うため、
#   報告の見出しと本文の「定期スキャン」を表示名に置き換えられるようにする。
#   省略したときは今の「定期スキャン」のままで、報告の文面は1バイトも変わらない。
#   表示名は Summary の見出しの行にそのまま入るため、改行などの制御文字と、
#   Markdown の記号・メンション(` * _ [ ] < > # | \ ~ @ &)を含む値は
#   判定不能(2)として受け付けない。見出しが切れたり、強調・リンク・HTML・
#   メンションとして解釈されたりするのを防ぐ。
#
# ブランチ(4つ目の引数)について:
#   PR でも動くワークフロー(例: ソースコードの診断の codeql.yaml)では、PR の実行の
#   成功を数えると、main の実行が止まっていても、直近の成功が新しく見える。
#   4つ目の引数を渡すと、数える実行を branch=<ブランチ> の実行に絞る。
#   省略したときは今と同じくブランチで絞らず、報告の文面も変わらない。
#   値は実行の一覧の問い合わせにそのまま入るため、英数字で始まり、英数字と
#   . _ / - だけからなるブランチの名前の形に限る。それ以外は判定不能(2)とする。
#
# 直近の実行の結果(5つ目の引数 latest)について:
#   手動でも動かせるワークフロー(例: 変異テストの mutation-report.yaml)では、週の途中の
#   手動の実行が成功していると、そのあとの定期実行が失敗しても、直近の成功はしきい値より
#   新しく、逸脱にならない(#1066)。
#   5つ目の引数に latest を渡すと、成功した実行だけでなく、終わった実行のうち最新の1件を見る。
#   その実行が成功していなければ、日数によらず逸脱とする。成功していれば、今と同じく日数で判定する。
#   省略したときは今と同じく成功した実行だけを見て、報告の文面も変わらない。
#
# テスト: .github/scripts/tests/test-check-audit-scan-freshness.sh
# 使い方: check-audit-scan-freshness.sh <workflow_file> <threshold_days> [表示名] [ブランチ] [latest]
#   表示名 省略時は「定期スキャン」。ブランチを渡すときは表示名も渡す
#   ブランチ 省略時はブランチで実行を絞らない。latest を渡すときはブランチも渡す
#   latest   省略時は成功した実行だけを見る
#   環境変数 GH_TOKEN(必須) / GITHUB_REPOSITORY(必須)
#   NOW_EPOCH(テスト用の時刻固定)
# =====================================================================
set -Eeuo pipefail
# ガードしていないコマンドの失敗は、逸脱(1)ではなく判定不能(2)にする。
# -E で関数・コマンド置換の中の失敗にも適用する。
trap 'exit 2' ERR

# 引数・環境変数の欠落を ${n:?} に任せると終了コード1(逸脱あり)になるため、
# 明示的に検査して判定不能(2)に倒す。
if [ "$#" -lt 2 ] || [ "$#" -gt 5 ] || [ -z "$1" ] || [ -z "$2" ]; then
    echo "::error::引数は2個から5個で指定してください: <workflow_file> <threshold_days> [表示名] [ブランチ] [latest]"
    exit 2
fi
# 表示名は渡したときだけ検査する。空の値を渡したときは、省略とみなさず
# 誤った呼び出しとして止める(見出しが「が止まっています」だけになるため)。
if [ "$#" -ge 3 ]; then
    if [ -z "$3" ]; then
        echo "::error::表示名を渡すときは空にしないでください"
        exit 2
    fi
    md_meta='[][`*_<>#|\~@&]'
    if [[ "$3" =~ [[:cntrl:]] ]] || [[ "$3" =~ $md_meta ]]; then
        echo "::error::表示名に改行などの制御文字と Markdown の記号・メンション(\` * _ [ ] < > # | \\ ~ @ &)は使えません"
        exit 2
    fi
fi
# ブランチは渡したときだけ検査する。問い合わせの URL に入るため、
# & や ? や空白で別の条件を足せないよう、ブランチの名前の形に限る。
BRANCH_QUERY=""
if [ "$#" -ge 4 ]; then
    if ! [[ "$4" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
        echo "::error::ブランチは英数字で始まり、英数字と . _ / - だけからなる名前で指定してください"
        exit 2
    fi
    BRANCH_QUERY="&branch=$4"
fi
STATUS=success
if [ "$#" -eq 5 ]; then
    if [ "$5" != latest ]; then
        echo "::error::5つ目の引数に渡せるのは latest だけです"
        exit 2
    fi
    STATUS=completed
fi
# 算術展開に渡す外部由来の値は、先に形を確かめる。英字は未定義変数、
# 先頭0は8進数(08・09 は範囲外)として扱われ、いずれも ERR トラップを
# 経ずに終了コード1で止まるか、別の値として黙って通る。桁数が多すぎると
# 64ビットを溢れて折り返す。1〜99999日に限る。
if ! [[ "$2" =~ ^[1-9][0-9]{0,4}$ ]]; then
    echo "::error::threshold_days は1〜99999の整数(先頭0なし)で指定してください: $2"
    exit 2
fi
if [ -z "${GITHUB_REPOSITORY:-}" ]; then
    echo "::error::環境変数 GITHUB_REPOSITORY が必要です"
    exit 2
fi
if [ -z "${GH_TOKEN:-}" ]; then
    echo "::error::環境変数 GH_TOKEN が必要です"
    exit 2
fi

WORKFLOW_FILE="$1"
THRESHOLD_DAYS="$2"
REPO="$GITHUB_REPOSITORY"
# 報告に使う名前。LABEL は見出しと本文の「定期スキャン」を、SUBJECT は
# 成功ゼロの本文の「スキャン」を置き換える。省略時は今の文面をそのまま出す。
LABEL="${3:-定期スキャン}"
SUBJECT="${3:-スキャン}"

NOW_EPOCH="${NOW_EPOCH:-$(date -u +%s)}"
# 算術展開に入るため、threshold_days と同じ理由で形を確かめる(12桁まで)。
if ! [[ "$NOW_EPOCH" =~ ^[1-9][0-9]{0,11}$ ]]; then
    echo "::error::NOW_EPOCH はエポック秒(先頭0なし・12桁まで)で指定してください: ${NOW_EPOCH}"
    exit 2
fi
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
THRESHOLD_SECONDS=$((THRESHOLD_DAYS * 86400))

# 判定不能の報告と終了。API障害等の外部要因は同じrunの再実行で解消しうる。
report_undecidable() {
    local reason="$1"
    {
        echo "### :warning: ${LABEL}の稼働状況を確認できませんでした(判定不能)"
        echo ""
        echo "$reason"
        echo "対象: \`repos/${REPO}/actions/workflows/${WORKFLOW_FILE}/runs\`"
        echo ""
        echo "**成功に倒さず赤にしています。**"
        echo "失敗したこのrunをre-run(同じrunの再実行)してください。"
        echo "新規の手動実行で流し直すと、スキップ検知の対象期間に未走査の穴が空きます。"
        echo "繰り返し失敗する場合はAPIの応答を人間が確認してください。"
        echo ""
    } >>"$SUMMARY"
    echo "${LABEL}の稼働状況を確認できませんでした(判定不能): ${reason}" >&2
    exit 2
}

# --- 直近の成功実行の取得 -------------------------------------------------------
# status=success(5つ目の引数に latest を渡したときは status=completed)で絞り、
# 最新1件だけを取る(1リクエスト)。
# ブランチを渡したときは、そのブランチの実行に絞る。
# 取得の失敗を「成功ゼロ」と混同しない。混同すると、API障害のたびに
# 「スキャンが止まった」という誤った報告になり、赤の意味が信用できなくなる。
runs_json=""
if ! runs_json=$(gh api \
    "repos/${REPO}/actions/workflows/${WORKFLOW_FILE}/runs?status=${STATUS}&per_page=1${BRANCH_QUERY}" 2>/dev/null); then
    report_undecidable "実行一覧APIへの問い合わせに失敗しました。"
fi

# workflow_runs が配列であることを確かめてから件数を読む。エラーメッセージの
# JSON(例: {"message":"Not Found"})を「成功ゼロ」と誤読しないため。
count=""
if ! count=$(printf '%s' "$runs_json" | jq -er \
    'if (.workflow_runs | type) == "array" then (.workflow_runs | length) else empty end' 2>/dev/null); then
    report_undecidable "実行一覧APIの応答を解釈できませんでした。"
fi

if [ "$count" -eq 0 ]; then
    {
        echo "### :rotating_light: ${LABEL}に成功した実行が存在しません"
        echo ""
        echo "対象: \`${WORKFLOW_FILE}\`"
        echo ""
        echo "${SUBJECT}が一度も成功していないか、実行履歴が失われています。"
        echo "対象ワークフローの実行履歴と設定を人間が確認してください。"
        echo ""
    } >>"$SUMMARY"
    echo "${LABEL}(${WORKFLOW_FILE})に成功した実行が存在しません。" >&2
    exit 1
fi

# --- 直近の実行の結果の判定(latest を渡したときだけ) -----------------------------
if [ "$STATUS" = completed ]; then
    conclusion=$(printf '%s' "$runs_json" | jq -er '.workflow_runs[0].conclusion | strings' 2>/dev/null) ||
        report_undecidable "直近の実行から conclusion を取得できませんでした。"
    run_created=$(printf '%s' "$runs_json" | jq -er '.workflow_runs[0].created_at | strings' 2>/dev/null) ||
        report_undecidable "直近の実行から created_at を取得できませんでした。"
    if [ "$conclusion" != success ]; then
        {
            echo "### :rotating_light: ${LABEL}の直近の実行が成功していません"
            echo ""
            echo "対象: \`${WORKFLOW_FILE}\`"
            echo ""
            echo "直近の実行の結果は ${conclusion} です。"
            echo "**直近の実行の日時: ${run_created}**"
            echo ""
            echo "対象ワークフローの実行履歴から、失敗の原因を人間が確認してください。"
            echo ""
        } >>"$SUMMARY"
        echo "${LABEL}(${WORKFLOW_FILE})の直近の実行が成功していません(結果: ${conclusion}、日時: ${run_created})。" >&2
        exit 1
    fi
fi

created_at=$(printf '%s' "$runs_json" | jq -er '.workflow_runs[0].created_at' 2>/dev/null) ||
    report_undecidable "直近の成功実行から created_at を取得できませんでした。"

published=$(date -u -d "$created_at" +%s 2>/dev/null) ||
    report_undecidable "直近の成功日時の書式を解釈できません: ${created_at}"

# --- 鮮度の判定 -----------------------------------------------------------------
age=$((NOW_EPOCH - published))
last_success=$(date -u -d "@${published}" +'%Y-%m-%d %H:%M UTC')

if [ "$age" -ge "$THRESHOLD_SECONDS" ]; then
    {
        echo "### :rotating_light: ${LABEL}が止まっています"
        echo ""
        echo "対象: \`${WORKFLOW_FILE}\`"
        echo ""
        echo "直近の成功から ${THRESHOLD_DAYS} 日以上経過しています。"
        echo "**最終成功日時: ${last_success}**"
        echo ""
        echo "スケジュール実行が止まった原因(ワークフローの無効化・失敗の連続等)を"
        echo "対象ワークフローの実行履歴から人間が確認してください。"
        echo ""
    } >>"$SUMMARY"
    echo "${LABEL}(${WORKFLOW_FILE})の直近の成功から ${THRESHOLD_DAYS} 日以上経過しています。" >&2
    echo "最終成功日時: ${last_success}" >&2
    exit 1
fi

echo "${LABEL}(${WORKFLOW_FILE})は稼働しています(最終成功: ${last_success})。"
exit 0
