#!/usr/bin/env bash
# =====================================================================
# ECS のサービスが、渡したタスク定義の版に入れ替わるまで待ち、合否を決める(backend-deploy.yaml から実行)
#
# 次の3つがそろったら 0 で終わる。
#   - 最新のデプロイ(status が PRIMARY)が、渡したタスク定義を使っている
#   - そのデプロイが完了した(rolloutState が COMPLETED)。前の版のデプロイも残っていない
#   - 動いているタスクの数が、求める数と同じである
# 渡したタスク定義のデプロイが失敗したときと、ECS が元の版に戻したとき(サービスの
# deployment_circuit_breaker の rollback)は、分かった時点で 1 で終わる(#1067)。
# 制限の時間のうちに3つがそろわないときも、1 で終わる。
#
# なぜ aws ecs wait services-stable を使わないか(#1221):
#   このコマンドは、タスクの数がそろうと待つのを終え、rolloutState を見ない。rolloutState は、タスクの数が
#   そろったあとに COMPLETED になることがあるので、直後に1回だけ読むと、新しい版が動いていても失敗と読み違える。
#   また、10分で打ち切るので、それより遅れて完了した入れ替えも失敗になる。
#   https://docs.aws.amazon.com/cli/latest/reference/ecs/wait/services-stable.html
#   rolloutState の意味: https://docs.aws.amazon.com/AmazonECS/latest/APIReference/API_Deployment.html
#
# サービスを更新した直後の応答には、渡したタスク定義のデプロイがまだ載らないことがある。そのため、
# 最新のデプロイが別のタスク定義を使っていても、渡したタスク定義のデプロイを一度も見ていない間は待つ。
#
# テスト: .github/scripts/tests/test-wait-ecs-deployment.sh
# 使い方: wait-ecs-deployment.sh <クラスター> <サービス> <タスク定義の ARN>
#   AWS の認証には ecs:DescribeServices の権限が要る。
#   ECS_WAIT_INTERVAL(問い合わせの間隔の秒)と ECS_WAIT_LIMIT(制限の秒)は、テストが短くするために変えられる
# =====================================================================
set -uo pipefail

if [ $# -ne 3 ] || [ -z "$1" ] || [ -z "$2" ] || [ -z "$3" ]; then
    echo "::error::wait-ecs-deployment: 引数は、クラスター、サービス、タスク定義の ARN の3つです"
    exit 2
fi
cluster="$1" service="$2" expected="$3"
interval="${ECS_WAIT_INTERVAL:-15}"
limit="${ECS_WAIT_LIMIT:-1200}"

# 「動いている数 求める数 デプロイの数 最新のデプロイのタスク定義 その rolloutState 渡したタスク定義の rolloutState」を
# 1行で出す。無い値は - にする。サービスが無い応答は、読めなかったものとして失敗にする
read_service() {
    aws ecs describe-services --cluster "$cluster" --services "$service" --output json |
        jq -r --arg expected "$expected" '
            .services[0]
            | if . == null then error("サービスがありません") else . end
            | (.deployments // []) as $deployments
            | ([$deployments[] | select(.status == "PRIMARY")][0]) as $primary
            | ([$deployments[] | select(.taskDefinition == $expected)][0]) as $new
            | "\(.runningCount) \(.desiredCount) \($deployments | length) \($primary.taskDefinition // "-") \($primary.rolloutState // "-") \($new | if . == null then "-" else .rolloutState // "UNKNOWN" end)"'
}

echo "新しい版のタスク定義: ${expected}"
seen=false
while :; do
    if state=$(read_service); then
        read -r running desired deployments primary rollout new_rollout <<<"$state"
        echo "動いているタスク: ${running}/${desired} デプロイの数: ${deployments} 最新のデプロイ: ${primary} (${rollout})"

        if [ "$new_rollout" = FAILED ]; then
            echo "::error::新しい版のデプロイが失敗しました。ECS は、サービスを元の版に戻します。"
            exit 1
        fi
        if [ "$primary" = "$expected" ]; then
            seen=true
            if [ "$rollout" = COMPLETED ] && [ "$deployments" -eq 1 ] && [ "$running" -eq "$desired" ]; then
                echo "新しい版への入れ替えが完了しました。"
                exit 0
            fi
        elif [ "$seen" = true ]; then
            echo "::error::新しい版が動いていません。ECS が、サービスを元の版に戻した可能性があります。"
            exit 1
        fi
    else
        state="(サービスの状態を読めませんでした)"
        echo "::warning::サービスの状態を読めませんでした。${interval}秒あとに読み直します。"
    fi
    if [ "$SECONDS" -ge "$limit" ]; then
        echo "::error::新しい版への入れ替えが、${limit}秒のうちに完了しませんでした。最後に読んだ状態: ${state}"
        exit 1
    fi
    sleep "$interval"
done
