#!/bin/bash
# =====================================================================
# .claude/scripts/ship/list-approval-prs.sh(所有者の承認を待っている PR を出力するスクリプト)のテスト
#
# 実行: bash .claude/scripts/ship/tests/test-list-approval-prs.sh
# PATH の先頭にテスト用の gh を置き、返す内容を差し替える。実際の GitHub には接続しない。
# 承認待ちのゲートの検査の名前は、リポジトリの .github/audit/required-checks.json から読む。
# 前提: bash・perl(JSON::PP)。ホストの Git Bash からも Linux からも実行できる。
# =====================================================================
set -u

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/list-approval-prs.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
export FAKE_GH_DIR="$TMP_ROOT/fixture"
mkdir -p "$TMP_ROOT/bin" "$FAKE_GH_DIR"

# テスト用の gh: 「pr list」は list、「pr checks N」は checks.N、「api」は、コメントなら comments.N、
# ruleset なら rules を出力する。rules が無ければ、必須の検査が無い ruleset を出力する。
# ファイルが無ければ失敗する。checks.N が NONE なら、検査が一覧に無いときの gh の文を標準エラーに出力する
cat >"$TMP_ROOT/bin/gh" <<'GH'
#!/bin/bash
case "$1 ${2:-}" in
    "pr list") file=list ;;
    "pr checks") file="checks.$3" ;;
    *rules/branches/main\?*) file=rules; [ -e "$FAKE_GH_DIR/rules" ] || { echo '[]'; exit 0; } ;;
    api*) n=${3#*issues/}; file="comments.${n%/comments}" ;;
    *) exit 9 ;;
esac
body=$(cat "$FAKE_GH_DIR/$file" 2>/dev/null) || { echo "HTTP 502" >&2; exit 1; }
if [ "$body" = NONE ]; then
    echo "no required checks reported on the 'x' branch" >&2
    exit 1
fi
printf '%s' "$body"
# 実際の gh も、失敗した検査か結果が出ていない検査があると0以外で終了する
case "$body" in *'"fail"'* | *'"pending"'*) exit 8 ;; esac
GH
chmod +x "$TMP_ROOT/bin/gh"
export PATH="$TMP_ROOT/bin:$PATH"
[ "$(command -v gh)" = "$TMP_ROOT/bin/gh" ] || { echo "テスト用の gh が PATH の先頭に無い"; exit 1; }

pass=0
fail=0

put() { printf '%s' "$2" >"$FAKE_GH_DIR/$1"; } # <ファイル> <内容>

pr() { # <番号> [<reviewDecision>] [<mergeStateStatus>] [<ブランチ>] [<下書きか>] [<タイトル>]
    printf '{"number":%s,"title":"%s","url":"https://example.test/pull/%s","headRefName":"%s","baseRefName":"main","isDraft":%s,"reviewDecision":"%s","mergeStateStatus":"%s"}' \
        "$1" "${6:-タイトル$1}" "$1" "${4:-feat/x}" "${5:-false}" "${2:-}" "${3:-BLOCKED}"
}

checks() { # <番号> <検査=結果>...
    local n="$1" out='' c
    shift
    for c in "$@"; do out="$out${out:+,}{\"name\":\"${c%=*}\",\"bucket\":\"${c#*=}\"}"; done
    put "checks.$n" "[$out]"
}

rules() { # <必須の検査>...
    local out='' c
    for c in "$@"; do out="$out${out:+,}{\"context\":\"$c\"}"; done
    put rules "[{\"type\":\"deletion\"},{\"type\":\"required_status_checks\",\"parameters\":{\"required_status_checks\":[$out]}}]"
}

line() { printf '%s\thttps://example.test/pull/%s\t%s\t%s' "$1" "$1" "${2:--}" "${3:-タイトル$1}"; } # <番号> [<screen>] [<タイトル>]

expect() { # <テスト名> <終了コード> <標準出力>
    local out code
    out=$(bash "$SCRIPT" 2>"$TMP_ROOT/err")
    code=$?
    if [ "$code" = "$2" ] && [ "$out" = "$3" ] && { [ "$2" = 0 ] || [ -s "$TMP_ROOT/err" ]; }; then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$1"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s(終了コード %s、出力: %s、標準エラー: %s)\n' "$1" "$code" "$out" "$(cat "$TMP_ROOT/err")"
    fi
    rm -rf "${FAKE_GH_DIR:?}"/*
}

put list '[]'
expect '開いている PR が無いときは何も出力しない' 0 ''

put list "[$(pr 1 REVIEW_REQUIRED),$(pr 2)]"
checks 1 ci=pass gate-weakening=pass
checks 2 ci=pass gate-weakening=fail
expect 'CODEOWNERS の承認待ちと、ゲートの検査の失敗を出力する' 0 "$(line 1)
$(line 2)"

put list "[$(pr 3)]"
checks 3 ci=pass pre-merge-check=fail
expect '画面を確認する PR に screen を付ける' 0 "$(line 3 screen)"

put list "[$(pr 4),$(pr 5 APPROVED),$(pr 6 REVIEW_REQUIRED),$(pr 7 REVIEW_REQUIRED)]"
checks 4 ci=pass gate-weakening=pass
checks 5 ci=skipping gate-weakening=pass
checks 6 ci=pending gate-weakening=fail
checks 7 ci=fail gate-weakening=fail
expect '承認が不要な PR、結果が出ていない PR、ほかの検査が失敗した PR は出力しない' 0 ''

put list "[$(pr 8 REVIEW_REQUIRED DIRTY),$(pr 9 REVIEW_REQUIRED BLOCKED canary/gate-x),$(pr 10 REVIEW_REQUIRED BLOCKED feat/x true)]"
expect '競合した PR、検査の確認用の PR、下書きの PR は出力しない' 0 ''

put list "[$(pr 11),$(pr 12)]"
checks 11 dependency-cooldown=fail
checks 12 dependency-cooldown=fail
put comments.11 ''
put comments.12 '991'
expect '72時間の待ちの失敗は、記録のコメントがある PR だけを出力する' 0 "$(line 12)"

put list "[$(pr 13 REVIEW_REQUIRED),$(pr 14 REVIEW_REQUIRED)]"
checks 14 ci=pass
expect '検査を読めない PR があるときは、読めた PR を出力して1で終了する' 1 "$(line 14)"

put list "[$(pr 15)]"
checks 15 dependency-cooldown=fail
expect 'コメントを読めないときは1で終了する' 1 ''

put list "[$(pr 16 REVIEW_REQUIRED)]"
put checks.16 NONE
expect '検査がまだ一覧に無い PR は、結果が出ていない PR と同じに扱う' 0 ''

put list "[$(pr 19 REVIEW_REQUIRED),$(pr 20 REVIEW_REQUIRED)]"
rules ci codeql-complete
checks 19 ci=pass
checks 20 ci=pass codeql-complete=pass
expect '必須の検査の一部がまだ一覧に無い PR は出力しない' 0 "$(line 20)"

put list "[$(pr 21 REVIEW_REQUIRED)]"
checks 21 ci=pass
put rules 'not json'
expect '必須の検査の名前を読めないときは1で終了する' 1 ''

put list "[$(pr 17 REVIEW_REQUIRED)]"
put checks.17 'not json'
expect '検査の結果が JSON でないときは1で終了する' 1 ''

put list "[$(pr 18 REVIEW_REQUIRED BLOCKED feat/x false '日本語\tと 空白  の名前')]"
checks 18 ci=pass
expect 'タイトルのタブを空白に置き換える' 0 "$(line 18 - '日本語 と 空白  の名前')"

expect 'PR の一覧を読めないときは1で終了する' 1 ''

printf '合計: ok=%d FAIL=%d\n' "$pass" "$fail"
[ "$fail" = 0 ]
