#!/usr/bin/env bash
# =====================================================================
# check-audit-scan-freshness.sh の自動テスト(audit-weekly CI から実行)
#
# gh をスタブし、終了コードと報告の内容を検証する。
#   0 = 逸脱なし / 1 = 逸脱あり / 2 = 判定不能
#
# gh のスタブは実APIの形のJSONをそのまま返し、応答の解釈(workflow_runs が
# 配列であることの検査・created_at の取り出し)は本体側に実行させる。
# 整形済みの値を返すスタブにすると、応答形式の検証が範囲から外れ、
# 解釈を壊しても緑のままになる。
#
# 3つ目の引数(表示名)は、渡したときと省略したときの両方で報告の文面を
# 1バイト単位で比べる。
#
# 4つ目の引数(ブランチ)は、問い合わせに branch= が付くかと、ブランチで絞った
# 実行の一覧で判定するかを確かめる。スタブは、問い合わせに branch=main が
# 付いたときだけ、main の実行の一覧($STUB_RUNS_MAIN)を返す。
#
# 5つ目の引数(latest)は、問い合わせが status=completed になることと、最新の実行が
# 成功していなければ日数によらず逸脱になることを確かめる。
#
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 時刻は NOW_EPOCH で固定し、8日ちょうどの境界値を再現可能にする。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-audit-scan-freshness.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

# 判定の基準時刻。2026-01-10T00:00:00Z
NOW=1768003200

mkdir -p "$WORK/bin"

# 呼び出しの引数を $STUB_CALLS に記録し、$STUB_RUNS の内容をそのまま返す。
# STUB_RUNS_MAIN が設定されていて、問い合わせに branch=main が付いているときは、
# 代わりに $STUB_RUNS_MAIN の内容を返す(main の実行だけに絞った一覧の再現)。
# STUB_GH_FAIL が設定されているときは、標準出力を空にして異常終了する
# (実行一覧APIの応答が得られない状況の再現)。
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
if [ -n "${STUB_GH_FAIL:-}" ]; then
    echo "stub: API failure" >&2
    exit 1
fi
if [ -n "${STUB_RUNS_MAIN:-}" ]; then
    case "$*" in
    *branch=main*)
        cat "$STUB_RUNS_MAIN"
        exit 0
        ;;
    esac
fi
cat "${STUB_RUNS:?}"
STUB
chmod +x "$WORK/bin/gh"

# STUB_DATE_FAIL が設定されているときだけ、エポック秒からの整形(-d @...)を
# 異常終了させる。本体でガードしていないコマンドが想定外に失敗した状況の再現。
# それ以外の呼び出しは本物の date に渡す。
REAL_DATE=$(command -v date) || exit 1
cat >"$WORK/bin/date" <<STUB
#!/usr/bin/env bash
if [ -n "\${STUB_DATE_FAIL:-}" ]; then
    for arg in "\$@"; do
        case "\$arg" in
        @*)
            echo "stub: date failure" >&2
            exit 1
            ;;
        esac
    done
fi
exec "$REAL_DATE" "\$@"
STUB
chmod +x "$WORK/bin/date"

# 使い方: [RUN_LABEL=<表示名>] [RUN_BRANCH=<ブランチ>] [RUN_LATEST=latest] [RUN_MAIN=<main の応答JSON>] run <APIレスポンスJSON> [gh失敗] [date失敗]
# RUN_LABEL が設定されているときだけ、3つ目の引数(表示名)として渡す。
# RUN_BRANCH が設定されているときだけ、4つ目の引数(ブランチ)として渡す(RUN_LABEL も要る)。
# RUN_LATEST が設定されているときだけ、5つ目の引数として渡す(RUN_BRANCH も要る)。
# RUN_MAIN が設定されているときは、branch=main の問い合わせにその応答を返す。
# 設定されていなければ引数を2個にし、呼び出し(定期スキャン、8日)を再現する。
# 標準出力と標準エラーは、報告の文面を確かめるためにファイルへ残す。
run() {
    local label_args=() main_file=""
    if [ -n "${RUN_LABEL+x}" ]; then
        label_args=("$RUN_LABEL")
    fi
    if [ -n "${RUN_BRANCH+x}" ]; then
        label_args+=("$RUN_BRANCH")
    fi
    if [ -n "${RUN_LATEST+x}" ]; then
        label_args+=("$RUN_LATEST")
    fi
    printf '%s' "$1" >"$WORK/runs.json"
    if [ -n "${RUN_MAIN+x}" ]; then
        main_file="$WORK/runs-main.json"
        printf '%s' "$RUN_MAIN" >"$main_file"
    fi
    : >"$WORK/calls.log"
    : >"$WORK/summary.md"
    PATH="$WORK/bin:$PATH" \
        STUB_RUNS="$WORK/runs.json" STUB_RUNS_MAIN="$main_file" STUB_CALLS="$WORK/calls.log" \
        STUB_GH_FAIL="${2:-}" STUB_DATE_FAIL="${3:-}" \
        GITHUB_REPOSITORY="owner/repo" GH_TOKEN="dummy" NOW_EPOCH="$NOW" \
        GITHUB_STEP_SUMMARY="$WORK/summary.md" \
        bash "$SCRIPT" container-scan-scheduled.yaml 8 "${label_args[@]}" \
        >"$WORK/stdout.log" 2>"$WORK/stderr.log"
}

# 使い方: check <期待exit> <説明> <APIレスポンスJSON> [gh失敗] [date失敗]
check() {
    local want="$1" name="$2" got
    run "$3" "${4:-}" "${5:-}"
    got=$?
    if [ "$got" -eq "$want" ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit $want, got $got)"
        FAILED=1
    fi
}

# 引数・環境変数を任意に与えて起動する。gh は正常な応答を返す状態にしておき、
# 終了コードが入力の検査だけで決まることを確かめる。
# 時刻固定の値は INVOKE_NOW で差し替えられる(既定は $NOW)。
# 使い方: [INVOKE_NOW=<値>] check_invocation <期待exit> <説明> <与えない必須環境変数名 または ""> [引数...]
check_invocation() {
    local want="$1" name="$2" omit_var="$3" got
    shift 3
    runs_json "$CREATED_JUST_UNDER_8D" >"$WORK/runs.json"
    : >"$WORK/calls.log"
    : >"$WORK/summary.md"
    local required=() var
    for var in GITHUB_REPOSITORY=owner/repo GH_TOKEN=dummy; do
        [ "${var%%=*}" = "$omit_var" ] || required+=("$var")
    done
    env -u GITHUB_REPOSITORY -u GH_TOKEN "${required[@]}" \
        PATH="$WORK/bin:$PATH" \
        STUB_RUNS="$WORK/runs.json" STUB_CALLS="$WORK/calls.log" \
        STUB_GH_FAIL="" STUB_DATE_FAIL="" NOW_EPOCH="${INVOKE_NOW-$NOW}" \
        GITHUB_STEP_SUMMARY="$WORK/summary.md" \
        bash "$SCRIPT" "$@" >/dev/null 2>&1
    got=$?
    if [ "$got" -eq "$want" ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit $want, got $got)"
        FAILED=1
    fi
}

check_no_calls() {
    if [ ! -s "$WORK/calls.log" ]; then
        echo "PASS: $1"
    else
        echo "FAIL: $1 (APIへの問い合わせが行われた)"
        FAILED=1
    fi
}

check_summary() {
    if grep -qF "$1" "$WORK/summary.md"; then
        echo "PASS: $2"
    else
        echo "FAIL: $2 (Summaryに '$1' が現れない)"
        FAILED=1
    fi
}

# 出力のファイルが、標準入力で渡した期待の文面と1バイト単位で一致するか確かめる。
# 使い方: check_exact <ファイル> <説明> <<'EOF' ... EOF
check_exact() {
    local file="$1" name="$2"
    cat >"$WORK/expected.txt"
    if cmp -s "$WORK/expected.txt" "$file"; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (文面が期待と一致しない)"
        diff "$WORK/expected.txt" "$file" | sed 's/^/    /'
        FAILED=1
    fi
}

check_calls() {
    if grep -qF "$1" "$WORK/calls.log"; then
        echo "PASS: $2"
    else
        echo "FAIL: $2 (呼び出しログに '$1' が現れない)"
        FAILED=1
    fi
}

check_calls_lack() {
    if grep -qF "$1" "$WORK/calls.log"; then
        echo "FAIL: $2 (呼び出しログに '$1' が現れた)"
        FAILED=1
    else
        echo "PASS: $2"
    fi
}

check_single_call() {
    if [ "$(wc -l <"$WORK/calls.log")" -eq 1 ]; then
        echo "PASS: $1"
    else
        echo "FAIL: $1 (APIへの問い合わせが1回でない)"
        FAILED=1
    fi
}

runs_json() {
    printf '{"total_count":1,"workflow_runs":[{"id":123,"conclusion":"success","created_at":"%s"}]}' "$1"
}
EMPTY_RUNS='{"total_count":0,"workflow_runs":[]}'

# 2026-01-10T00:00:00Z のちょうど8日前
CREATED_EXACTLY_8D="2026-01-02T00:00:00Z"
# 7日23時間59分前
CREATED_JUST_UNDER_8D="2026-01-02T00:01:00Z"
CREATED_OLD="2025-12-01T00:00:00Z"

echo "--- 鮮度の判定 ---"
check 0 "直近の成功が8日未満なら緑にする" "$(runs_json "$CREATED_JUST_UNDER_8D")"
check_calls "actions/workflows/container-scan-scheduled.yaml/runs" "引数のワークフローの実行一覧へ問い合わせている"
check_calls "status=success" "成功した実行に絞って問い合わせている"
check_calls "per_page=1" "最新1件だけを要求している"
check_single_call "問い合わせは1リクエストで済んでいる"

echo "--- 境界値 ---"
check 1 "8日ちょうどなら赤にする(8日以上=赤)" "$(runs_json "$CREATED_EXACTLY_8D")"
check_summary "2026-01-02 00:00 UTC" "最終成功日時が報告される"
check_summary "8 日以上" "判定の基準が報告される"

check 1 "直近の成功が十分に古ければ赤にする" "$(runs_json "$CREATED_OLD")"
check_summary "2025-12-01 00:00 UTC" "最終成功日時が報告される"

echo "--- 成功ゼロ ---"
check 1 "成功した実行が一度も存在しなければ赤にする" "$EMPTY_RUNS"
check_summary "成功した実行が存在しません" "成功ゼロの旨が報告される"

echo "--- 判定不能 ---"
check 2 "APIへの問い合わせに失敗したら判定不能として2を返す(fail closed)" "" "yes"
check_summary "判定不能" "判定不能の見出しが出る"
check_summary "re-run" "失敗したrunのre-runで再実行する指示が出る"

check 2 "JSONを解釈できなければ判定不能として2を返す" "not-json"
check_summary "判定不能" "判定不能の見出しが出る"

check 2 "workflow_runs が配列でない応答は判定不能として2を返す" '{"message":"Not Found"}'
check_summary "判定不能" "判定不能の見出しが出る"

check 2 "created_at の書式を解釈できなければ判定不能として2を返す" "$(runs_json "bogus-date")"
check_summary "判定不能" "判定不能の見出しが出る"

echo "--- 入力の欠落 ---"
check_invocation 2 "引数がひとつも無ければ判定不能として2を返す" ""
check_no_calls "引数が無ければAPIへ問い合わせない"

check_invocation 2 "しきい値日数の引数が欠けていれば判定不能として2を返す" "" container-scan-scheduled.yaml
check_no_calls "引数が欠けていればAPIへ問い合わせない"

# 算術展開に英字を渡すと、bash は未定義変数として ERR トラップを経ずに
# 終了コード1で止まる。数値でない入力は算術に入る前に2へ倒す。
check_invocation 2 "しきい値日数が数値でなければ判定不能として2を返す" "" container-scan-scheduled.yaml abc
check_no_calls "しきい値日数が数値でなければAPIへ問い合わせない"

# 先頭が0の値は算術展開で8進数として読まれる。08・09 は8進数の範囲外で
# ERR トラップを経ずに終了コード1になり、010 は8日として黙って通る。
check_invocation 2 "しきい値日数が先頭0(08)なら判定不能として2を返す" "" container-scan-scheduled.yaml 08
check_no_calls "しきい値日数が先頭0ならAPIへ問い合わせない"

check_invocation 2 "しきい値日数が先頭0(010)なら判定不能として2を返す" "" container-scan-scheduled.yaml 010

check_invocation 2 "しきい値日数が0なら判定不能として2を返す" "" container-scan-scheduled.yaml 0

check_invocation 2 "しきい値日数の桁数が上限を超えれば判定不能として2を返す" "" \
    container-scan-scheduled.yaml 123456789012345678901

INVOKE_NOW=abc check_invocation 2 "NOW_EPOCH が数値でなければ判定不能として2を返す" "" container-scan-scheduled.yaml 8
check_no_calls "NOW_EPOCH が数値でなければAPIへ問い合わせない"

INVOKE_NOW=1e5 check_invocation 2 "NOW_EPOCH が指数表記なら判定不能として2を返す" "" container-scan-scheduled.yaml 8

INVOKE_NOW=01768003200 check_invocation 2 "NOW_EPOCH が先頭0なら判定不能として2を返す" "" container-scan-scheduled.yaml 8

INVOKE_NOW=123456789012345678901 check_invocation 2 "NOW_EPOCH の桁数が上限を超えれば判定不能として2を返す" "" \
    container-scan-scheduled.yaml 8

check_invocation 2 "GITHUB_REPOSITORY が無ければ判定不能として2を返す" GITHUB_REPOSITORY container-scan-scheduled.yaml 8
check_no_calls "GITHUB_REPOSITORY が無ければAPIへ問い合わせない"

check_invocation 2 "GH_TOKEN が無ければ判定不能として2を返す" GH_TOKEN container-scan-scheduled.yaml 8
check_no_calls "GH_TOKEN が無ければAPIへ問い合わせない"

check_invocation 0 "引数と環境変数がそろっていれば判定まで進む(入力検査の対照)" "" container-scan-scheduled.yaml 8

echo "--- 想定外の失敗 ---"
check 2 "ガードしていないコマンドが失敗したら逸脱ではなく判定不能として2を返す" \
    "$(runs_json "$CREATED_EXACTLY_8D")" "" "yes"
if grep -qF "定期スキャンが止まっています" "$WORK/summary.md"; then
    echo "FAIL: 想定外の失敗を逸脱として報告しない (逸脱の見出しが出ている)"
    FAILED=1
else
    echo "PASS: 想定外の失敗を逸脱として報告しない"
fi

echo "--- 表示名を省略したとき(今の文面のまま) ---"
# 表示名を渡さない呼び出し(container-scan-scheduled.yaml 8)の報告の文面を、
# 4つの結果それぞれで1バイト単位で確かめる。
check 0 "表示名を省略しても、8日未満なら緑にする" "$(runs_json "$CREATED_JUST_UNDER_8D")"
check_exact "$WORK/stdout.log" "表示名を省略したとき、緑の文面は今のまま" <<'EOF'
定期スキャン(container-scan-scheduled.yaml)は稼働しています(最終成功: 2026-01-02 00:01 UTC)。
EOF
check_exact "$WORK/summary.md" "表示名を省略したとき、緑ではSummaryに何も書かない" </dev/null

check 1 "表示名を省略しても、8日ちょうどなら赤にする" "$(runs_json "$CREATED_EXACTLY_8D")"
check_exact "$WORK/summary.md" "表示名を省略したとき、鮮度切れのSummaryは今のまま" <<'EOF'
### :rotating_light: 定期スキャンが止まっています

対象: `container-scan-scheduled.yaml`

直近の成功から 8 日以上経過しています。
**最終成功日時: 2026-01-02 00:00 UTC**

スケジュール実行が止まった原因(ワークフローの無効化・失敗の連続等)を
対象ワークフローの実行履歴から調べる必要があります。

EOF
check_exact "$WORK/stderr.log" "表示名を省略したとき、鮮度切れの標準エラーは今のまま" <<'EOF'
定期スキャン(container-scan-scheduled.yaml)の直近の成功から 8 日以上経過しています。
最終成功日時: 2026-01-02 00:00 UTC
EOF

check 1 "表示名を省略しても、成功ゼロなら赤にする" "$EMPTY_RUNS"
check_exact "$WORK/summary.md" "表示名を省略したとき、成功ゼロのSummaryは今のまま" <<'EOF'
### :rotating_light: 定期スキャンに成功した実行が存在しません

対象: `container-scan-scheduled.yaml`

スキャンが一度も成功していないか、実行履歴が失われています。
対象ワークフローの実行履歴と設定を調べる必要があります。

EOF
check_exact "$WORK/stderr.log" "表示名を省略したとき、成功ゼロの標準エラーは今のまま" <<'EOF'
定期スキャン(container-scan-scheduled.yaml)に成功した実行が存在しません。
EOF

check 2 "表示名を省略しても、APIの失敗は判定不能として2を返す" "" "yes"
check_exact "$WORK/summary.md" "表示名を省略したとき、判定不能のSummaryは今のまま" <<'EOF'
### :warning: 定期スキャンの稼働状況を確認できませんでした(判定不能)

実行一覧APIへの問い合わせに失敗しました。
対象: `repos/owner/repo/actions/workflows/container-scan-scheduled.yaml/runs`

**成功に倒さず赤にしています。**
失敗したこのrunをre-run(同じrunの再実行)してください。
新規の手動実行でも再判定できます。
繰り返し失敗する場合はAPIの応答を調べる必要があります。

EOF
check_exact "$WORK/stderr.log" "表示名を省略したとき、判定不能の標準エラーは今のまま" <<'EOF'
定期スキャンの稼働状況を確認できませんでした(判定不能): 実行一覧APIへの問い合わせに失敗しました。
EOF

# Summary のファイルに書けないときは、判定不能の報告を書く共通の関数(lib-audit-check.sh)の中の
# 書き込みの失敗が ERR の trap に当たり、逸脱(1)ではなく判定不能(2)で終わる
: >"$WORK/calls.log"
PATH="$WORK/bin:$PATH" STUB_RUNS="$WORK/runs.json" STUB_RUNS_MAIN="" STUB_CALLS="$WORK/calls.log" \
    STUB_GH_FAIL=yes STUB_DATE_FAIL="" GITHUB_REPOSITORY="owner/repo" GH_TOKEN="dummy" NOW_EPOCH="$NOW" \
    GITHUB_STEP_SUMMARY="$WORK/no-such-dir/summary.md" \
    bash "$SCRIPT" container-scan-scheduled.yaml 8 >"$WORK/stdout.log" 2>"$WORK/stderr.log"
got=$?
if [ "$got" -eq 2 ] && ! grep -qF "判定不能" "$WORK/stderr.log"; then
    echo "PASS: 判定不能の報告を Summary に書けなければ、判定不能として2を返す"
else
    echo "FAIL: 判定不能の報告を Summary に書けなければ、判定不能として2を返す (exit $got)"
    sed 's/^/    /' "$WORK/stderr.log"
    FAILED=1
fi

echo "--- 表示名を渡したとき ---"
# 見出しと本文の「定期スキャン」が表示名に置き換わり、「定期スキャン」が
# どこにも残らないことを、4つの結果それぞれで確かめる。終了コードは変わらない。
RUN_LABEL=棚卸し check 0 "表示名を渡しても、8日未満なら緑にする" "$(runs_json "$CREATED_JUST_UNDER_8D")"
check_exact "$WORK/stdout.log" "表示名を渡したとき、緑の文面に表示名が使われる" <<'EOF'
棚卸し(container-scan-scheduled.yaml)は稼働しています(最終成功: 2026-01-02 00:01 UTC)。
EOF

RUN_LABEL=棚卸し check 1 "表示名を渡しても、8日ちょうどなら赤にする" "$(runs_json "$CREATED_EXACTLY_8D")"
check_exact "$WORK/summary.md" "表示名を渡したとき、鮮度切れの見出しと本文に表示名が使われる" <<'EOF'
### :rotating_light: 棚卸しが止まっています

対象: `container-scan-scheduled.yaml`

直近の成功から 8 日以上経過しています。
**最終成功日時: 2026-01-02 00:00 UTC**

スケジュール実行が止まった原因(ワークフローの無効化・失敗の連続等)を
対象ワークフローの実行履歴から調べる必要があります。

EOF
check_exact "$WORK/stderr.log" "表示名を渡したとき、鮮度切れの標準エラーに表示名が使われる" <<'EOF'
棚卸し(container-scan-scheduled.yaml)の直近の成功から 8 日以上経過しています。
最終成功日時: 2026-01-02 00:00 UTC
EOF

RUN_LABEL=棚卸し check 1 "表示名を渡しても、成功ゼロなら赤にする" "$EMPTY_RUNS"
check_exact "$WORK/summary.md" "表示名を渡したとき、成功ゼロの見出しと本文に表示名が使われる" <<'EOF'
### :rotating_light: 棚卸しに成功した実行が存在しません

対象: `container-scan-scheduled.yaml`

棚卸しが一度も成功していないか、実行履歴が失われています。
対象ワークフローの実行履歴と設定を調べる必要があります。

EOF
check_exact "$WORK/stderr.log" "表示名を渡したとき、成功ゼロの標準エラーに表示名が使われる" <<'EOF'
棚卸し(container-scan-scheduled.yaml)に成功した実行が存在しません。
EOF

RUN_LABEL=棚卸し check 2 "表示名を渡しても、APIの失敗は判定不能として2を返す" "" "yes"
check_exact "$WORK/summary.md" "表示名を渡したとき、判定不能の見出しに表示名が使われる" <<'EOF'
### :warning: 棚卸しの稼働状況を確認できませんでした(判定不能)

実行一覧APIへの問い合わせに失敗しました。
対象: `repos/owner/repo/actions/workflows/container-scan-scheduled.yaml/runs`

**成功に倒さず赤にしています。**
失敗したこのrunをre-run(同じrunの再実行)してください。
新規の手動実行でも再判定できます。
繰り返し失敗する場合はAPIの応答を調べる必要があります。

EOF
check_exact "$WORK/stderr.log" "表示名を渡したとき、判定不能の標準エラーに表示名が使われる" <<'EOF'
棚卸しの稼働状況を確認できませんでした(判定不能): 実行一覧APIへの問い合わせに失敗しました。
EOF

echo "--- 表示名の検査 ---"
# 表示名は Summary と Issue の見出しの行にそのまま入る。改行が入ると見出しが
# 切れて偽の行を足せ、Markdown の記号や @ が入ると強調・リンク・HTML・
# メンションとして解釈される。こうした値は問い合わせの前に判定不能(2)に倒す。
check_invocation 2 "表示名が空なら判定不能として2を返す" "" container-scan-scheduled.yaml 8 ""
check_no_calls "表示名が空ならAPIへ問い合わせない"

check_invocation 2 "表示名に改行が入っていれば判定不能として2を返す" "" \
    container-scan-scheduled.yaml 8 $'棚卸し\n偽の行'
check_no_calls "表示名に改行が入っていればAPIへ問い合わせない"

check_invocation 2 "表示名に復帰(CR)が入っていれば判定不能として2を返す" "" \
    container-scan-scheduled.yaml 8 $'棚卸し\r'

check_invocation 2 "表示名にタブが入っていれば判定不能として2を返す" "" \
    container-scan-scheduled.yaml 8 $'棚\t卸し'

for bad in '#' '`' '*' '_' '[' ']' '<' '>' '|' "\\" '~' '@' '&'; do
    check_invocation 2 "表示名に記号 ${bad} が入っていれば判定不能として2を返す" "" \
        container-scan-scheduled.yaml 8 "棚卸し${bad}"
    check_no_calls "表示名に ${bad} が入っていればAPIへ問い合わせない"
done

# 引数は5つ目(latest)まであるため、上限を確かめる値は6個にする。
check_invocation 2 "引数が6個以上なら判定不能として2を返す" "" \
    container-scan-scheduled.yaml 8 棚卸し main latest extra
check_no_calls "引数が6個以上ならAPIへ問い合わせない"

check_invocation 0 "表示名が日本語の語なら判定まで進む(表示名の検査の対照)" "" \
    container-scan-scheduled.yaml 8 棚卸し
check_invocation 0 "表示名に空白や括弧が入っていても判定まで進む" "" \
    container-scan-scheduled.yaml 8 "棚卸し (月次)"

echo "--- ブランチ(4つ目の引数) ---"
# main の実行の一覧は8日より前の成功だけ、絞らない一覧は PR の実行の新しい成功を返す。
MAIN_OLD_RUNS=$(runs_json "$CREATED_OLD")
ALL_NEW_RUNS=$(runs_json "$CREATED_JUST_UNDER_8D")

RUN_LABEL=ソースコードの診断 RUN_BRANCH=main RUN_MAIN="$ALL_NEW_RUNS" \
    check 0 "4つ目の引数に main を渡すと、実行の一覧の問い合わせに branch=main が付く: 判定まで進む" "$ALL_NEW_RUNS"
check_calls "runs?status=success&per_page=1&branch=main" "4つ目の引数に main を渡すと、実行の一覧の問い合わせに branch=main が付く"
check_single_call "4つ目の引数に main を渡すと、実行の一覧の問い合わせに branch=main が付く: 問い合わせは1回で済む"

RUN_LABEL=ソースコードの診断 RUN_BRANCH=main RUN_MAIN="$MAIN_OLD_RUNS" \
    check 1 "main の直近の成功が8日より前なら、PR の実行の成功が新しくても逸脱ありになる" "$ALL_NEW_RUNS"
check_summary "### :rotating_light: ソースコードの診断が止まっています" \
    "main の直近の成功が8日より前なら、PR の実行の成功が新しくても逸脱ありになる: 止まっていることを報告する"
check_summary "2025-12-01 00:00 UTC" \
    "main の直近の成功が8日より前なら、PR の実行の成功が新しくても逸脱ありになる: main の最終成功日時を報告する"

RUN_MAIN="$MAIN_OLD_RUNS" check 0 "4つ目の引数を省くと、問い合わせにブランチが付かず、報告が今と同じになる: 絞らない一覧で判定する" "$ALL_NEW_RUNS"
check_calls_lack "branch=" "4つ目の引数を省くと、問い合わせにブランチが付かず、報告が今と同じになる: 問い合わせに branch= が付かない"
check_exact "$WORK/stdout.log" "4つ目の引数を省くと、問い合わせにブランチが付かず、報告が今と同じになる: 緑の文面は今のまま" <<'EOF'
定期スキャン(container-scan-scheduled.yaml)は稼働しています(最終成功: 2026-01-02 00:01 UTC)。
EOF
check_exact "$WORK/summary.md" "4つ目の引数を省くと、問い合わせにブランチが付かず、報告が今と同じになる: Summaryに何も書かない" </dev/null

for bad in "" "-main" "main&status=failure" "main?x" "ma in" $'main\n' "ブランチ"; do
    # テストの名前が2行に分かれないよう、名前の中では改行を \n と書く
    shown="${bad//$'\n'/\\n}"
    check_invocation 2 "4つ目の引数にブランチの名前の形でない値を渡すと終了コード2になる: '${shown}'" "" \
        container-scan-scheduled.yaml 8 ソースコードの診断 "$bad"
    check_no_calls "4つ目の引数にブランチの名前の形でない値を渡すと終了コード2になる: '${shown}' ではAPIへ問い合わせない"
done
check_invocation 0 "4つ目の引数にブランチの名前の形の値を渡すと判定まで進む(ブランチの検査の対照)" "" \
    container-scan-scheduled.yaml 8 ソースコードの診断 release/v1.2_x-y

echo "--- 直近の実行の結果(5つ目の引数 latest) ---"
# 使い方: latest_json <created_at> <conclusion の JSON の値>
latest_json() {
    jq -nc --arg c "$1" --argjson r "$2" '{total_count: 1, workflow_runs: [{id: 1, created_at: $c, conclusion: $r}]}'
}

RUN_LABEL=変異テスト RUN_BRANCH=main RUN_LATEST=latest \
    check 0 "最新の実行が成功していて8日未満なら逸脱なし" "$(latest_json "$CREATED_JUST_UNDER_8D" '"success"')"
check_calls "runs?status=completed&per_page=1&branch=main" "latest を渡すと、終わった実行を main に絞って問い合わせる"
check_single_call "latest を渡しても問い合わせは1回で済む"

RUN_LABEL=変異テスト RUN_BRANCH=main RUN_LATEST=latest \
    check 1 "最新の実行が成功していても8日以上前なら逸脱あり" "$(latest_json "$CREATED_OLD" '"success"')"
check_summary "### :rotating_light: 変異テストが止まっています" "8日以上前なら、止まっていることを報告する"

for result in failure cancelled timed_out; do
    RUN_LABEL=変異テスト RUN_BRANCH=main RUN_LATEST=latest \
        check 1 "最新の実行が ${result} なら、8日未満でも逸脱あり" "$(latest_json "$CREATED_JUST_UNDER_8D" "\"${result}\"")"
    check_summary "直近の実行の結果は ${result} です。" "最新の実行の結果 ${result} を報告する"
done
check_exact "$WORK/summary.md" "最新の実行が成功していないときの報告の文面" <<'EOF'
### :rotating_light: 変異テストの直近の実行が成功していません

対象: `container-scan-scheduled.yaml`

直近の実行の結果は timed_out です。
**直近の実行の日時: 2026-01-02T00:01:00Z**

対象ワークフローの実行履歴から、失敗の原因を調べる必要があります。

EOF

RUN_LABEL=変異テスト RUN_BRANCH=main RUN_LATEST=latest \
    check 2 "最新の実行の結果が null なら判定不能" "$(latest_json "$CREATED_JUST_UNDER_8D" null)"
RUN_LABEL=変異テスト RUN_BRANCH=main RUN_LATEST=latest \
    check 1 "終わった実行が1件も無ければ逸脱あり" '{"total_count":0,"workflow_runs":[]}'
RUN_LABEL=ソースコードの診断 RUN_BRANCH=main \
    check 0 "latest を渡さなければ、結果を見ずに成功した実行だけを問い合わせる" "$(latest_json "$CREATED_JUST_UNDER_8D" '"failure"')"
check_calls "runs?status=success&per_page=1&branch=main" "latest を渡さなければ status=success で問い合わせる"
for bad in "" Latest all; do
    check_invocation 2 "5つ目の引数が latest でなければ判定不能: '${bad}'" "" \
        container-scan-scheduled.yaml 8 変異テスト main "$bad"
    check_no_calls "5つ目の引数が '${bad}' ではAPIへ問い合わせない"
done

finish_tests
