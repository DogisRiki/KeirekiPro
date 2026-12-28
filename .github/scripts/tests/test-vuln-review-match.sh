#!/usr/bin/env bash
# =====================================================================
# vuln-review-match.sh の自動テスト
#
# 一時のリポジトリに main と PR のブランチを作り、CI の記録を渡して、判定の結果を確認する。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/vuln-review-match.sh"
APP_TREE="$(dirname "$TESTS_DIR")/vuln-review-app-tree.pl"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

mkdir "$WORK/repo" && cd "$WORK/repo" || exit 1
git init -q -b main . || exit 1
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false
git config commit.gpgsign false

# 使い方: review   今の HEAD をレビューした CI の記録の行を出力する
review() { echo "$(git merge-base HEAD main) $(perl "$APP_TREE" HEAD)"; }

# 使い方: expect <名前> <期待する答え> [記録の行…]   今の HEAD と main を判定させる。答えは終了コードと合わせて比べる
expect() {
    local label="$1" want_answer="$2" got rc=0
    shift 2
    got=$(printf '%s\n' "$@" | bash "$SCRIPT" HEAD main 2>"$WORK/stderr") || rc=$?
    expect_eq "$label" "$rc $got" "0 $want_answer"
}

# 使い方: expect_failure <名前> <理由に含まれる語> <引数>…   終了コード2で終わり、標準出力に何も出さないこと
expect_failure() {
    local label="$1" reason="$2" got rc=0
    shift 2
    got=$(bash "$SCRIPT" "$@" </dev/null 2>"$WORK/stderr") || rc=$?
    if [ "$rc" -eq 2 ] && [ -z "$got" ] && grep -qF -- "$reason" "$WORK/stderr"; then
        ok "$label"
    else
        ng "${label}(終了コード: $rc 標準出力: [$got] 標準エラー: [$(cat "$WORK/stderr")])"
    fi
}

# 使い方: save <メッセージ>   作業フォルダの変更をすべてコミットする
save() { git add -A && git commit -q -m "$1"; }
# 使い方: edit <パス> <perl の式>   ファイルの全体を $_ に入れて書き換える。変わらなければ失敗にする
edit() {
    cp "$1" "$WORK/before"
    perl -0777 -i -pe "$2" "$1"
    if cmp -s "$WORK/before" "$1"; then ng "テストの準備: $1 が変わらない: $2"; fi
}

# main を最初のコミットに戻し、そこから PR のブランチを作る
start_pr() {
    git checkout -q -B main "$ROOT"
    git checkout -q -B pr
}

# 使い方: main_commit <パス> <perl の式>   main に変更を1つ足し、PR のブランチに戻る
main_commit() {
    git checkout -q main
    edit "$1" "$2"
    save 'main の変更'
    git checkout -q pr
}

merge_main() { git merge -q --no-edit main >/dev/null || ng "テストの準備: main を取り込めない"; }

mkdir -p backend/internal docs
cat >backend/internal/user.go <<'EOF'
package internal

func showUser(id string) error {
	user := find(id)
	log("show")
	count("show")
	trace("show")
	return render(user)
}

func deleteUser(id string) error {
	user := find(id)
	log("delete")
	count("delete")
	trace("delete")
	return remove(user)
}
EOF
printf 'package internal\n\nconst limit = 10\n' >backend/internal/limit.go
echo '手順' >docs/guide.md
save '最初のコミット' || exit 1
ROOT=$(git rev-parse HEAD)

# PR の変更: 権限の確認を showUser に足す
add_check() { edit backend/internal/user.go 's/func showUser.*\n\K/\tcheck(id)\n/'; }

if want doc_only; then
    start_pr
    edit docs/guide.md 's/\z/追記\n/'
    save '文書の変更'
    expect "文書だけの変更は、記録が無くても not-needed になる" not-needed
    main_commit backend/internal/limit.go 's/10/20/'
    expect "文書だけの変更は、記録が無くても not-needed になる: main だけがアプリのコードを変えたとき" not-needed
fi

if want delete_and_revert; then
    label="アプリのコードを消すだけの変更と、マージした変更の取り消しは、記録が無ければ missing になる"
    start_pr
    git rm -q backend/internal/limit.go
    save '消すだけの変更'
    expect "${label}: 消すだけの変更" missing
    start_pr
    main_commit backend/internal/limit.go 's/10/20/'
    git merge -q --ff-only main
    git revert --no-edit HEAD >/dev/null
    expect "${label}: 取り消し" missing
fi

if want matching_record; then
    label="コードに合う CI の記録は match になる"
    start_pr
    add_check
    save 'PR の変更'
    own=$(review)
    expect "$label" match "$own"
    expect "${label}: 読めない行と合わない記録が前にあるとき" match "$own 余り" "$ROOT $ROOT" "$own"
    expect "${label}: 合わない記録があとにあるとき" match "$own" "$ROOT $ROOT"
    expect "${label}: 行の終わりが CRLF のとき" match "$own"$'\r'
    rc=0
    got=$(printf '%s' "$own" | bash "$SCRIPT" HEAD main 2>"$WORK/stderr") || rc=$?
    expect_eq "${label}: 改行で終わらない行も読む" "$rc $got" "0 match"
    main_commit backend/internal/limit.go 's/10/20/'
    expect "${label}: main が進み、まだマージしていないとき" match "$own"
fi

if want no_record; then
    label="CI の記録の形の行が無ければ missing になる"
    start_pr
    add_check
    save 'PR の変更'
    own=$(review)
    expect "${label}: 記録が無いとき" missing
    expect "${label}: 形の違う行だけのとき" missing "$own 余り" "<!-- $own -->" "${own% *}" \
        "<!-- keirekipro-vuln-review v1 owner-pc $own AAAA -->"
fi

if want app_changed_after_review; then
    start_pr
    add_check
    save 'PR の変更'
    own=$(review)
    edit backend/internal/limit.go 's/10/99/'
    save '審査のあとの変更'
    expect "審査のあとにアプリのコードを変えると mismatch になる" mismatch "$own"
    expect "審査のあとにアプリのコードを変えても、変えたあとの記録があれば match になる" match "$own" "$(review)"
    main_commit backend/internal/user.go 's/log\("delete"\)/log("deleted")/'
    merge_main
    expect "審査のあとにアプリのコードを変えると mismatch になる: main を取り込んだとき" mismatch "$own"
fi

if want line_moved; then
    start_pr
    add_check
    save 'PR の変更'
    own=$(review)
    edit backend/internal/user.go 's/\tcheck\(id\)\n//; s/func deleteUser.*\n\K/\tcheck(id)\n/'
    save '確認を別の関数に移す'
    expect "行を別の関数に移すと mismatch になる" mismatch "$own"
    main_commit backend/internal/limit.go 's/10/20/'
    merge_main
    expect "行を別の関数に移すと mismatch になる: main を取り込んだとき" mismatch "$own"
fi

if want docs_changed_after_review; then
    start_pr
    add_check
    save 'PR の変更'
    own=$(review)
    edit docs/guide.md 's/\z/追記\n/'
    printf 'package internal\n' >backend/internal/user_test.go
    save '文書とテストの変更'
    expect "審査のあとに文書だけを変えると match になる" match "$own"
fi

if want main_merged; then
    label="main を取り込んだだけなら match になる"
    start_pr
    add_check
    save 'PR の変更'
    own=$(review)
    main_commit docs/guide.md 's/\z/main の追記\n/'
    merge_main
    expect "${label}: main が文書だけを変えたとき" match "$own"
    # 同じファイルの離れた場所と、別のファイルを、main が変える
    main_commit backend/internal/user.go 's/log\("delete"\)/log("deleted")/'
    main_commit backend/internal/limit.go 's/10/20/'
    merge_main
    expect "${label}: main がアプリのコードを変えたとき" match "$own"
    main_commit backend/internal/limit.go 's/20/30/'
    merge_main
    expect "${label}: 2回取り込んだとき" match "$own"
    # ファイルの名前の変更の追い方は git の設定で変わるので、設定が違っても同じ答えになることを確かめる
    git checkout -q main
    git mv backend/internal/user.go backend/internal/account.go
    save 'ファイルの名前を変える'
    git checkout -q pr
    merge_main
    git config merge.renames false
    expect "${label}: main がファイルの名前を変え、使う人の git の設定が違うとき" match "$own"
    git config --unset merge.renames
fi

if want conflict_resolved; then
    start_pr
    edit backend/internal/limit.go 's/10/11/'
    save 'PR の変更'
    own=$(review)
    main_commit backend/internal/limit.go 's/10/20/'
    git merge -q --no-edit main >/dev/null 2>&1 && ng "テストの準備: 取り込みが衝突しない"
    printf 'package internal\n\nconst limit = 21\n' >backend/internal/limit.go
    save '衝突を直す'
    expect "取り込みの衝突を直してアプリのコードが変わると mismatch になる" mismatch "$own"
fi

if want main_change_undone; then
    start_pr
    add_check
    save 'PR の変更'
    own=$(review)
    main_commit backend/internal/limit.go 's/10/20/'
    merge_main
    edit backend/internal/limit.go 's/20/10/'
    save 'main の変更を取り消す'
    expect "PR が main の変更を取り消すと mismatch になる" mismatch "$own"
fi

if want other_pr; then
    start_pr
    add_check
    save 'PR の変更'
    other=$(review)
    start_pr
    edit backend/internal/limit.go 's/10/11/'
    save '別の PR の変更'
    expect "ほかの PR の記録では mismatch になる" mismatch "$other"
fi

if want newer_base; then
    start_pr
    add_check
    save 'PR の変更'
    tree=$(perl "$APP_TREE" HEAD)
    main_commit docs/guide.md 's/\z/main の追記\n/'
    expect "審査したときの分かれ目が今の分かれ目より新しい記録は mismatch になる" mismatch \
        "$(git rev-parse main) $tree"
    expect "審査したときの分かれ目がリポジトリに無い記録は mismatch になる" mismatch \
        "1111111111111111111111111111111111111111 $tree"
fi

if want failure_exit_2; then
    start_pr
    add_check
    save 'PR の変更'
    expect_failure "読めないコミットでは終了コード2で終わる: H" 'コミットを読めません' no-such-commit main
    expect_failure "読めないコミットでは終了コード2で終わる: main" 'コミットを読めません' HEAD no-such-commit
    git checkout -q --orphan unrelated
    save '別の履歴'
    expect_failure "main と分かれ目の無いコミットでは終了コード2で終わる" '分かれ目' HEAD main
    git checkout -q pr
    mkdir "$WORK/bin"
    # shellcheck disable=SC2016  # $1 は、偽の git が動くときに読む
    printf '#!/usr/bin/env bash\n[ "$1" = --version ] && echo "git version 2.44.4"\n' >"$WORK/bin/git"
    chmod +x "$WORK/bin/git"
    PATH="$WORK/bin:$PATH" expect_failure "git が 2.45 より古いと終了コード2で終わる" '2.45' HEAD main
    expect_failure "引数が2つでなければ終了コード2で終わる: 1つ" '使い方' HEAD
    expect_failure "引数が2つでなければ終了コード2で終わる: 3つ" '使い方' HEAD main extra
fi

finish_tests
