#!/usr/bin/env bash
# =====================================================================
# setup.sh(脆弱性の審査の、PC の準備)の自動テスト
#
# 実行: bash .claude/scripts/vuln-review/tests/test-setup.sh
# 前提: bash・git・ssh-keygen・perl(JSON::PP・Digest::SHA)
# PC の審査のフォルダは、KP_VULN_REVIEW_HOME で一時のフォルダにする。gh は偽のプログラムに置き換えるので、ネットワークを使わない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SETUP="$(dirname "$TESTS_DIR")/setup.sh"
ROOT="$(cd "$TESTS_DIR/../../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
CASE_HOOK=show_case
export LC_ALL=C

# 偽の gh を置くフォルダ。auth status は、GH_LOGGED_IN が 1 のときだけ成功する
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ "$1 $2" = "auth status" ] && [ "${GH_LOGGED_IN:-1}" = 1 ] && exit 0
echo "偽の gh: 想定していない呼び出しです: $*" >&2
exit 1
EOF
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

# 一覧の1行の形
SHAPE='^developer-pc-1 namespaces="keirekipro-vuln-review" ssh-ed25519 [A-Za-z0-9+/]{68}$'

# 使い方: run_setup <PC の審査のフォルダ> [引数…]   標準出力を $WORK/out、標準エラーを $WORK/err に書き、終了コードを返す
run_setup() {
    local home="$1"
    shift
    KP_VULN_REVIEW_HOME="$home" bash "$SETUP" "$@" >"$WORK/out" 2>"$WORK/err"
}

if want "初めての準備で、鍵を作り、一覧に足す1行を出す"; then
    home="$WORK/first"
    rc=0
    run_setup "$home" developer pc-1 || rc=$?
    expect_eq "終了コード" "$rc" 0
    expect_eq "鍵の組と名前がある" "$([ -f "$home/key" ] && [ -f "$home/key.pub" ] && cat "$home/name")" "developer-pc-1"
    if [ "$(wc -l <"$WORK/out" | tr -d ' ')" = 1 ] && grep -Eq "$SHAPE" "$WORK/out"; then
        ok "標準出力は、一覧の形の1行だけである"
    else
        ng "標準出力が一覧の形の1行ではありません: [$(cat "$WORK/out")]"
    fi
    expect_eq "1行の鍵は、作った公開鍵である" "$(cut -d' ' -f3,4 "$WORK/out")" "$(cut -d' ' -f1,2 "$home/key.pub")"
    if (cd "$home" && ssh-keygen -y -P '' -f key >/dev/null 2>&1); then
        ok "鍵に合い言葉が無い"
    else
        ng "鍵を合い言葉なしで読めません"
    fi
    # 作った1行の鍵で、審査の名前空間の署名を検証できる
    cp "$WORK/out" "$WORK/signers"
    printf 'm\n' >"$WORK/message"
    (cd "$home" && ssh-keygen -Y sign -f key -n keirekipro-vuln-review <"$WORK/message" >"$WORK/message.sig" 2>/dev/null)
    if (cd "$WORK" && ssh-keygen -Y verify -f signers -I developer-pc-1 -n keirekipro-vuln-review -s message.sig <message >/dev/null 2>&1); then
        ok "出した1行で、鍵の署名を検証できる"
    else
        ng "出した1行で、鍵の署名を検証できません"
    fi
fi

if want "2回目は鍵を作り直さず、同じ1行を出す"; then
    home="$WORK/again"
    run_setup "$home" developer pc-1
    cp "$WORK/out" "$WORK/first-line"
    cp "$home/key" "$WORK/first-key"
    rc=0
    run_setup "$home" developer pc-1 || rc=$?
    expect_eq "2回目の終了コード" "$rc" 0
    expect_eq "2回目も同じ1行を出す" "$(cat "$WORK/out")" "$(cat "$WORK/first-line")"
    if cmp -s "$home/key" "$WORK/first-key"; then ok "鍵を作り直さない"; else ng "鍵が作り直されました"; fi
fi

if want "道具が足りないと、道具の名前を出して終わる"; then
    home="$WORK/tools"
    # 古い git と、-Y を使えない ssh-keygen を、PATH の先頭に置く。ほかの呼び出しは本物に渡す
    mkdir -p "$WORK/oldbin"
    real_git=$(command -v git)
    real_keygen=$(command -v ssh-keygen)
    cat >"$WORK/oldbin/git" <<EOF
#!/usr/bin/env bash
[ "\$1" = --version ] && { echo "git version 2.39.1"; exit 0; }
exec "$real_git" "\$@"
EOF
    cat >"$WORK/oldbin/ssh-keygen" <<EOF
#!/usr/bin/env bash
for a in "\$@"; do [ "\$a" = -Y ] && { echo "ssh-keygen: illegal option -- Y" >&2; exit 1; }; done
exec "$real_keygen" "\$@"
EOF
    chmod +x "$WORK/oldbin/git" "$WORK/oldbin/ssh-keygen"
    rc=0
    PATH="$WORK/oldbin:$PATH" GH_LOGGED_IN=0 run_setup "$home" developer pc-1 || rc=$?
    expect_eq "終了コード" "$rc" 1
    for tool in "git 2.45 以上" "ssh-keygen" "gh(GitHub CLI)"; do
        if grep -qF -- "$tool" "$WORK/err"; then ok "足りない道具として「$tool」を出す"; else ng "「$tool」が出ません: [$(cat "$WORK/err")]"; fi
    done
    expect_eq "標準出力に何も出さない" "$(cat "$WORK/out")" ""
    expect_eq "鍵を作らない" "$([ -e "$home/key" ] && echo ある)" ""
fi

if want "名前の形が違うと、鍵を作らずに終わる"; then
    i=0
    for args in "developer PC-1" "developer pc_1" "developer $(printf 'a%.0s' $(seq 1 33))" "admin pc-1" "developer"; do
        i=$((i + 1))
        home="$WORK/name-$i"
        rc=0
        # shellcheck disable=SC2086 # 引数の並びを空白で分けて渡す
        run_setup "$home" $args || rc=$?
        expect_eq "[$args] の終了コード" "$rc" 1
        expect_eq "[$args] で鍵を作らない" "$([ -e "$home" ] && echo ある)" ""
    done
fi

finish_tests
