#!/usr/bin/env bash
# =====================================================================
# vuln-review-match.sh の自動テスト
#
# 一時のリポジトリに main と PR のブランチを作り、一時の鍵で署名した記録を渡して、判定の答えを確かめる。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/vuln-review-match.sh"
APP_TREE="$(dirname "$TESTS_DIR")/vuln-review-app-tree.pl"
REPO_SIGNERS="$(cd "$TESTS_DIR/../.." && pwd)/vuln-review/allowed_signers"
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

# --- 共通の処理 ------------------------------------------------------------------

NAMESPACE=keirekipro-vuln-review
for key in owner developer stranger; do
    ssh-keygen -q -t ed25519 -N '' -C '' -f "$WORK/$key" || exit 1
done

# 使い方: signer_line <行の名前> <鍵>   一覧の1行を出す
signer_line() { echo "$1 namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$WORK/$2.pub")"; }

# 記録に使う鍵の一覧を、元の中身に戻す
reset_signers() {
    {
        echo '# 一覧の注釈'
        echo
        signer_line owner-pc owner
        signer_line developer-pc-2 developer
    } >"$WORK/signers"
}

# 使い方: record <行の名前> <鍵> <B0> <D> [名前空間]   署名した記録の行を出す
record() {
    local signature
    signature=$(printf 'keirekipro-vuln-review v1\nbase %s\ntree %s\n' "$3" "$4" |
        ssh-keygen -Y sign -f "$WORK/$2" -n "${5:-$NAMESPACE}" 2>/dev/null | grep -v -- '-----' | tr -d '\n')
    echo "<!-- keirekipro-vuln-review v1 $1 $3 $4 $signature -->"
}

# 使い方: review <行の名前> <鍵>   今の HEAD を審査した記録の行を出す
review() { record "$1" "$2" "$(git merge-base HEAD main)" "$(perl "$APP_TREE" HEAD)"; }

# 使い方: expect <名前> <期待する答え> [記録の行…]   今の HEAD と main を判定させる。答えは終了コードと合わせて比べる
expect() {
    local label="$1" want_answer="$2" got rc=0
    shift 2
    got=$(printf '%s\n' "$@" | bash "$SCRIPT" HEAD main "$WORK/signers" 2>"$WORK/stderr") || rc=$?
    expect_eq "$label" "$rc $got" "0 $want_answer"
}

# 使い方: expect_failure <名前> <理由に含まれる語> <H> <main> <一覧>   終了コード2で終わり、標準出力に何も出さないこと
expect_failure() {
    local got rc=0
    got=$(bash "$SCRIPT" "$3" "$4" "$5" </dev/null 2>"$WORK/stderr") || rc=$?
    if [ "$rc" -eq 2 ] && [ -z "$got" ] && grep -qF -- "$2" "$WORK/stderr"; then
        ok "$1"
    else
        ng "$1(終了コード: $rc 標準出力: [$got] 標準エラー: [$(cat "$WORK/stderr")])"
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
    reset_signers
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

# main を PR のブランチに取り込む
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

# --- 審査が要るか ----------------------------------------------------------------

if want doc_only; then
    start_pr
    edit docs/guide.md 's/\z/追記\n/'
    save '文書の変更'
    expect "文書だけの変更は、記録が無くても not-needed になる" not-needed
    main_commit backend/internal/limit.go 's/10/20/'
    expect "文書だけの変更は、記録が無くても not-needed になる: main だけがアプリのコードを変えたとき" not-needed
    # 一覧が壊れても、一覧を直す PR は通る
    echo 'broken' >"$WORK/signers"
    expect "文書だけの変更は、記録が無くても not-needed になる: 一覧が壊れているとき" not-needed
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

# --- 記録を作った PC -------------------------------------------------------------

if want known_key; then
    label="認めた鍵の記録は match になる"
    start_pr
    add_check
    save 'PR の変更'
    own=$(review owner-pc owner)
    expect "${label}: 所有者の PC" match "$own"
    expect "${label}: 開発者の PC" match "$(review developer-pc-2 developer)"
    expect "${label}: 読めない行と合わない記録が前にあるとき" match \
        '<!-- keirekipro-vuln-review v1 -->' "$(record owner-pc owner "$ROOT" "$ROOT")" "$own"
    expect "${label}: 行の終わりが CRLF のとき" match "$own"$'\r'
    expect "${label}: 合わない記録があとにあるとき" match "$own" "$(record owner-pc owner "$ROOT" "$ROOT")"
    main_commit backend/internal/limit.go 's/10/20/'
    expect "${label}: main が進み、まだ取り込んでいないとき" match "$own"
fi

if want unknown_key; then
    label="一覧に無い鍵の記録は missing になる"
    start_pr
    add_check
    save 'PR の変更'
    tree=$(perl "$APP_TREE" HEAD)
    expect "${label}: 記録が無いとき" missing
    expect "${label}: 一覧に無い名前" missing "$(review owner-other stranger)"
    expect "${label}: 一覧にある名前をかたった記録" missing "$(review owner-pc stranger)"
    expect "${label}: 一覧にある別の PC の名前をかたった記録" missing "$(review owner-pc developer)"
    expect "${label}: 一覧にある別の PC の名前を、所有者の鍵でかたった記録" missing "$(review developer-pc-2 owner)"
    expect "${label}: 別の用途の署名" missing "$(record owner-pc owner "$ROOT" "$tree" other)"
    forged=$(record owner-pc owner "$ROOT" "$ROOT")
    expect "${label}: 署名のあとで木の ID を書き換えた記録" missing "${forged/$ROOT $ROOT/$ROOT $tree}"
fi

if want removed_key; then
    start_pr
    add_check
    save 'PR の変更'
    own=$(review owner-pc owner)
    signer_line developer-pc-2 developer >"$WORK/signers"
    expect "一覧から行を消した鍵の記録は missing になる" missing "$own"
    echo '# まだ PC が無い' >"$WORK/signers"
    expect "一覧から行を消した鍵の記録は missing になる: 注釈だけの一覧" missing "$own"
fi

# --- 審査のあとの変更 ------------------------------------------------------------

if want app_changed_after_review; then
    start_pr
    add_check
    save 'PR の変更'
    own=$(review owner-pc owner)
    edit backend/internal/limit.go 's/10/99/'
    save '審査のあとの変更'
    expect "審査のあとにアプリのコードを変えると mismatch になる" mismatch "$own"
    main_commit backend/internal/user.go 's/log\("delete"\)/log("deleted")/'
    merge_main
    expect "審査のあとにアプリのコードを変えると mismatch になる: main を取り込んだとき" mismatch "$own"
fi

if want line_moved; then
    start_pr
    add_check
    save 'PR の変更'
    own=$(review owner-pc owner)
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
    own=$(review owner-pc owner)
    edit docs/guide.md 's/\z/追記\n/'
    printf 'package internal\n' >backend/internal/user_test.go
    save '文書とテストの変更'
    expect "審査のあとに文書だけを変えると match になる" match "$own"
fi

# --- main の取り込み --------------------------------------------------------------

if want main_merged; then
    label="main を取り込んだだけなら match になる"
    start_pr
    add_check
    save 'PR の変更'
    own=$(review owner-pc owner)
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
    own=$(review owner-pc owner)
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
    own=$(review owner-pc owner)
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
    other=$(review owner-pc owner)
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
        "$(record owner-pc owner "$(git rev-parse main)" "$tree")"
    expect "審査したときの分かれ目がリポジトリに無い記録は mismatch になる" mismatch \
        "$(record owner-pc owner 1111111111111111111111111111111111111111 "$tree")"
fi

# --- 判定できないとき ------------------------------------------------------------

if want broken_list; then
    label="壊れた一覧と、同じ名前の行が2つある一覧は、終了コード2で終わる"
    start_pr
    add_check
    save 'PR の変更'
    good=$(signer_line owner-pc owner)
    while IFS=$'\t' read -r name line; do
        printf '%s\n%s\n' "$(signer_line developer-pc-2 developer)" "$line" >"$WORK/signers"
        expect_failure "${label}: ${name}" '形の違う行' HEAD main "$WORK/signers"
    done <<EOF
名前の始まりが owner と developer でない	${good/owner-pc/guest-pc}
名前に英大文字がある	${good/owner-pc/owner-PC}
PC の名前が33文字	${good/owner-pc/owner-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa}
名前にワイルドカードがある	${good/owner-pc/owner-*}
名前空間が無い	${good/namespaces=\"$NAMESPACE\" /}
名前空間が違う	${good/$NAMESPACE/git}
鍵の種類が違う	${good/ssh-ed25519/ssh-rsa}
鍵が途中で切れている	${good%????}
行の終わりに注釈がある	$good my-pc
EOF
    { signer_line owner-pc owner; signer_line owner-pc developer; } >"$WORK/signers"
    expect_failure "${label}: 同じ名前の行が2つ" '同じ名前の行' HEAD main "$WORK/signers"
    expect_failure "${label}: 一覧のファイルが無い" '一覧を読めません' HEAD main "$WORK/no-such-file"
fi

if want failure_exit_2; then
    start_pr
    add_check
    save 'PR の変更'
    expect_failure "読めないコミットでは終了コード2で終わる: H" 'コミットを読めません' no-such-commit main "$WORK/signers"
    expect_failure "読めないコミットでは終了コード2で終わる: main" 'コミットを読めません' HEAD no-such-commit "$WORK/signers"
    git checkout -q --orphan unrelated
    save '別の履歴'
    expect_failure "main と分かれ目の無いコミットでは終了コード2で終わる" '分かれ目' HEAD main "$WORK/signers"
    git checkout -q pr
    mkdir "$WORK/bin"
    # shellcheck disable=SC2016  # $1 は、偽の git が動くときに読む
    printf '#!/usr/bin/env bash\n[ "$1" = --version ] && echo "git version 2.44.4"\n' >"$WORK/bin/git"
    chmod +x "$WORK/bin/git"
    PATH="$WORK/bin:$PATH" expect_failure "git が 2.45 より古いと終了コード2で終わる" '2.45' HEAD main "$WORK/signers"
fi

# --- CI の記録 -------------------------------------------------------------------

# 使い方: expect_ci <名前> <期待する答え> <CI の記録のファイルの中身> [記録の行…]   CI の記録のファイルを4つ目の引数に渡して判定させる
expect_ci() {
    local label="$1" want_answer="$2" got rc=0
    printf '%s' "$3" >"$WORK/ci-records"
    shift 3
    got=$(printf '%s\n' "$@" | bash "$SCRIPT" HEAD main "$WORK/signers" "$WORK/ci-records" 2>"$WORK/stderr") || rc=$?
    expect_eq "$label" "$rc $got" "0 $want_answer"
}

if want ci_record; then
    label="CI の記録のファイルの行は、署名が無くても、コードに合えば match になる"
    start_pr
    add_check
    save 'PR の変更'
    ci="$(git merge-base HEAD main) $(perl "$APP_TREE" HEAD)"
    expect_ci "$label" match "$ci"$'\n'
    expect_ci "${label}: 改行で終わらない行も読む" match "$ci"
    expect_ci "${label}: CRLF" match "$ci"$'\r\n'
    expect_ci "${label}: 空のファイルは missing" missing ""
    expect_ci "${label}: 形の違う行は読み飛ばす" missing "$ci 余り"$'\n'"<!-- $ci -->"$'\n'
    expect "${label}: ファイルを渡さなければ CI の記録は無い" missing
    # 署名した記録が合わなくても、CI の記録が合えば match になる
    stale=$(review owner-pc owner)
    edit backend/internal/limit.go 's/10/99/'
    save '審査のあとの変更'
    expect_ci "${label}: 古い署名の記録と合う CI の記録" match "$(git merge-base HEAD main) $(perl "$APP_TREE" HEAD)" "$stale"
    expect_ci "${label}: 古い CI の記録は mismatch" mismatch "$ci"
    # 文書だけの変更は、CI の記録が無くても not-needed のまま
    start_pr
    edit docs/guide.md 's/\z/追記\n/'
    save '文書の変更'
    expect_ci "${label}: 文書だけの変更" not-needed ""
    # 読めないファイルを渡すと終了コード2で終わる
    rc=0
    got=$(bash "$SCRIPT" HEAD main "$WORK/signers" "$WORK/no-such-file" </dev/null 2>"$WORK/stderr") || rc=$?
    if [ "$rc" -eq 2 ] && [ -z "$got" ] && grep -qF 'CI の記録のファイルを読めません' "$WORK/stderr"; then
        ok "${label}: 読めないファイルは終了コード2"
    else
        ng "${label}: 読めないファイル(終了コード: $rc 標準出力: [$got])"
    fi
fi

if want repo_list; then
    start_pr
    add_check
    save 'PR の変更'
    cp "$REPO_SIGNERS" "$WORK/signers"
    expect "リポジトリの一覧の形が壊れていない" missing
fi

finish_tests
