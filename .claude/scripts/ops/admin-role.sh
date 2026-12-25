#!/bin/bash
# =====================================================================
# 本番の利用者を管理者にする。または、パスキーをすべて失くした管理者から、役割と失くしたパスキーを外す
#
# 使い方(本番を操作できる開発者が、自分のターミナルで打つ。Windows の PowerShell でも同じ):
#   bash .claude/scripts/ops/admin-role.sh grant
#   bash .claude/scripts/ops/admin-role.sh revoke
#
# メールアドレスは、打った人に尋ねる。引数で受け取ると、コマンドを用意した Claude の会話に残るためである。
# 本番のアプリを1回だけ別に動かして役割を変えるので、数分かかる。
#
# 終了コード: 0 は役割を変え終わった(すでにその役割だったときを含む)、1 は変えられなかったか確かめられなかった、64 は呼び方の誤り
#
# テスト: .claude/scripts/ops/tests/test-admin-role.sh
# 前提: bash と perl(JSON::PP)と aws。keirekipro-admin のプロファイル。
# =====================================================================
set -u
# Git Bash は「/ecs/…」の形の引数を Windows のパスに書き換えるので、止める
export MSYS2_ARG_CONV_EXCL='*' MSYS_NO_PATHCONV=1

usage() {
    echo "使い方: bash .claude/scripts/ops/admin-role.sh grant または revoke" >&2
    exit 64
}
die() {
    printf '%s\n' "$*" >&2
    exit 1
}

[ $# -eq 1 ] || usage
case "$1" in
    grant) command=grant-admin done_event=admin_granted failed_event=grant_admin_failed changed_key=granted ;;
    revoke) command=revoke-admin done_event=admin_revoked failed_event=revoke_admin_failed changed_key=revoked ;;
    *) usage ;;
esac

REGION=ap-northeast-1
CLUSTER=keirekipro-cluster
SERVICE=keirekipro-backend-service
CONTAINER=keirekipro-backend
LOG_GROUP=/ecs/keirekipro-backend
ADMIN_PROFILE=keirekipro-admin
# ログが届くのを待つ間隔(秒)。テストが短くするために変えられる
interval="${OPS_LOG_INTERVAL:-5}"

read_aws() { aws "$@" --region "$REGION" | tr -d '\r'; }

is_admin() {
    case "$(aws sts get-caller-identity --profile "$ADMIN_PROFILE" --query Arn --output text 2>/dev/null)" in
        *:assumed-role/keirekipro-admin-role/*) return 0 ;;
    esac
    return 1
}

printf '利用者のメールアドレスを、登録したときと大文字と小文字まで同じに入れてください: '
IFS= read -r email || die "メールアドレスを読めませんでした。"
email="${email%$'\r'}"
[[ "$email" =~ ^[^[:space:]\"\\]+@[^[:space:]\"\\]+$ ]] || die "メールアドレスの形ではありません。役割は変えていません。"

if ! is_admin; then
    echo "ブラウザで「新しいセッションにサインイン」を押して、AWS にログインしてください。"
    aws login || die "AWS にログインできませんでした。役割は変えていません。"
    is_admin || die "本番を変える権限に切り替えられませんでした。役割は変えていません。もう一度打ってログインし直しても同じなら、手動作業手順の 1.2.3 のプロファイルがあるかを確かめてください。"
fi

network=$(read_aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE" --query 'services[0].networkConfiguration' --output json) || network=""
definition=$(read_aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE" --query 'services[0].taskDefinition' --output text) || definition=""
case "$network" in "{"*) ;; *) die "本番のアプリの設定を読めませんでした。役割は変えていません。" ;; esac
case "$definition" in arn:*) ;; *) die "本番のアプリの設定を読めませんでした。役割は変えていません。" ;; esac

echo "本番のアプリを動かしています。数分かかります。"
task=$(read_aws ecs run-task --cluster "$CLUSTER" --task-definition "$definition" --launch-type FARGATE \
    --network-configuration "$network" \
    --overrides "{\"containerOverrides\":[{\"name\":\"${CONTAINER}\",\"command\":[\"${command}\",\"${email}\"]}]}" \
    --profile "$ADMIN_PROFILE" --query 'tasks[0].taskArn' --output text) || task=""
case "$task" in arn:*) ;; *) die "本番のアプリを動かせませんでした。役割は変えていません。" ;; esac
task_id="${task##*/}"

aws ecs wait tasks-stopped --cluster "$CLUSTER" --tasks "$task" --region "$REGION" ||
    die "アプリが終わったかを確かめられませんでした。役割が変わったかは分かりません。Claude に、タスク ${task_id} の結果を調べるよう頼んでください。"
code=$(read_aws ecs describe-tasks --cluster "$CLUSTER" --tasks "$task" \
    --query "tasks[0].containers[?name=='${CONTAINER}'].[exitCode]" --output text) || code=""

# 使い方: log_field <出来事の名前> <欄の名前>。ログの1行から、欄の値を出す。真偽の値は true か false で出す
log_field() {
    local i
    for i in 1 2 3 4 5 6; do
        [ "$i" -eq 1 ] || sleep "$interval"
        read_aws logs filter-log-events --log-group-name "$LOG_GROUP" \
            --log-stream-names "ecs/${CONTAINER}/${task_id}" --filter-pattern "$1" --query 'events[].message' --output json 2>/dev/null |
            perl -MJSON::PP -e '
                local $/; my $list = eval { JSON::PP::decode_json(<STDIN>) };
                exit 1 unless ref $list eq "ARRAY" && @$list;
                my $m = eval { JSON::PP->new->decode($list->[0]) };
                exit 1 unless ref $m eq "HASH";
                my $v = $m->{$ARGV[0]};
                if (!defined $v && $ARGV[0] =~ /^(\w+)\.(\w+)$/ && ref $m->{$1} eq "HASH") { $v = $m->{$1}{$2} }
                exit 1 unless defined $v;
                binmode STDOUT, ":utf8";
                print JSON::PP::is_bool($v) ? ($v ? "true" : "false") : $v;
            ' "$2" && return 0
    done
    return 1
}

case "$code" in
    0) ;;
    1)
        reason=$(log_field "$failed_event" error.message) || reason="理由のログを読めませんでした"
        die "役割を変えられませんでした。理由: ${reason}
このコマンドの結果を Claude に調べさせるときは、タスク ${task_id} の結果を見るよう頼んでください。"
        ;;
    # アプリが起動する前に止まると、終了コードが無い
    None)
        die "本番のアプリが起動できませんでした。役割は変わっていません。Claude に、タスク ${task_id} が止まった理由を調べるよう頼んでください。"
        ;;
    *)
        die "アプリの結果を確かめられませんでした。役割が変わったかは分かりません。Claude に、タスク ${task_id} の結果を調べるよう頼んでください。"
        ;;
esac

if [ "$1" = grant ]; then
    echo "管理者にしました。本人がパスキーでログインし直すと、管理の画面を開けます。"
else
    echo "管理者の役割とパスキーを外しました。"
fi
changed=$(log_field "$done_event" "$changed_key") || changed=""
mail=$(log_field "$done_event" mail_sent) || mail=""
if [ "$changed" = false ]; then
    echo "すでにその状態だったので、何も変わっていません。メールも送っていません。"
elif [ "$mail" = true ]; then
    echo "本人に、知らせるメールを送りました。"
elif [ "$mail" = false ]; then
    echo "本人に、知らせるメールを送れませんでした。役割が変わったことを、本人に直接伝えてください。"
else
    echo "メールを送れたかを読めませんでした。役割が変わったことを、本人に直接伝えてください。"
fi
echo "タスク: ${task_id}"
