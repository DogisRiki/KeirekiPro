#!/bin/bash
# =====================================================================
# .claude/scripts/ops/admin-role.sh(管理者の役割を変えるスクリプト)のテスト
#
# 実行: bash .claude/scripts/ops/tests/test-admin-role.sh
# PATH の先頭に偽の aws を置く。本物の AWS には触れない。
# =====================================================================
set -u

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/admin-role.sh"
TMP_ROOT=$(mktemp -d) || exit 1
trap 'rm -r "${TMP_ROOT:?}"' EXIT
export OPS_LOG_INTERVAL=0
mkdir -p "$TMP_ROOT/bin"

cat >"$TMP_ROOT/bin/aws" <<'AWS'
#!/bin/bash
d="$FAKE_AWS_DIR"
all=$(printf '%s ' "$@" | tr -d '\r\n')
printf '%s\n' "$all" >>"$d/calls.txt"
case "$1 ${2:-}" in
    "sts get-caller-identity") cat "$d/arn" ;;
    "login ") [ ! -f "$d/arn.after" ] || mv "$d/arn.after" "$d/arn" ;;
    "ecs describe-services")
        case "$all" in
            *networkConfiguration*) printf '{"awsvpcConfiguration": {\r\n"subnets": ["subnet-1"]}}\r\n' ;;
            *) printf 'arn:aws:ecs:r:1:task-definition/keirekipro-backend-task:7\r\n' ;;
        esac
        ;;
    "ecs run-task")
        [ ! -f "$d/run-fails" ] || exit 1
        while [ $# -gt 0 ]; do
            [ "$1" != --overrides ] || printf '%s' "$2" >"$d/overrides.txt"
            shift
        done
        printf 'arn:aws:ecs:r:1:task/keirekipro-cluster/abc123\r\n'
        ;;
    "ecs wait") [ ! -f "$d/wait-fails" ] || exit 255 ;;
    "ecs describe-tasks")
        # 本物の aws は、欄が無いとき、[exitCode] の形で頼まれたときだけ None を出す
        case "$all" in *".[exitCode]"*) cat "$d/exit" ;; *) grep -v None "$d/exit" ;; esac
        ;;
    "logs filter-log-events")
        case "$all" in *"/ecs/keirekipro-backend "*"ecs/keirekipro-backend/abc123"*) ;; *) exit 1 ;; esac
        pattern="${all#*--filter-pattern }"
        cat "$d/log.${pattern%% *}" 2>/dev/null || echo '[]'
        ;;
    *) exit 9 ;;
esac
AWS
chmod +x "$TMP_ROOT/bin/aws"
export PATH="$TMP_ROOT/bin:$PATH"

# shellcheck source=.claude/scripts/tests/lib-check.sh
. "$(dirname "$0")/../../tests/lib-check.sh"
# 失敗の原因が分かるように、admin-role.sh の出力も表示する
ng() { fail=$((fail + 1)); printf 'NG   %s\n     出力: %s\n' "$1${2:+ ($2)}" "$OUT"; }
# lib-check.sh の has と違い、admin-role.sh の出力から探す: has <名前> <含むはずの文字列>
has() { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else ng "$1"; fi; }
calls() { grep -c -- "$1" "$FAKE_AWS_DIR/calls.txt" 2>/dev/null || true; }

ADMIN_ARN=arn:aws:sts::1:assumed-role/keirekipro-admin-role/me
case_no=0
# 前のテストの記録が混ざらないように、テストごとに新しいフォルダを使う
new_case() {
    case_no=$((case_no + 1))
    export FAKE_AWS_DIR="$TMP_ROOT/case-$case_no"
    mkdir "$FAKE_AWS_DIR"
    echo "$ADMIN_ARN" >"$FAKE_AWS_DIR/arn"
    echo 0 >"$FAKE_AWS_DIR/exit"
}
# 使い方: run <grant か revoke> <メールアドレス>
run() {
    OUT=$(printf '%s\n' "$2" | bash "$SCRIPT" "$1" 2>&1)
    RC=$?
}
log() { printf '%s' "$2" >"$FAKE_AWS_DIR/log.$1"; } # <出来事の名前> <中身>

new_case
log admin_granted '["{\"msg\":\"admin_granted\",\"granted\":true,\"mail_sent\":true}"]'
run grant user@example.com
check "grant: 0 で終わる" "$RC" 0
check "grant: アプリに渡す引数" "$(cat "$FAKE_AWS_DIR/overrides.txt")" \
    '{"containerOverrides":[{"name":"keirekipro-backend","command":["grant-admin","user@example.com"]}]}'
has "grant: メールを送れたことを書く" "知らせるメールを送りました"
check "grant: 切り替え済みならログインし直さない" "$(calls '^login')" 0
check "grant: 本番を変えるのは管理のプロファイルで行う" "$(calls 'ecs run-task.*--profile keirekipro-admin')" 1
if grep -qF user@example.com <<<"$OUT"; then ng "メールアドレスを出力に書かない"; else ok "メールアドレスを出力に書かない"; fi

new_case
log admin_granted '["{\"granted\":true,\"mail_sent\":false}"]'
run grant user@example.com
has "メールを送れなかったときは、本人に伝えるよう書く" "知らせるメールを送れませんでした"

new_case
log admin_granted '["{\"granted\":false,\"mail_sent\":false}"]'
run grant user@example.com
has "すでに管理者のときは、何も変わっていないと書く" "何も変わっていません"

new_case
run grant user@example.com
check "ログが届かなくても、役割を変えたことは伝える" "$RC" 0
has "ログが届かなければ、メールを送れたかを読めなかったと書く" "メールを送れたかを読めませんでした"

new_case
log admin_revoked '["{\"revoked\":true,\"mail_sent\":true}"]'
run revoke user@example.com
check "revoke: アプリに渡す引数" "$(cat "$FAKE_AWS_DIR/overrides.txt")" \
    '{"containerOverrides":[{"name":"keirekipro-backend","command":["revoke-admin","user@example.com"]}]}'
has "revoke: 役割を外したと書く" "管理者の役割とパスキーを外しました"

for shape in '["{\"error.message\":\"利用者が居ない\"}"]' '["{\"error\":{\"message\":\"利用者が居ない\"}}"]'; do
    new_case
    echo 1 >"$FAKE_AWS_DIR/exit"
    log grant_admin_failed "$shape"
    run grant user@example.com
    check "役割を変えられなければ 1 で終わる" "$RC" 1
    has "役割を変えられなかった理由を書く" "理由: 利用者が居ない"
done

new_case
echo None >"$FAKE_AWS_DIR/exit"
run grant user@example.com
check "アプリが起動できなければ 1 で終わる" "$RC" 1
has "アプリが起動できなければ、役割は変わっていないと書く" "起動できませんでした"

for code in "" 137; do
    new_case
    echo "$code" >"$FAKE_AWS_DIR/exit"
    run grant user@example.com
    check "結果を読めないか途中で止められたら 1 で終わる(${code:-空})" "$RC" 1
    has "結果を読めないか途中で止められたら、分からないと書く(${code:-空})" "役割が変わったかは分かりません"
done

new_case
touch "$FAKE_AWS_DIR/wait-fails"
run grant user@example.com
check "終わったかを確かめられなければ 1 で終わる" "$RC" 1
has "終わったかを確かめられなければ、分からないと書く" "役割が変わったかは分かりません"

new_case
touch "$FAKE_AWS_DIR/run-fails"
run grant user@example.com
has "動かせなければ、役割は変えていないと書く" "動かせませんでした"

new_case
echo arn:aws:sts::1:assumed-role/developer/me >"$FAKE_AWS_DIR/arn"
echo "$ADMIN_ARN" >"$FAKE_AWS_DIR/arn.after"
run grant user@example.com
check "切り替えていなければ、ログインしてから続ける" "$RC/$(calls '^login')" 0/1

new_case
: >"$FAKE_AWS_DIR/arn"
run grant user@example.com
check "切り替えられなければ、本番のアプリを動かさない" "$RC/$(calls 'run-task')" 1/0

for email in "" "user" 'a"b@example.com' 'a b@example.com' 'a\b@example.com'; do
    new_case
    run grant "$email"
    # 1回も aws を呼ばないので、記録のファイルが無い
    check "メールアドレスの形でなければ、AWS に触れない: ${email}" "$RC/$([ -e "$FAKE_AWS_DIR/calls.txt" ] && echo 触れた || echo 触れない)" "1/触れない"
done

new_case
run other user@example.com
check "呼び方の誤りは 64 で終わる" "$RC" 64

finish_tests
