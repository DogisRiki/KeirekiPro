# shellcheck shell=bash
# =====================================================================
# 週次監査(audit-weekly.yaml)が確認する期間の始まりを決める共通の関数
# check-audit-skipped-required.sh と check-audit-cooldown-exceptions.sh が source する
#
# 期間の始まりは、今の実行より前に作成され、成功で終わった実行のうち、最も新しい
# 実行の作成日時にする。
#   - 今の実行より後に作成された実行を使わない。前の回を再実行したときに使うと、
#     前の回が確認するはずだった期間を確認しないまま成功する
#   - 失敗した実行を使わない。判定不能で終わった実行は、その期間を確認していない。
#     使わなければ、次に成功した実行が、その期間もまとめて確認する
#   - 作成日時は再実行しても変わらない。再実行で成功した実行も、作成日時までの
#     期間は確認しているので、始まりに使える
# 成功した実行が無ければ、最初の実行の作成日時の7日前にする。
# =====================================================================

# audit_window_start <リポジトリ> <今の実行のID> <今の時刻(エポック秒)>
# 標準出力に「<始まりの日時> success」か、成功した実行が無ければ「<始まりの日時> none」を出す。
# 今の時刻は、作成された直後の実行がまだ一覧に出ないときに、今の実行の作成日時の代わりに使う。
# 戻り値: 0 = 決められた / 1 = API に問い合わせられない / 2 = 応答を解釈できない
audit_window_start() {
    local repo="$1" run_id="$2" now_epoch="$3" pages now_iso picked from basis epoch
    pages=$(gh api "repos/${repo}/actions/workflows/audit-weekly.yaml/runs?per_page=100" --paginate 2>/dev/null) || return 1
    now_iso=$(date -u -d "@${now_epoch}" +%Y-%m-%dT%H:%M:%SZ) || return 2
    picked=$(printf '%s' "$pages" | jq -ers --arg rid "$run_id" --arg now "$now_iso" '
        if length > 0 and all(.[]; (.workflow_runs? | type) == "array")
           and all(.[].workflow_runs[]; ((.id? | type) == "number") and has("conclusion")
               and (.conclusion == null or (.conclusion | type) == "string")
               and ((.created_at? | type) == "string")
               and (.created_at | test("^[0-9]{4}(-[0-9]{2}){2}T[0-9]{2}(:[0-9]{2}){2}Z$")))
        then [.[].workflow_runs[]] as $runs
            | (first($runs[] | select((.id | tostring) == $rid)) // {id: 0, created_at: $now}) as $self
            | [$runs[] | select([.created_at, .id] < [$self.created_at, $self.id])] as $earlier
            | [$earlier[] | select(.conclusion == "success")] as $ok
            | if ($ok | length) > 0 then "\($ok | max_by(.created_at) | .created_at) success"
              else "\([$earlier[], $self] | min_by(.created_at) | .created_at) none" end
        else empty end' 2>/dev/null) || return 2
    read -r from basis <<<"$picked"
    epoch=$(date -u -d "$from" +%s 2>/dev/null) || return 2
    if [ "$basis" = none ]; then
        from=$(date -u -d "@$((epoch - 7 * 86400))" +%Y-%m-%dT%H:%M:%SZ) || return 2
    fi
    printf '%s %s\n' "$from" "$basis"
}
