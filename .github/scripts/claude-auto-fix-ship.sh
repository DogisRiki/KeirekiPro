#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix の ship ジョブで、確かめた差分をコミットして push し、PR を作るスクリプト
#
# 使い方: claude-auto-fix-ship.sh <kind> <key> <reason> <pr> <checks> <detail> <final.patch> <sha256> <起点のコミット>
#   起点のコミットは、ship ジョブが作業のフォルダに作り直した起点のコードのコミットである。
#   reason が red-check のときは PR の head のコミット、そのほかは main_sha に base.patch を当てたコミットである。
#
# 手順:
#   1. final.patch の SHA-256 が、verify ジョブの出力 <sha256> と同じであることを確かめる。違えば push しない
#   2. 一時の index で、起点のコミットに final.patch だけを当てた木を作り、その木を起点のコミットの子にした
#      コミットを作る。このコミットで claude-auto-fix-guard.sh <起点のコミット> <そのコミット> をもう一度呼ぶ。
#      0以外なら push せず、outcome=unfixed を書く。ガードは、このスクリプトと同じフォルダ(ワークフローの
#      コミットの main)のものを使い、作業のフォルダのコードを動かさない。
#      ガードを新しい PR のコミットで呼ばないのは、新しい PR のコミットが起点のコミットの子ではなく、
#      比べる範囲に base.patch が入るためである(種類が dependabot で、Dependabot の PR が
#      .github/workflows/ を変えると、Claude の変更に関係なくガードが止まる)
#   3. red-check のとき: PR のブランチの head が起点のコミットと同じことを確かめ、手順2のコミットを
#      force を付けずに push する。違えば push せず、outcome=skipped を書く
#      そのほかのとき: 同じブランチの開いている PR が無いことを確かめ、手順2の木を main_sha の子にした
#      1つのコミットを作って push し、gh pr create --base main --label claude-auto-fix で PR を作る
#   4. 起点のコミットにあったテストのファイル(is_test_path)を final.patch が変えるか消すときは、PR に
#      ラベル pre-merge-check も付け、所有者にレビューを頼む。必須の検査 pre-merge-check が、所有者が承認するまで
#      マージを止める。テストの期待の値だけを変える行には assert. などの文字が無く、ガードで見つけられないためである。
#      テストのファイルを足すだけのときは付けない。新しい PR では PR の作成と同時に、red-check では push の前に付ける。
#      ラベルを付けられなければ0以外で終わる(red-check では push しない)。レビューを頼めないときは、警告を出して続ける
#   標準出力: outcome=pr と pr_url=<URL> の2行か、outcome=<unfixed|skipped> の1行を書く。
#   push か PR の作成に失敗したときは0以外で終わる。
#
# 題名と本文とコミットのメッセージは、決まった文と、種類と key と PR の番号と、赤の検査の名前と、
# 対象の URL と、変えたファイルの名前だけで書く。Claude が書いた文は入れない。種類が codeql のときは、
# 変えたファイルの名前も書かない(警告の中身が公開の文に残らないようにするため)。
# このスクリプトは、PR のマージ、auto-merge の予約、main への push、警告の却下、PR を閉じること、
# Dependabot へのコマンドを行わない。
#
# 環境変数:
#   GH_TOKEN           GitHub App の鍵(ship ジョブが作って渡す)。push と PR の作成に使う
#   GITHUB_REPOSITORY  <owner>/<repo>。必須
#   GITHUB_SERVER_URL  既定は https://github.com
#   CAF_TARGET_DIR     作業のフォルダ(起点のコミットを checkout したリポジトリ)。既定は target
#   CAF_MAIN_SHA       prepare ジョブの出力 main_sha。reason が red-check でないときは必須で、
#                      起点のコミットの祖先でなければならない
#   CAF_MERGE_HEAD     prepare ジョブの出力 merge_head(Dependabot の PR の head のコミットの SHA)。空でもよい。
#                      空でなければ40文字の小文字の16進数でなければならず、違えば PR を作らずに2で終わる。
#                      種類が dependabot のとき、本文の目印 claude-auto-fix-pr の次の行に、
#                      目印 claude-auto-fix-dependabot-head sha=<この SHA> を書く。振り分けのスクリプトが、
#                      マージされた PR のこの目印を読み、同じ head のコミットについて Claude を動かさない
#
# テスト: .github/scripts/tests/test-claude-auto-fix-ship.sh
# =====================================================================
set -euo pipefail

CAF_SHIP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.github/scripts/lib-claude-auto-fix.sh
. "$CAF_SHIP_DIR/lib-claude-auto-fix.sh"

CAF_SHIP_BOT_NAME="claude-auto-fix-bot"
CAF_SHIP_BOT_EMAIL="claude-auto-fix-bot@users.noreply.github.com"
CAF_SHIP_HOLD_LABEL="pre-merge-check"

CAF_USAGE="claude-auto-fix-ship.sh <kind> <key> <reason> <pr> <checks> <detail> <final.patch> <sha256> <起点のコミット>"
# 使い方: stop <unfixed|skipped> <理由>
stop() {
    echo "claude-auto-fix-ship: $2" >&2
    printf 'outcome=%s\n' "$1"
    exit 0
}

title() {
    if [ "$REASON" = red-check ]; then
        printf 'fix: claude-auto-fix の PR #%s の赤の検査を直す' "$PR"
        return
    fi
    case "$KIND" in
    npm | go-module | dependabot) printf 'fix: %sを直す' "$(target_subject plain "$KIND" "$KEY")" ;;
    container) printf 'fix: コンテナの脆弱性 %s を直す' "$KEY" ;;
    go-stdlib) printf 'fix: Go の標準ライブラリの脆弱性を Go %s で直す' "$KEY" ;;
    codeql) printf 'fix: CodeQL の警告 #%s を直す' "$KEY" ;;
    esac
}

# 変えたファイルを、本文の一覧の行にして書く。バッククォートか制御文字を含む名前は、
# コードの形が崩れるので、決まった文に替える
file_rows() {
    local path
    while IFS= read -r -d '' path; do
        if [[ "$path" == *'`'* ]] || [[ "$path" =~ [[:cntrl:]] ]]; then
            echo "- (表示できない名前のファイル)"
        else
            printf -- "- \`%s\`\n" "$path"
        fi
    done <"$W/paths"
}

# 合格かどうかを決めるファイル(テスト、テストのデータ、見本の画像)なら0を返す。使い方: is_test_path <パス>
is_test_path() {
    case "$1" in
    *_test.go | */testdata/* | *.test.* | *.spec.* | */__tests__/* | */__snapshots__/*) return 0 ;;
    frontend/src/test/* | frontend/e2e/* | frontend/vitest-setup.ts) return 0 ;;
    esac
    return 1
}

# 起点のコミットにあったテストのファイルを変えたか消したなら、TEST_CHANGED を true にする
find_test_change() {
    local path
    TEST_CHANGED=false
    git -C "$TARGET" diff --name-only --no-renames --diff-filter=a -z "$BASE" "$G" >"$W/existing-paths" ||
        caf_die "もとからあるファイルの変更を読めません"
    while IFS= read -r -d '' path; do
        if is_test_path "$path"; then
            TEST_CHANGED=true
        fi
    done <"$W/existing-paths"
}

# 所有者にレビューを頼む。頼めなくても、ラベルがマージを止めるので続ける。使い方: ask_owner <PR の番号>
ask_owner() {
    gh api -X POST "repos/${REPO}/pulls/$1/requested_reviewers" -f "reviewers[]=${REPO%%/*}" >/dev/null ||
        echo "::warning::claude-auto-fix-ship: PR #$1 のレビューを所有者に頼めません" >&2
}

write_message() {
    local s
    s=$(target_subject plain "$KIND" "$KEY")
    {
        title
        printf '\n\nChanges:\n'
        if [ "$REASON" = red-check ]; then
            printf -- '- PR #%s の赤の検査を直す変更を、claude-auto-fix の仕組みが確かめてコミットした\n' "$PR"
        else
            printf -- '- %s を直す変更を、claude-auto-fix の仕組みが確かめてコミットした\n' "$s"
        fi
        printf '\nReason:\n'
        if [ "$REASON" = red-check ]; then
            printf -- '- PR #%s の必須の検査を通すため\n' "$PR"
        else
            printf -- '- %s を、所有者の手を借りずに直すため\n' "$s"
        fi
        printf '\nBREAKING CHANGE: N/A\n'
        printf 'Related: %s\n' "$(paste -sd ' ' "$W/urls")"
        printf 'Refs: N/A\n\n'
        printf 'Claude-Auto-Fix-Key: %s %s\n' "$KIND" "$KEY"
        if [ "$REASON" = red-check ]; then
            jq -r '.[] | "Claude-Auto-Fix-Check: " + .' <<<"$CHECKS"
        fi
    } >"$W/message" || caf_die "コミットのメッセージを書けません"
}

write_body() {
    local marker
    marker=$(marker_line pr "kind=${KIND}" "key=${KEY}") || caf_die "PR の目印を作れません"
    {
        if [ "$KIND" = codeql ]; then
            echo "claude-auto-fix の仕組みが、CodeQL の警告を直すために作った PR です。中身は、仕組みが確かめた変更だけです。"
        else
            echo "claude-auto-fix の仕組みが、$(target_subject md "$KIND" "$KEY")を直すために作った PR です。中身は、仕組みが確かめた変更だけです。"
        fi
        if [ "$KIND" = dependabot ]; then
            echo "Dependabot の PR の版上げも、この PR の1つのコミットに入っています。Dependabot の PR は閉じずに残します。"
        fi
        if [ "$TEST_CHANGED" = true ]; then
            echo "もとからあるテストを変えたので、所有者が承認するまでマージされません。テストの変更が正しいかを確かめてください。"
        fi
        echo "$marker"
        if [ "$KIND" = dependabot ] && [ -n "$MERGE_HEAD" ]; then
            marker_line dependabot-head "sha=${MERGE_HEAD}" || caf_die "Dependabot の PR の head の目印を作れません"
        fi
        if [ -n "$DETAIL" ]; then
            printf '<!-- claude-auto-fix-detail %s -->\n' "$(printf '%s' "$DETAIL" | base64 -w0)"
        fi
        printf '\n## 対象\n\n'
        sed 's/^/- /' "$W/urls"
        if [ "$KIND" != codeql ]; then
            printf '\n## 変更したファイル\n\n'
            file_rows
        fi
    } >"$W/body" || caf_die "PR の本文を書けません"
}

# 使い方: commit_on <木> <親> で、bot を作り手にしたコミットを作り、SHA を出す
commit_on() {
    GIT_AUTHOR_NAME="$CAF_SHIP_BOT_NAME" GIT_AUTHOR_EMAIL="$CAF_SHIP_BOT_EMAIL" \
        GIT_COMMITTER_NAME="$CAF_SHIP_BOT_NAME" GIT_COMMITTER_EMAIL="$CAF_SHIP_BOT_EMAIL" \
        git -C "$TARGET" -c commit.gpgsign=false commit-tree "$1" -p "$2" -F "$W/message"
}

# 使い方: push_ref <コミット> <ブランチ> [--force]
push_ref() {
    local src="$1:refs/heads/$2"
    [ "${3:-}" != --force ] || src="+${src}"
    git -C "$TARGET" -c core.hooksPath=/dev/null push -q origin "$src" </dev/null >&2 ||
        caf_die "ブランチ ${2} に push できません"
}

red_check() {
    local head
    head=$(git -C "$TARGET" ls-remote --exit-code origin "refs/heads/${BRANCH}" | cut -f1) ||
        caf_die "PR のブランチ ${BRANCH} の head を読めません"
    [ "$head" = "$BASE" ] || stop skipped "PR のブランチの head が起点のコミットと違います"
    gh auth setup-git >&2 || caf_die "push の準備ができません"
    if [ "$TEST_CHANGED" = true ]; then
        gh api -X POST "repos/${REPO}/issues/${PR}/labels" -f "labels[]=${CAF_SHIP_HOLD_LABEL}" >/dev/null ||
            caf_die "PR #${PR} にラベル ${CAF_SHIP_HOLD_LABEL} を付けられません"
    fi
    push_ref "$G" "$BRANCH"
    [ "$TEST_CHANGED" != true ] || ask_owner "$PR"
    printf 'outcome=pr\npr_url=%s/%s/pull/%s\n' "$SERVER" "$REPO" "$PR"
}

new_pr() {
    local open commit url
    local -a labels=(--label "$CAF_LABEL")
    [ "$TEST_CHANGED" != true ] || labels+=(--label "$CAF_SHIP_HOLD_LABEL")
    open=$(gh api "repos/${REPO}/pulls?state=open&head=${REPO%%/*}:${BRANCH}&per_page=100") ||
        caf_die "開いている PR を読めません"
    jq -e 'type == "array" and length == 0' >/dev/null 2>&1 <<<"$open" ||
        caf_die "ブランチ ${BRANCH} の開いている PR があります"
    commit=$(commit_on "$TREE" "$MAIN_SHA") || caf_die "新しい PR のコミットを作れません"
    write_body
    gh auth setup-git >&2 || caf_die "push の準備ができません"
    push_ref "$commit" "$BRANCH" --force
    url=$(gh pr create --base main --head "$BRANCH" --title "$(title)" --body "$(cat "$W/body")" \
        "${labels[@]}" </dev/null) || caf_die "PR を作れません"
    url=$(printf '%s\n' "$url" | tail -n 1)
    [[ "$url" =~ ^"${SERVER}/${REPO}"/pull/[1-9][0-9]*$ ]] || caf_die "gh pr create が PR の URL を返しません"
    [ "$TEST_CHANGED" != true ] || ask_owner "${url##*/}"
    printf 'outcome=pr\npr_url=%s\n' "$url"
}

main() {
    [ "$#" -eq 9 ] || caf_usage "引数の数が違います"
    KIND="$1"
    KEY="$2"
    REASON="$3"
    PR="$4"
    CHECKS="$5"
    DETAIL="$6"
    FINAL_PATCH="$7"
    SHA="$8"
    BASE="$9"
    case "$KIND" in
    npm | go-stdlib | go-module | codeql | container | dependabot) ;;
    *) caf_usage "知らない種類です: ${KIND}" ;;
    esac
    [ -n "$KEY" ] || caf_usage "key が空です"
    BRANCH=$(target_names "$KIND" "$KEY" | jq -r .branch) || caf_usage "key からブランチ名を作れません"
    [[ "$BRANCH" == "$CAF_BRANCH_PREFIX"?* ]] || caf_usage "ブランチ名の形が違います"
    case "$REASON" in
    trigger | manual | retry) ;;
    red-check)
        [[ "$PR" =~ ^[1-9][0-9]*$ ]] || caf_usage "red-check の PR の番号の形が違います"
        jq -e 'type == "array" and length > 0 and all(type == "string" and length > 0 and (test("[[:cntrl:]]") | not))' \
            >/dev/null 2>&1 <<<"$CHECKS" || caf_usage "red-check の赤の検査の名前の JSON の形が違います"
        ;;
    *) caf_usage "知らない reason です: ${REASON}" ;;
    esac
    if [ -n "$DETAIL" ]; then
        jq -e 'type == "object"' >/dev/null 2>&1 <<<"$DETAIL" || caf_usage "detail が JSON のオブジェクトではありません"
    fi
    [[ "$SHA" =~ ^[0-9a-f]{64}$ ]] || caf_usage "sha256 の形が違います"
    MERGE_HEAD="${CAF_MERGE_HEAD:-}"
    [ -z "$MERGE_HEAD" ] || [[ "$MERGE_HEAD" =~ ^[0-9a-f]{40}$ ]] || caf_usage "CAF_MERGE_HEAD の形が違います"
    [ -f "$FINAL_PATCH" ] && [ -r "$FINAL_PATCH" ] || caf_usage "final.patch を読めません: ${FINAL_PATCH}"
    REPO="${GITHUB_REPOSITORY:-}"
    [[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || caf_usage "GITHUB_REPOSITORY の形が違います"
    SERVER="${GITHUB_SERVER_URL:-https://github.com}"
    [[ "$SERVER" =~ ^https://[A-Za-z0-9.-]+$ ]] || caf_usage "GITHUB_SERVER_URL の形が違います"
    TARGET="${CAF_TARGET_DIR:-target}"
    [ -d "$TARGET" ] || caf_usage "作業のフォルダがありません: ${TARGET}"
    TARGET=$(cd "$TARGET" && pwd)
    git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1 || caf_usage "作業のフォルダが Git のリポジトリではありません: ${TARGET}"
    BASE=$(git -C "$TARGET" rev-parse --verify --quiet "${BASE}^{commit}") || caf_usage "起点のコミットを読めません: $9"
    if [ "$REASON" != red-check ]; then
        [ -n "${CAF_MAIN_SHA:-}" ] || caf_usage "CAF_MAIN_SHA がありません"
        MAIN_SHA=$(git -C "$TARGET" rev-parse --verify --quiet "${CAF_MAIN_SHA}^{commit}") ||
            caf_usage "CAF_MAIN_SHA のコミットを読めません"
        git -C "$TARGET" merge-base --is-ancestor "$MAIN_SHA" "$BASE" || caf_usage "CAF_MAIN_SHA が起点のコミットの祖先ではありません"
    fi

    local sum
    sum=$(sha256sum <"$FINAL_PATCH" | cut -d' ' -f1) || caf_die "final.patch の SHA-256 を計算できません"
    [ "$sum" = "$SHA" ] || caf_die "final.patch の SHA-256 が verify ジョブの出力と違います"

    W=$(mktemp -d) || caf_die "一時のフォルダを作れません"
    trap 'rm -rf "$W"' EXIT

    target_urls "$KIND" "$KEY" "$DETAIL" "${SERVER}/${REPO}" >"$W/urls" || caf_die "対象の URL を作れません"
    [ -s "$W/urls" ] || caf_die "対象の URL がありません"

    GIT_INDEX_FILE="$W/index" git -C "$TARGET" read-tree "$BASE" || caf_die "起点のコミットの木を読めません"
    GIT_INDEX_FILE="$W/index" git -C "$TARGET" apply --cached --binary "$FINAL_PATCH" >&2 ||
        caf_die "final.patch を起点のコミットに当てられません"
    TREE=$(GIT_INDEX_FILE="$W/index" git -C "$TARGET" write-tree) || caf_die "最後の差分の木を作れません"

    write_message
    G=$(commit_on "$TREE" "$BASE") || caf_die "ガードに掛けるコミットを作れません"
    (cd "$TARGET" && CAF_KIND="$KIND" bash "$CAF_SHIP_DIR/claude-auto-fix-guard.sh" "$BASE" "$G") >&2 ||
        stop unfixed "push の前のガードを通りませんでした"
    git -C "$TARGET" diff --name-only --no-renames -z "$BASE" "$G" >"$W/paths" || caf_die "変えたファイルを読めません"
    find_test_change

    if [ "$REASON" = red-check ]; then
        red_check
    else
        new_pr
    fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi
