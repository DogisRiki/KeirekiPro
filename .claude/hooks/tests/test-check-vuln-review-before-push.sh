#!/usr/bin/env bash
# =====================================================================
# push してよいかの判定(vuln-review.sh check-push)の自動テスト
#
# 実行: bash .claude/hooks/tests/test-check-vuln-review-before-push.sh
# 前提: bash・git(2.45 以上)・ssh-keygen・perl(JSON::PP)
# 一時のリポジトリの origin の main に、判定の2つのスクリプト(vuln-review-app-tree.pl と vuln-review-match.sh)と、
# 試しの鍵の一覧を入れておく。PC の審査のフォルダは KP_VULN_REVIEW_HOME で一時のフォルダにする。
# gh は、$WORK/gh に書いた答えを返す偽のプログラムに置き換えるので、ネットワークを使わない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
SCRIPT="$ROOT/.claude/scripts/vuln-review/vuln-review.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
# 審査の記録を作る関数を使う。PC の審査のフォルダは、呼ぶごとに KP_VULN_REVIEW_HOME で渡す
# shellcheck source=.claude/scripts/vuln-review/lib.sh
. "$ROOT/.claude/scripts/vuln-review/lib.sh" || exit 1
CASE_HOOK=show_case
export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# 偽の gh。呼び出しを1行ずつ $WORK/gh/calls に書く。
#   gh pr list --head <ブランチ> --state open --json number,isCrossRepository には $WORK/gh/prs-<ブランチ> の中身を答え、無ければ [] を答える
#   gh api --paginate repos/{owner}/{repo}/issues/<番号>/comments には $WORK/gh/comments-<番号> の中身を答え、無ければ [] を答える
# $WORK/gh/fail-prs があれば PR の一覧を、$WORK/gh/fail-comments があればコメントの一覧を読む呼び出しを失敗させる
mkdir -p "$WORK/bin" "$WORK/gh"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$GH_DATA/calls"
if [ "$#" -eq 8 ] && [ "$1 $2 $3" = "pr list --head" ] && [ "$5 $6 $7 $8" = "--state open --json number,isCrossRepository" ]; then
    [ ! -f "$GH_DATA/fail-prs" ] || exit 1
    if [ -f "$GH_DATA/prs-$4" ]; then cat "$GH_DATA/prs-$4"; else echo '[]'; fi
    exit 0
fi
case "$#:${1:-} ${2:-} ${3:-}" in
"3:api --paginate repos/{owner}/{repo}/issues/"*/comments)
    [ ! -f "$GH_DATA/fail-comments" ] || exit 1
    number=${3#repos/\{owner\}/\{repo\}/issues/}
    number=${number%/comments}
    if [ -f "$GH_DATA/comments-$number" ]; then cat "$GH_DATA/comments-$number"; else echo '[]'; fi
    exit 0
    ;;
esac
echo "偽の gh: 答えを用意していない呼び出し: $*" >&2
exit 1
EOF
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"
export GH_DATA="$WORK/gh"

NAMESPACE=keirekipro-vuln-review
OWNER_HOME="$WORK/owner"
STRANGER_HOME="$WORK/stranger"
# 所有者の PC と同じ鍵で、PR のコメントに付けた記録だけを作るためのフォルダ。この PC の記録には入らない
COMMENT_HOME="$WORK/comment"
for home in "$OWNER_HOME" "$STRANGER_HOME"; do
    mkdir -p "$home" && (cd "$home" && ssh-keygen -q -t ed25519 -N '' -C '' -f key </dev/null >/dev/null) || exit 1
done
mkdir -p "$COMMENT_HOME" && cp "$OWNER_HOME/key" "$OWNER_HOME/key.pub" "$COMMENT_HOME/" || exit 1

# 使い方: make_origin <名前> <仕組みを入れるなら 1>   origin の代わりのリポジトリと、その clone を作る
#   仕組みを入れるときは、main に、判定のスクリプトと、所有者の PC だけを書いた一覧を入れる
make_origin() {
    (cd "$WORK" && git init -q --bare -b main "$1.git" && git clone -q "$1.git" "$1" 2>/dev/null) || return 1
    (
        cd "$WORK/$1" &&
            git config user.name test && git config user.email test@example.invalid &&
            git config commit.gpgsign false && git config core.autocrlf false &&
            mkdir -p backend &&
            printf '.claude/.state/\n' >.gitignore &&
            printf 'package main\n\nfunc a() {}\n' >backend/a.go &&
            printf '# 説明\n' >README.md &&
            if [ "$2" = 1 ]; then
                mkdir -p .github/scripts .github/vuln-review &&
                    cp "$ROOT/.github/scripts/vuln-review-app-tree.pl" "$ROOT/.github/scripts/vuln-review-match.sh" .github/scripts/ &&
                    echo "owner-main-pc namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$OWNER_HOME/key.pub")" >.github/vuln-review/allowed_signers
            fi &&
            git add . && git commit -q -m main && git push -q origin main 2>/dev/null
    )
}
make_origin work 1 || exit 1
make_origin old 0 || exit 1

# 使い方: git_in <clone の名前> <git の引数…>
git_in() {
    local repo="$1"
    shift
    (cd "$WORK/$repo" && git "$@")
}
# 使い方: branch <clone の名前> <ブランチ>   origin/main から新しいブランチを作って取り出す
branch() { git_in "$1" checkout -q -b "$2" origin/main; }
# 使い方: commit <clone の名前> <パス> <中身>   ファイルを書いてコミットする
commit() {
    mkdir -p "$WORK/$1/$(dirname "$2")" && printf '%s' "$3" >"$WORK/$1/$2" &&
        git_in "$1" add -- "$2" && git_in "$1" commit -q -m change
}
# 使い方: check_push <clone の名前> <PC の審査のフォルダ> [check-push の引数…]
#   check-push を動かし、標準出力を $WORK/out、標準エラーを $WORK/err に書く。終了コードを返す
check_push() {
    local repo="$1" home="$2"
    shift 2
    : >"$GH_DATA/calls"
    (cd "$WORK/$repo" && KP_VULN_REVIEW_HOME="$home" bash "$SCRIPT" check-push "$@") >"$WORK/out" 2>"$WORK/err"
}
# 使い方: expect_push <名前> <期待する終了コード> <期待する語> <clone の名前> <PC の審査のフォルダ> [check-push の引数…]
#   終了コードと1行目を比べる
expect_push() {
    local label="$1" want_rc="$2" want_word="$3" rc=0
    shift 3
    check_push "$@" || rc=$?
    expect_eq "$label" "$rc $(head -n1 "$WORK/out")" "$want_rc RESULT: $want_word"
    if [ "$rc" -ne "$want_rc" ]; then echo "    標準エラー: $(cat "$WORK/err")" >&2; fi
}
# 使い方: expect_out <名前> <文字>   直前の check-push の標準出力に、その文字があるかを確かめる
expect_out() {
    if grep -qF -- "$2" "$WORK/out"; then ok "$1"; else ng "$1: 標準出力に [$2] がありません: [$(cat "$WORK/out")]"; fi
}
# 使い方: expect_fail <名前> <文字> <clone の名前> <PC の審査のフォルダ> [check-push の引数…]
#   終了コード2で終わり、標準エラーにその文字があることを確かめる
expect_fail() {
    local label="$1" text="$2" rc=0
    shift 2
    check_push "$@" || rc=$?
    expect_eq "$label: 終了コード" "$rc" 2
    if grep -qF -- "$text" "$WORK/err"; then ok "$label: 理由を出す"; else ng "$label: 標準エラーに [$text] がありません: [$(cat "$WORK/err")]"; fi
}
# 使い方: record_line <PC の審査のフォルダ> <審査の番号> <clone の名前>   今のコミットに合う審査の記録を作り、その行を出す
#   PC の審査のフォルダの records/<審査の番号> と reviews/<審査の番号>.json にも書く
record_line() {
    local base tree
    base=$(git_in "$3" merge-base HEAD origin/main) || return 1
    tree=$(cd "$WORK/$3" && perl "$ROOT/.github/scripts/vuln-review-app-tree.pl" HEAD) || return 1
    (cd "$WORK/$3" && KP_VULN_REVIEW_HOME="$1" vr_make_record "$2" owner-main-pc "$base" "$tree" >/dev/null) || return 1
    vr_state_put "$1/reviews/$2.json" "target=branch-$(git_in "$3" symbolic-ref --short HEAD)" status=recorded || return 1
    cat "$1/records/$2"
}
# 使い方: comments_json <番号>$'\t'<利用者>$'\t'<本文> ...   gh api のコメントの一覧の形の JSON を出す
comments_json() {
    perl -MJSON::PP -e 'print JSON::PP->new->canonical->encode([map { my ($id, $login, $body) = split /\t/, $_, 3; +{ id => $id + 0, user => { login => $login }, body => $body } } @ARGV])' "$@"
}
# 直前の check-push が gh を呼んだ回数
gh_calls() { grep -c . "$GH_DATA/calls"; }

APP_CHANGE=$'package main\n\nfunc a() { println("changed") }\n'

if want "1. origin を取ってこられないと止め、理由を出す"; then
    branch work offline
    commit work backend/a.go "$APP_CHANGE"
    url=$(git_in work remote get-url origin)
    git_in work remote set-url origin "$WORK/no-such-origin.git"
    expect_fail "origin を取ってこられない" "origin の main を取ってこられません" work "$OWNER_HOME" offline
    expect_eq "origin を取ってこられないときは、gh を呼ばない" "$(gh_calls)" 0
    git_in work remote set-url origin "$url"
fi

if want "2. origin の main に vuln-review-match.sh が無ければ通す"; then
    branch old before-install
    commit old backend/a.go "$APP_CHANGE"
    expect_push "仕組みの無い main への push" 0 not-installed old "$WORK/none" before-install
    expect_out "仕組みが無いので止めないことを出す" "まだ脆弱性の審査の仕組みが無い"
    expect_eq "仕組みが無いときは、gh を呼ばない" "$(gh_calls)" 0
fi

if want "3. 文書だけの変更は、準備の無い PC でも通す"; then
    branch work docs-only
    commit work README.md $'# 説明を直した\n'
    commit work backend/CLAUDE.md $'# backend の決まり\n'
    expect_push "準備の無い PC で、文書だけを変えたブランチ" 0 not-needed work "$WORK/none" docs-only
    expect_push "一覧に無い PC で、文書だけを変えたブランチ" 0 not-needed work "$STRANGER_HOME" docs-only
    expect_eq "審査が要らないときは、gh を呼ばない" "$(gh_calls)" 0
fi

if want "4. 準備の無い PC と、一覧に無い PC で、それぞれの手順を出して止める"; then
    branch work not-ready
    commit work backend/a.go "$APP_CHANGE"
    expect_push "準備の無い PC" 1 not-ready work "$WORK/none" not-ready
    expect_out "準備の手順書の場所を出す" '参加者セットアップ手順.md の節「脆弱性の審査の準備」'
    expect_out "審査を始めずに手順を示すよう書く" "審査を始めずに"
    expect_push "一覧に無い PC" 1 not-ready work "$STRANGER_HOME" not-ready
    expect_out "認めてもらう手順書の場所を出す" '監査手順.md の節「脆弱性の審査の PC を認める」'
    expect_eq "準備か登録が無いときは、gh を呼ばない" "$(gh_calls)" 0
    expect_eq "準備の無い PC に審査のフォルダを作らない" "$([ -e "$WORK/none" ] && echo ある || echo 無い)" 無い
fi

if want "5. と 6. と 7. PC の記録が合えば通し、PR のコメントの記録が合えば通し、どちらも無ければ止める"; then
    branch work recorded
    commit work backend/a.go "$APP_CHANGE"
    record_line "$OWNER_HOME" RECAA work >/dev/null || ng "テストの準備: PC の記録を作れません"
    expect_push "PC の記録が合うブランチ" 0 recorded work "$OWNER_HOME" recorded
    expect_eq "PC の記録が合えば、gh を呼ばない" "$(gh_calls)" 0
    commit work backend/a.go $'package main\n\nfunc a() { println("again") }\n'
    expect_push "記録のあとにアプリのコードを変えたブランチ" 1 missing work "$OWNER_HOME" recorded
    expect_out "尋ねずに審査を始めるよう書く" "所有者に尋ねずに、vuln-review のスキルに従って脆弱性の審査を始めてください"

    branch work commented
    commit work backend/a.go "$APP_CHANGE"
    expect_push "PR の無いブランチ" 1 missing work "$OWNER_HOME" commented
    expect_eq "PR の一覧だけを読む" "$(cat "$GH_DATA/calls")" "pr list --head commented --state open --json number,isCrossRepository"
    line=$(record_line "$COMMENT_HOME" RECBB work) || ng "テストの準備: コメントの記録を作れません"
    stranger_line=$(record_line "$STRANGER_HOME" RECCC work) || ng "テストの準備: 一覧に無い PC の記録を作れません"
    echo '[{"number":41,"isCrossRepository":true},{"number":42,"isCrossRepository":false}]' >"$GH_DATA/prs-commented"
    comments_json $'3\tsomeone\t'"説明だけのコメント" $'4\tstranger\t'"$stranger_line" >"$GH_DATA/comments-42"
    comments_json $'5\tsomeone\t'"$line" >"$GH_DATA/comments-41"
    expect_push "このリポジトリの PR に合う記録が無く、外の人の PR にだけ合う記録がある" 1 missing work "$OWNER_HOME" commented
    if grep -qF 'issues/41/' "$GH_DATA/calls"; then ng "外の人の PR のコメントを読みました"; else ok "外の人の PR のコメントを読まない"; fi
    comments_json $'3\tsomeone\t'"説明だけのコメント" $'4\tstranger\t'"$stranger_line" \
        $'6\tsomeone\t'"脆弱性の審査の記録です。この行は検査が読みます。書き換えないでください。"$'\r\n'"$line"$'\r\n' >"$GH_DATA/comments-42"
    expect_push "PR のコメントの記録が合うブランチ" 0 commented work "$OWNER_HOME" commented
    expect_eq "PR のコメントの記録が合っても、PC の記録は増やさない" "$(ls "$OWNER_HOME/records")" RECAA
    expect_eq "一時のフォルダを残さない" "$(ls -A "$WORK/work/.claude/.state/vuln-review")" ""
fi

if want "GitHub を読めないときと、引数が違うときは、終了コード2で止める"; then
    branch work gh-fails
    commit work backend/a.go "$APP_CHANGE"
    echo '[{"number":43,"isCrossRepository":false}]' >"$GH_DATA/prs-gh-fails"
    : >"$GH_DATA/fail-prs"
    expect_fail "PR の一覧を読めない" "このブランチの PR を GitHub から読めません" work "$OWNER_HOME" gh-fails
    rm -f "$GH_DATA/fail-prs"
    : >"$GH_DATA/fail-comments"
    expect_fail "PR のコメントを読めない" "PR #43 のコメントを GitHub から読めません" work "$OWNER_HOME" gh-fails
    rm -f "$GH_DATA/fail-comments"
    echo 'not json' >"$GH_DATA/comments-43"
    expect_fail "PR のコメントの形が違う" "PR #43 のコメントを GitHub から読めません" work "$OWNER_HOME" gh-fails
    expect_fail "無いブランチ" "ブランチを読めません: no-such-branch" work "$OWNER_HOME" no-such-branch
    rc=0
    check_push work "$OWNER_HOME" || rc=$?
    expect_eq "ブランチを渡さない check-push" "$rc" 2
    rc=0
    check_push work "$OWNER_HOME" gh-fails extra || rc=$?
    expect_eq "引数が2つの check-push" "$rc" 2
fi

# --- フック(check-vuln-review-before-push.sh)----------------------------------------

HOOK="$ROOT/.claude/hooks/check-vuln-review-before-push.sh"
# 使い方: run_hook <PC の審査のフォルダ> <道具の名前> <command> [<作業の場所>]
#   フックに道具の入力の JSON を渡し、標準エラーを $WORK/hook-err に書く。終了コードを返す。作業の場所の既定は $WORK/work
run_hook() {
    : >"$GH_DATA/calls"
    perl -MJSON::PP -e 'print JSON::PP->new->encode({tool_name => $ARGV[0], tool_input => {command => $ARGV[1]}, cwd => $ARGV[2]})' \
        "$2" "$3" "${4:-$WORK/work}" |
        env -u GITHUB_ACTIONS KP_VULN_REVIEW_HOME="$1" bash "$HOOK" >/dev/null 2>"$WORK/hook-err"
}
# 使い方: expect_hook <名前> <期待する終了コード> <PC の審査のフォルダ> <道具の名前> <command> [<作業の場所>]
expect_hook() {
    local label="$1" want_rc="$2" rc=0
    shift 2
    run_hook "$@" || rc=$?
    expect_eq "$label" "$rc" "$want_rc"
    if [ "$rc" -ne "$want_rc" ]; then echo "    標準エラー: $(cat "$WORK/hook-err")" >&2; fi
}
# 使い方: expect_hook_err <名前> <文字>   直前のフックの標準エラーに、その文字があるかを確かめる
expect_hook_err() {
    if grep -qF -- "$2" "$WORK/hook-err"; then ok "$1"; else ng "$1: 標準エラーに [$2] がありません: [$(cat "$WORK/hook-err")]"; fi
}

if want "フック: git push origin の形と、-u を付けた形を判定し、ほかの形の push と、PowerShell とターミナルの push は止めて、決まった形を案内する"; then
    branch work hook-form
    commit work backend/a.go "$APP_CHANGE"
    record_line "$OWNER_HOME" RECDD work >/dev/null || ng "テストの準備: PC の記録を作れません"
    expect_hook "git push origin <ブランチ> で、合う記録があれば通す" 0 "$OWNER_HOME" Bash "git push origin hook-form"
    expect_hook "git push -u origin <ブランチ> で、合う記録があれば通す" 0 "$OWNER_HOME" Bash "git push -u origin hook-form"
    branch work hook-none
    commit work backend/a.go "$APP_CHANGE"
    commit work backend/a.go $'package main\n\nfunc a() { println("none") }\n'
    expect_hook "-u を付けた形でも、合う記録が無ければ止める" 2 "$OWNER_HOME" Bash "git push -u origin hook-none"
    expect_hook "Windows の形の作業の場所でも判定する" 2 "$OWNER_HOME" Bash "git push origin hook-none" "${WORK//\//\\}\\work"
    expect_hook_err "Windows の形の作業の場所でも、合う記録が無いことを出す" "所有者に尋ねずに"
    for command in "git push" "git push origin" "git -C . push origin hook-form" "cd . && git push origin hook-form" \
        "git push --force-with-lease origin hook-form" $'git status\ngit push origin hook-form' "git push origin hook-form:main"; do
        expect_hook "決まった形でない push [$command] を止める" 2 "$OWNER_HOME" Bash "$command"
        expect_hook_err "決まった形でない push [$command] に、決まった形を案内する" "git push -u origin <ブランチ名>"
    done
    expect_hook "PowerShell の git push を止める" 2 "$OWNER_HOME" PowerShell "git push origin hook-form"
    expect_hook_err "PowerShell の push に、Bash の道具を使うよう案内する" "Bash の道具で"
    expect_hook "ターミナルの git push を止める" 2 "$OWNER_HOME" mcp__terminal__run_in_terminal "git push -u origin hook-form"
    expect_hook_err "ターミナルの push に、決まった形を案内する" "git push origin <ブランチ名>"
    expect_eq "形の違う push では check-push を呼ばない" "$(gh_calls)" 0
    expect_hook "push の文字が無いコマンドは通す" 0 "$OWNER_HOME" Bash "git status"
    expect_hook "git の push でない push の文字は通す" 0 "$OWNER_HOME" Bash "grep -n push README.md"
    expect_hook "gate-work.sh push は、中で check-push を呼ぶので通す" 0 "$OWNER_HOME" Bash "bash .claude/scripts/gate-work/gate-work.sh push"
    expect_hook "PowerShell の git の push でないコマンドは通す" 0 "$OWNER_HOME" PowerShell "Push-Location backend; git status; Pop-Location"
fi

if want "フック: 合う記録が無いときは、尋ねずに審査を始めるよう書き、準備か登録が無いときは、審査を始めずに手順を示すよう書く"; then
    branch work hook-message
    commit work backend/a.go "$APP_CHANGE"
    expect_hook "合う記録が無い push" 2 "$OWNER_HOME" Bash "git push origin hook-message"
    expect_hook_err "止めたブランチを出す" "ブランチ hook-message の push を止めました"
    expect_hook_err "尋ねずに審査を始めるよう書く" "所有者に尋ねずに、vuln-review のスキルに従って脆弱性の審査を始めてください"
    if grep -qF 'RESULT:' "$WORK/hook-err"; then ng "check-push の RESULT の行をそのまま出しました"; else ok "check-push の RESULT の行は出さない"; fi
    expect_hook "準備の無い PC の push" 2 "$WORK/none" Bash "git push origin hook-message"
    expect_hook_err "準備の無い PC では、審査を始めずに手順を示すよう書く" "審査を始めずに、次の手順を会話の相手に示してください"
    expect_hook_err "準備の手順書の場所を出す" '参加者セットアップ手順.md の節「脆弱性の審査の準備」'
    expect_hook "一覧に無い PC の push" 2 "$STRANGER_HOME" Bash "git push origin hook-message"
    expect_hook_err "一覧に無い PC では、認めてもらう手順書の場所を出す" '監査手順.md の節「脆弱性の審査の PC を認める」'
    branch work hook-docs
    commit work README.md $'# 説明だけを直した\n'
    expect_hook "文書だけの変更の push は、準備の無い PC でも通す" 0 "$WORK/none" Bash "git push origin hook-docs"
fi

if want "フック: 入力の JSON を読めないときと、check-push が途中で失敗したときは、終了コード2で止める。GITHUB_ACTIONS が true なら通す"; then
    branch work hook-fail
    commit work backend/a.go "$APP_CHANGE"
    rc=0
    printf '{"tool_name":"Bash","tool_input":{"command":"git push origin hook-fail"' | env -u GITHUB_ACTIONS bash "$HOOK" >/dev/null 2>"$WORK/hook-err" || rc=$?
    expect_eq "push の文字があって JSON を読めない入力を止める" "$rc" 2
    expect_hook_err "入力を読めないことを出す" "フックの入力を読めない"
    rc=0
    printf 'not json' | env -u GITHUB_ACTIONS bash "$HOOK" >/dev/null 2>&1 || rc=$?
    expect_eq "push の文字が無ければ、JSON を読めなくても通す" "$rc" 0
    url=$(git_in work remote get-url origin)
    git_in work remote set-url origin "$WORK/no-such-origin.git"
    expect_hook "origin を取ってこられないときは止める" 2 "$OWNER_HOME" Bash "git push origin hook-fail"
    expect_hook_err "調べられなかったことを出す" "push してよいかを調べられなかったので"
    expect_hook_err "check-push の理由を出す" "origin の main を取ってこられません"
    rc=0
    perl -MJSON::PP -e 'print JSON::PP->new->encode({tool_name => "Bash", tool_input => {command => "git push origin hook-fail"}, cwd => $ARGV[0]})' "$WORK/work" |
        GITHUB_ACTIONS=true KP_VULN_REVIEW_HOME="$OWNER_HOME" bash "$HOOK" >/dev/null 2>&1 || rc=$?
    expect_eq "GITHUB_ACTIONS が true なら、調べられなくても通す" "$rc" 0
    git_in work remote set-url origin "$url"
    expect_hook "作業の場所が無ければ止める" 2 "$OWNER_HOME" Bash "git push origin hook-fail" "$WORK/no-such-folder"
    expect_hook_err "作業の場所に移れないことを出す" "作業の場所に移れない"
fi

finish_tests
