#!/usr/bin/env bash
# =====================================================================
# push の前に、CI の dependency-cooldown と同じ判定を手元で流す(/ship-it の手順1が呼ぶ)
#
# 使い方: bash .claude/scripts/ship/pre-push-dependency-cooldown.sh [--base <コミット>]
#   作業フォルダの中で動かし、作業フォルダのファイル(まだ commit していない変更を含む)を調べる。
#   --base  比べる元のコミット。既定は git merge-base origin/main HEAD(PR の比べる先に当たる)
#
# CI の dependency-cooldown(.github/scripts/check-dependency-cooldown.sh)は、PR で増えた部品のうち、
# 公開から72時間経っていない版を、所有者が承認するまで赤にする。ここでは、増えた部品を pre-push-deps.pl で求め、
# 公開時刻を CI と同じ読み方で読む pre-push-cooldown.sh をコンテナの中で動かす。
# CI の脆弱性の警告による例外と所有者の承認は、ここでは見ない(72時間経っていない版はすべて止まったとする)。
#
# 終了コード: 0 = 通った / 1 = 止まった / 2 = 調べられなかった / 3 = 使い方の誤りか、調べる準備ができなかった
# 前提: bash・git・perl・docker。jq には依存しない。
# 問い合わせる先: index.golang.org(Go のモジュールの索引)と registry.npmjs.org。部品の名前と版を問い合わせに使う。
#   コンテナは、道具(bash・curl・jq・coreutils)を入れるために Alpine のパッケージの配布元にもつなぐ。
# =====================================================================
set -uo pipefail

# Windows の Git Bash が docker と git に渡す引数のパスを書き換えないようにする
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

ALPINE_IMAGE='docker.io/library/alpine:3.22@sha256:49340b346798875b5592e5d420241f2f9cfba5f47e62ebb1446a1b34734e898f'
COOLDOWN_HOURS=72
LABEL="dependency-cooldown(公開から${COOLDOWN_HOURS}時間)"

# shellcheck source=.claude/scripts/ship/lib-pre-push-deps.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib-pre-push-deps.sh" || exit 3

read_deps_args "$@" || exit 3
[ -f "$TOP/.github/scripts/lib-gomod-index.sh" ] || fail_setup ".github/scripts/lib-gomod-index.sh が無い"
find_added_deps "$LABEL" || exit 3

if ! docker run --rm -v "$TOP:/r:ro" -v "$TMP/w:/w" \
    -e COOLDOWN_HOURS="$COOLDOWN_HOURS" "$ALPINE_IMAGE" sh -c '
        apk add --no-cache -q bash curl jq coreutils >/dev/null 2>&1 || { echo "コンテナに道具を入れられない" >&2; exit 69; }
        exec bash /r/.claude/scripts/ship/pre-push-cooldown.sh /w/added.tsv /w/result.tsv /r/.github/scripts/lib-gomod-index.sh
    ' >"$TMP/docker.log" 2>&1 || [ ! -f "$TMP/w/result.tsv" ]; then
    echo "${LABEL}: 調べられなかった"
    tail -n 5 "$TMP/docker.log" | sed 's/^/  /'
    exit 2
fi

# 結果の1行は「種類<TAB>名前<TAB>版<TAB>young|old|unknown<TAB>公開時刻の秒<TAB>理由」
perl -MPOSIX -F'\t' -lane '
    BEGIN { $w = '"$COOLDOWN_HOURS"' * 3600 }
    sub t { strftime("%Y-%m-%d %H:%M UTC", gmtime($_[0])) }
    if ($F[3] eq "young") { push @y, sprintf("  - %s %s@%s: 公開 %s。入れられるのは %s から", @F[0..2], t($F[4]), t($F[4] + $w)) }
    elsif ($F[3] eq "unknown") { push @u, sprintf("  - %s %s@%s: %s", @F[0..2], $F[5]) }
    END {
        my $s = @y ? "止まった(公開から'"$COOLDOWN_HOURS"'時間経っていない版がある)" : @u ? "調べられなかった(公開時刻を読めない版がある)" : "通った";
        print "'"$LABEL"': $s";
        print for @y, @u;
        $? = @y ? 1 : @u ? 2 : 0;
    }' "$TMP/w/result.tsv"
