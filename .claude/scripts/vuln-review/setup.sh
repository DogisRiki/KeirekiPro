#!/usr/bin/env bash
# =====================================================================
# 脆弱性の審査の、PC の準備
#
# 使い方: bash .claude/scripts/vuln-review/setup.sh <owner か developer> <PC の名前>
#   開発者が、自分の PC で1回だけ動かす。Windows では Git Bash、macOS と Linux ではターミナルで、同じコマンドを使う。
#   1. git 2.45 以上、ssh-keygen の -Y sign、perl の JSON::PP と Digest::SHA、gh のログインを調べる
#   2. PC の審査のフォルダ(~/.keirekipro/vuln-review/)を作り、合い言葉の無い ed25519 の鍵を作る
#   3. 試しの文に署名し、検証できることを確かめる
#   4. 所有者が認めた PC の一覧(.github/vuln-review/allowed_signers)に足す1行を、標準出力に出す
#   一覧のファイルは書き換えない。もう一度動かしたときは、鍵を作り直さずに、同じ1行を出す。
#
#   PC の名前は、英小文字と数字とハイフンで、32文字までにする。
#   足りない道具があるときと、引数の形が違うときは、理由を標準エラーに出して終了コード1で終わる。
#
# テスト: .claude/scripts/vuln-review/tests/test-setup.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

# shellcheck source=.claude/scripts/vuln-review/lib.sh
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

die() {
    echo "setup: $1" >&2
    exit 1
}

usage="使い方: bash .claude/scripts/vuln-review/setup.sh <owner か developer> <PC の名前>"
[ "$#" -eq 2 ] || die "$usage"
case "$1" in owner | developer) ;; *) die "1つ目の引数は owner か developer にしてください。$usage" ;; esac
[[ "$2" =~ ^[a-z0-9-]{1,32}$ ]] || die "PC の名前は、英小文字と数字とハイフンで、32文字までにしてください: $2"
NAME="$1-$2"

# --- 1. 道具を調べる ---------------------------------------------------------------

missing=""
need() { missing="$missing  - $1"$'\n'; }

if version=$(git --version 2>/dev/null) && [[ "$version" =~ ^git\ version\ ([0-9]+)\.([0-9]+) ]]; then
    if [ "${BASH_REMATCH[1]}" -lt 2 ] || { [ "${BASH_REMATCH[1]}" -eq 2 ] && [ "${BASH_REMATCH[2]}" -lt 45 ]; }; then
        need "git 2.45 以上(今の版: $version)"
    fi
else
    need "git 2.45 以上"
fi

# ssh-keygen が -Y sign を使えるかは、一時の鍵で実際に署名して確かめる
CHECK=$(mktemp -d) || die "一時フォルダを作れません"
trap 'rm -rf "$CHECK"' EXIT
if ! (cd "$CHECK" && ssh-keygen -q -t ed25519 -N '' -C '' -f check </dev/null >/dev/null 2>&1 &&
    echo check | ssh-keygen -Y sign -f check -n "$VR_NAMESPACE" >/dev/null 2>&1); then
    need "ssh-keygen(OpenSSH 8.2 以上。-Y sign を使います)"
fi

perl -MJSON::PP -e 1 >/dev/null 2>&1 || need "perl の JSON::PP"
perl -MDigest::SHA -e 1 >/dev/null 2>&1 || need "perl の Digest::SHA"
gh auth status >/dev/null 2>&1 || need "gh(GitHub CLI)。入れたあとに gh auth login でログインしてください"

if [ -n "$missing" ]; then
    {
        echo "setup: 足りない道具があります。次の道具を入れてから、もう一度動かしてください。"
        printf '%s' "$missing"
    } >&2
    exit 1
fi

# --- 2. 鍵を作る -------------------------------------------------------------------

HOME_DIR=$(vr_home)
mkdir -p "$HOME_DIR" || die "PC の審査のフォルダを作れません: $HOME_DIR"
chmod 700 "$HOME_DIR" 2>/dev/null
if [ ! -f "$HOME_DIR/key" ]; then
    rm -f "$HOME_DIR/key.pub"
    # Windows の ssh-keygen は /c で始まるパスを読めないので、フォルダに移って名前だけを渡す
    (cd "$HOME_DIR" && ssh-keygen -q -t ed25519 -N '' -C "$NAME" -f key </dev/null >/dev/null) ||
        die "鍵を作れません: $HOME_DIR/key"
elif [ ! -f "$HOME_DIR/key.pub" ]; then
    (cd "$HOME_DIR" && ssh-keygen -y -f key >key.pub) || die "公開鍵を作れません: $HOME_DIR/key.pub"
fi
chmod 600 "$HOME_DIR/key" 2>/dev/null
printf '%s\n' "$NAME" >"$HOME_DIR/name" || die "名前を書けません: $HOME_DIR/name"

read -r key_type key_body _ <"$HOME_DIR/key.pub" || die "公開鍵を読めません: $HOME_DIR/key.pub"
key_body=${key_body%$'\r'}
[ "$key_type" = ssh-ed25519 ] || die "PC の審査のフォルダの鍵が ed25519 ではありません: $HOME_DIR/key"
LINE="$NAME namespaces=\"$VR_NAMESPACE\" $key_type $key_body"
[[ "$LINE" =~ $VR_SIGNER_SHAPE ]] || die "一覧の1行の形を作れません: $LINE"

# --- 3. 試しの文に署名し、検証する -------------------------------------------------

printf '%s\n' "$LINE" >"$CHECK/signers"
signature=$(printf 'setup check\n' | vr_sign) || die "試しの文に署名できません"
{
    echo '-----BEGIN SSH SIGNATURE-----'
    printf '%s\n' "$signature" | fold -w 70
    echo '-----END SSH SIGNATURE-----'
} >"$CHECK/signature"
printf 'setup check\n' >"$CHECK/message"
(cd "$CHECK" && ssh-keygen -Y verify -f signers -I "$NAME" -n "$VR_NAMESPACE" -s signature <message >/dev/null 2>&1) ||
    die "試しの文の署名を検証できません"

# --- 4. 一覧に足す1行を出す -------------------------------------------------------

echo "setup: 準備ができました。次の1行を、所有者が認めた PC の一覧($VR_SIGNERS_PATH)に足す必要があります。" >&2
printf '%s\n' "$LINE"
