#!/usr/bin/env bash
# =====================================================================
# vuln-review-ci.sh の自動テスト
#
# 一時の origin に main と PR の head(refs/pull/<番号>/head)を作り、main を取り出した作業フォルダでスクリプトを動かす。
# gh と claude は偽物に替える。
#   偽の gh: $WORK/pr.json を PR、$WORK/pages を PR のコメントとして出す。
#     非公開のリポジトリの prs/<番号>.md は $WORK/remote.md に置き、無ければ HTTP 404 で失敗する。
#     PUT は $WORK/remote.md を書き換え、POST のコメントは keirekipro-ci[bot] のコメントとして $WORK/pages に足す。
#   偽の claude: $WORK/claude_mode の場合の名前に合わせて、stream-json の出力を作る。
#     $WORK/claude.plan に「<受け持ち> <何回目か> <場合の名前>」の行があれば、その回だけ、その場合の出力を作る。
#     呼ばれるたびに、受け持ちの番号を $WORK/claude.calls に1行足す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/vuln-review-ci.sh"
APP_TREE="$(dirname "$TESTS_DIR")/vuln-review-app-tree.pl"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

export LC_ALL=C
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE AGAIN GH_TOKEN FINDINGS_TOKEN CLAUDE_CODE_OAUTH_TOKEN HAS_KEYS HEAD_REPO BASE_REPO HEAD_REF LABELS
NAMESPACE=keirekipro-vuln-review
PR=7

mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${GH_TOKEN:-}" "$*" >>"$FAKE_DIR/gh.log"
case "$*" in
    *"--method PUT"*contents/prs/*)
        [ -e "$FAKE_DIR/put_fail" ] && exit 1
        sha=
        for a in "$@"; do
            case "$a" in
                content=*) printf '%s' "${a#content=}" | base64 -d >"$FAKE_DIR/remote.md" ;;
                sha=*) sha="${a#sha=}" ;;
            esac
        done
        printf '%s\n' "$sha" >"$FAKE_DIR/put_sha_arg"
        echo "sha$(($(cat "$FAKE_DIR/puts" 2>/dev/null || echo 0) + 1))" >"$FAKE_DIR/remote_sha"
        echo "$(($(cat "$FAKE_DIR/puts" 2>/dev/null || echo 0) + 1))" >"$FAKE_DIR/puts"
        echo '{}'
        ;;
    *contents/prs/*)
        if [ ! -e "$FAKE_DIR/remote.md" ]; then
            echo 'gh: Not Found (HTTP 404)' >&2
            exit 1
        fi
        perl -MJSON::PP -MMIME::Base64 -e '
            open my $in, "<:raw", $ARGV[0] or exit 1;
            print JSON::PP->new->encode({ content => encode_base64(do { local $/; <$in> }), sha => $ARGV[1] });
        ' "$FAKE_DIR/remote.md" "$(cat "$FAKE_DIR/remote_sha")"
        ;;
    *"--method PATCH"*)
        echo '{}'
        ;;
    *"--method POST"*issues/*/comments*)
        for a in "$@"; do
            case "$a" in body=*) body="${a#body=}" ;; esac
        done
        perl -MJSON::PP -e 'print JSON::PP->new->canonical->encode([{ id => 900, user => { login => "keirekipro-ci[bot]", type => "Bot" }, body => $ARGV[0] }])' \
            "$body" >>"$FAKE_DIR/pages"
        echo '{}'
        ;;
    *issues/*/comments*) cat "$FAKE_DIR/pages" ;;
    *pulls/*) cat "$FAKE_DIR/pr.json" ;;
    *) exit 1 ;;
esac
EOF
# env -i で動かされるので、偽物の場所は自分の場所から求める
cat >"$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
fake="$(cd "$(dirname "$0")/.." && pwd)"
printf '%s\n' "$@" >"$fake/claude.args"
pwd >"$fake/claude.cwd"
env >"$fake/claude.env"
cat >"$fake/claude.stdin"
mode=$(cat "$fake/claude_mode")
part=$(sed -n 's/^- 受け持ち: \([0-9]*\) .*/\1/p' "$fake/claude.stdin")
part=${part:-1}
echo "$part" >>"$fake/claude.calls"
nth=$(grep -c -x "$part" "$fake/claude.calls")
planned=$(sed -n "s/^$part $nth //p" "$fake/claude.plan" 2>/dev/null)
mode=${planned:-$mode}
case "$mode" in
    timeout) exit 124 ;;
esac
exec perl -MJSON::PP -e '
    my ($mode, $cwd) = @ARGV;
    my $in = do { local $/; <STDIN> };
    my @ids = $in =~ /^- REVIEW_ID: (\S+)$/mg;
    my $id = $ids[-1];
    my $j = JSON::PP->new->canonical;
    my @diffs = sort glob("$cwd/diff/*.diff");
    my $model = $mode eq "badmodel" ? "claude-sonnet-5-5" : "claude-opus-5-5";
    my @uses;
    for my $d (@diffs) {
        if ($mode eq "partial") { push @uses, { file_path => $d, offset => 10 } }
        elsif ($mode eq "relative") { (my $r = $d) =~ s{\A\Q$cwd\E/}{}; push @uses, { file_path => $r } }
        elsif ($mode eq "limit_ok") { push @uses, { file_path => $d, offset => 1, limit => 2000 } }
        else { push @uses, { file_path => $d } }
    }
    print $j->encode({ type => "system", subtype => "init", model => $model }), "\n";
    print $j->encode({ type => "assistant", message => { model => $model, content => [
        map { { type => "tool_use", name => "Read", input => $_ } } @uses ] } }), "\n";
    print $j->encode({ type => "assistant", message => { model => "<synthetic>", content => [] } }), "\n";
    my $findings = $mode =~ /finding/ ? 1 : 0;
    my $report = "- REVIEW_ID: $id\n- READ_ALL: yes\n- FINDINGS: $findings\n\n## 読んだ道筋\n\n差分を読んだ。\n";
    $report .= "\n### FINDING 1\n\n- KIND: injection\n- PLACE: backend/internal/user.go:4\n- SAME_AS: none\n\n秘密の指摘の文。\n"
        if $findings;
    $report =~ s/^- (?=[A-Z_]+:)//mg if $mode =~ /^nodash/;
    $report = "審査しました。\n\n```markdown\n$report```\n" if $mode =~ /fenced/;
    $report =~ s/READ_ALL: yes/READ_ALL: no/ if $mode =~ /^readall_no/;
    $report =~ s/^- READ_ALL: yes\n//m if $mode eq "nofield";
    $report =~ s/^(?=- READ_ALL: yes\n)/READ_ALL: no\n/m if $mode eq "twofields";
    $report =~ s/^- READ_ALL: yes\n\K/- READ_ALL: no 一部のファイルを読めなかった\n/m if $mode eq "twofields_words";
    $report = "- READ_ALL: no\n\n```markdown\n$report```\n" if $mode eq "twofields_outside";
    $report =~ s/^- REVIEW_ID: \K\S+/WRONG/m if $mode eq "wrongid";
    $report =~ s/^- FINDINGS: \K0/1/m if $mode eq "countonly";
    $report =~ s/KIND: injection/KIND: 注入/ if $mode eq "badkind_finding";
    $report =~ s/^- FINDINGS: 1\n//m, $report =~ s/^### (?=FINDING 1)/#### /m if $mode eq "badheading_finding";
    my %r = (type => "result", subtype => "success", is_error => JSON::PP::false, result => $report);
    %r = (%r, is_error => JSON::PP::true, result => "Failed to authenticate. API Error: 401") if $mode eq "auth";
    %r = (%r, is_error => JSON::PP::true, result => "You'"'"'ve hit your limit") if $mode eq "usage";
    %r = (%r, subtype => "error_max_turns", is_error => JSON::PP::true, result => "") if $mode eq "maxturns";
    print $j->encode(\%r), "\n";
' "$mode" "$PWD" <"$fake/claude.stdin"
EOF
chmod +x "$WORK/bin/gh" "$WORK/bin/claude"
export FAKE_DIR="$WORK"
export PATH="$WORK/bin:$PATH"

cd "$WORK" || exit 1
git init -q --bare -b main origin.git || exit 1
git init -q -b main dev || exit 1
cd "$WORK/dev" || exit 1
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false
git config commit.gpgsign false
git remote add origin ../origin.git
mkdir -p backend/internal docs .github/vuln-review
cat >backend/internal/user.go <<'EOF'
package internal

func showUser(id string) error {
	user := find(id)
	return render(user)
}
EOF
echo '手順' >docs/guide.md
: >.github/vuln-review/allowed_signers
git add -A && git commit -q -m '最初のコミット' || exit 1
git push -q origin main || exit 1
ROOT=$(git rev-parse HEAD)

# main を取り出した CI の作業フォルダ。審査役の指示の文書は、取り出した main にあるものとして置く
git clone -q "$WORK/origin.git" "$WORK/ci" || exit 1
mkdir -p "$WORK/ci/.claude/agents"
cat >"$WORK/ci/.claude/agents/vuln-reviewer.md" <<'EOF'
---
name: vuln-reviewer
tools: Read, Grep, Glob
---

# vuln-reviewer

審査役の指示の本文。
- REVIEW_ID: K7Q2M
EOF

# 使い方: save <メッセージ>   開発のリポジトリの変更をすべてコミットし、PR の head として origin に送る
save() {
    git add -A && git commit -q -m "$1" && git push -q -f origin "HEAD:refs/pull/$PR/head"
    HEAD_SHA=$(git rev-parse HEAD)
    printf '{"state":"open","number":%d,"head":{"sha":"%s"}}\n' "$PR" "$HEAD_SHA" >"$WORK/pr.json"
}

# PR のブランチを最初のコミットから作り直し、偽物の状態を消す
start_pr() {
    cd "$WORK/dev" || exit 1
    git checkout -q -B main "$ROOT"
    git push -q -f origin main
    git checkout -q -B pr
    rm -f "$WORK"/gh.log "$WORK"/remote.md "$WORK"/remote_sha "$WORK"/puts "$WORK"/put_sha_arg "$WORK"/put_fail \
        "$WORK"/claude.*
    : >"$WORK/pages"
    echo ok >"$WORK/claude_mode"
}

# 使い方: change_app <中身>   アプリのコードを変えて PR に送る
change_app() {
    printf 'package internal\n\nfunc showUser(id string) error {\n\t%s\n\treturn render(user)\n}\n' "$1" \
        >backend/internal/user.go
    save "アプリのコードを変える"
}

# 差分のファイルの合計が受け持ち2つ分の上限(320KB)を超えるファイルを足し、受け持ちが3つになる変更を PR に送る
change_app_3_parts() {
    perl -e 'print "package internal\n\n"; printf "// %05d %s\n", $_, "x" x 40 for 1 .. 7500' >backend/internal/big.go
    change_app "$1"
}

# 使い方: ci <サブコマンド> [引数…]   CI の作業フォルダでスクリプトを動かし、終了コードを RC に入れる
ci() {
    : >"$WORK/out"
    RC=0
    (cd "$WORK/ci" && GITHUB_OUTPUT="$WORK/out" RUNNER_TEMP="$WORK/rt" GITHUB_REPOSITORY=o/r FINDINGS_REPO=o/f \
        bash "$SCRIPT" "$@") >"$WORK/stdout" 2>"$WORK/stderr" || RC=$?
}
out() { sed -n "s/^$1=//p" "$WORK/out" | tail -n 1; }

# 使い方: review_round   check から publish までを、ワークフローの順で流す
review_round() {
    ci check "$PR"
    [ "$RC" -eq 0 ] && [ "$(out need)" = true ] || return 0
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    [ "$RC" -eq 0 ] && [ "$(out action)" = review ] || return 0
    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    [ "$RC" -eq 0 ] && [ "$(out publish)" = true ] || return 0
    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish "$PR"
}

# 非公開のリポジトリの状態の欄を出す
state() {
    perl -MJSON::PP -e '
        my $key = shift;
        while (<STDIN>) {
            next unless /\A<!-- vuln-review-ci-state (\{.*\}) -->/;
            print JSON::PP->new->decode($1)->{$key} // "";
            last;
        }
    ' "$1" <"$WORK/remote.md" 2>/dev/null
}
mkdir -p "$WORK/rt"

# 使い方: allow_case <名前> <期待する review> <HAS_KEYS> <HEAD_REPO> <HEAD_REF> <LABELS>
allow_case() {
    HAS_KEYS="$3" HEAD_REPO="$4" BASE_REPO=o/r HEAD_REF="$5" LABELS="$6" ci allow
    expect_eq "$1" "$RC $(out review)" "0 $2"
}

if want allow; then
    allow_case "このリポジトリのブランチの PR で、秘密の値があれば審査する" true true o/r feat/a '[]'
    allow_case "ラベルがあっても、canary でなければ審査する" true true o/r feat/a '["dependencies","canary-x"]'
    allow_case "canary/ のブランチの PR は審査しない" false true o/r canary/unreviewed-code '[]'
    allow_case "canary のラベルの PR は審査しない" false true o/r feat/a '["canary"]'
    allow_case "fork の PR は、秘密の値があっても審査しない" false true x/r main '[]'
    allow_case "秘密の値が無ければ審査しない(Dependabot の PR)" false false o/r dependabot/npm/x '[]'
    allow_case "秘密の値の欄が空なら審査しない" false '' o/r feat/a '[]'
    if grep -q '::error::' "$WORK/stdout" "$WORK/stderr"; then ng "審査しないことを失敗の文で出さない"; else ok "審査しないことを失敗の文で出さない"; fi
    HAS_KEYS=true HEAD_REPO=o/r BASE_REPO=o/r HEAD_REF=feat/a LABELS='not json' ci allow
    expect_eq "ラベルの一覧の形が違えば失敗で終わる" "$RC" "1"
    HAS_KEYS=true HEAD_REPO=o/r HEAD_REF=feat/a LABELS='[]' ci allow
    expect_eq "BASE_REPO が無ければ失敗で終わる" "$RC" "1"
fi

if want check; then
    start_pr
    echo '手順を直す' >docs/guide.md
    save "文書だけを変える"
    ci check "$PR"
    expect_eq "文書だけの変更は審査しない" "$RC $(out need) $(out head)" "0 false $HEAD_SHA"
    change_app 'user := findSafe(id)'
    ci check "$PR"
    expect_eq "アプリのコードの変更に記録が無ければ審査する" "$RC $(out need) $(out head)" "0 true $HEAD_SHA"
    if grep -q '::error::' "$WORK/stdout" "$WORK/stderr"; then ng "判定の文をログに出さない"; else ok "判定の文をログに出さない"; fi
    printf '{"state":"closed","head":{"sha":"%s"}}' "$HEAD_SHA" >"$WORK/pr.json"
    ci check "$PR"
    expect_eq "閉じた PR は審査しない" "$RC $(out need)" "0 false"
    rm -f "$WORK/gh.log"
    ci check "$PR" "$HEAD_SHA"
    expect_eq "head を渡せば、PR の状態を読まずにその head を調べる" "$RC $(out need) $(out head)" "0 true $HEAD_SHA"
    if grep -q "pulls/" "$WORK/gh.log"; then ng "head を渡せば PR を読まない"; else ok "head を渡せば PR を読まない"; fi
    ci check "$PR" abc
    expect_eq "渡した head の形が違えば失敗で終わる" "$RC" "1"
    echo 'broken' >"$WORK/pr.json"
    ci check "$PR"
    expect_eq "PR を読めなければ失敗で終わる" "$RC" "1"
fi

if want recorded; then
    start_pr
    change_app 'user := findSafe(id)'
    mkdir -p backend/.claude
    echo '指示' >backend/.claude/notes.md
    save "指示の文書を足す"
    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    expect_eq "状態が無ければ審査する" "$RC $(out action)" "0 review"
    m="$WORK/rt/vuln-review-ci/materials"
    if [ -f "$m/diff/001.diff" ] && [ -f "$m/after/backend/internal/user.go" ] && [ -f "$m/before/backend/internal/user.go" ] &&
        grep -q '認めた指摘はありません' "$m/accepted.md"; then
        ok "材料のフォルダに差分と写しと認めた指摘の控えを書く"
    else
        ng "材料のフォルダに差分と写しと認めた指摘の控えを書く"
    fi
    if [ -e "$m/after/backend/.claude/notes.md" ]; then ng ".claude/ の下を写しに書き出さない"; else ok ".claude/ の下を写しに書き出さない"; fi
    expect_eq "状態は読むトークンで読む" "$(grep -c '^read-token .*contents/prs/7.md' "$WORK/gh.log")" "1"

    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    expect_eq "Claude が審査を終えれば結果を書く" "$RC $(out publish)" "0 true"
    expect_eq "Claude は材料のフォルダで動く" "$(cat "$WORK/claude.cwd")" "$m"
    if grep -q -e '^GH_TOKEN=' -e '^FINDINGS_TOKEN=' -e '^GITHUB_' "$WORK/claude.env"; then
        ng "Claude に GitHub のトークンと環境変数を渡さない"
    else
        ok "Claude に GitHub のトークンと環境変数を渡さない"
    fi
    expect_eq "Claude に鍵だけを渡す" "$(grep -c '^CLAUDE_CODE_OAUTH_TOKEN=claude-key$' "$WORK/claude.env")" "1"
    expect_eq "Claude に読む道具だけを渡す" "$(grep -A1 -x -- '--tools' "$WORK/claude.args" | tail -n 1)" "Read,Grep,Glob"
    expect_eq "Claude を Opus で動かす" "$(grep -A1 -x -- '--model' "$WORK/claude.args" | tail -n 1)" "opus"
    if grep -q '^name: vuln-reviewer' "$WORK/claude.stdin"; then ng "審査役の文書の冒頭の設定を渡さない"; else ok "審査役の文書の冒頭の設定を渡さない"; fi
    if grep -q '審査役の指示の本文' "$WORK/claude.stdin" && grep -q '^脆弱性の審査をしてください。' "$WORK/claude.stdin"; then
        ok "審査役の指示と依頼文を渡す"
    else
        ng "審査役の指示と依頼文を渡す"
    fi
    if grep -q '"deny"' "$WORK/rt/vuln-review-ci/settings.json" && grep -q '"Bash"' "$WORK/rt/vuln-review-ci/settings.json"; then
        ok "設定で Bash を断る"
    else
        ng "設定で Bash を断る"
    fi

    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish "$PR"
    expect_eq "結果を書き終える" "$RC" "0"
    expect_eq "記録のコメントを App のトークンで付ける" "$(grep -c '^comment-token api --method POST repos/o/r/issues/7/comments' "$WORK/gh.log")" "1"
    expect_eq "結果を書くトークンで非公開のリポジトリに書く" "$(grep -c '^write-token api --method PUT repos/o/f/contents/prs/7.md' "$WORK/gh.log")" "1"
    expect_eq "初めて書くときは sha を渡さない" "$(cat "$WORK/put_sha_arg")" ""
    expect_eq "状態は recorded" "$(state status)" "recorded"
    expect_eq "状態に head を書く" "$(state head)" "$HEAD_SHA"
    if grep -q '秘密の指摘の文' "$WORK/stdout" "$WORK/stderr"; then ng "ログに報告を出さない"; else ok "ログに報告を出さない"; fi

    ci check "$PR"
    expect_eq "App が付けた記録で、検査が合う記録を見つける" "$RC $(out need)" "0 false"

    change_app 'user := findSafer(id)'
    review_round
    expect_eq "コードが変わればもう一度審査し、記録のコメントを書き換える" "$(grep -c '^comment-token api --method PATCH repos/o/r/issues/comments/900' "$WORK/gh.log")" "1"
    expect_eq "2回目に書くときは前の sha を渡す" "$(cat "$WORK/put_sha_arg")" "sha1"
fi

if want remaining; then
    start_pr
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    review_round
    expect_eq "指摘があれば記録のコメントを付けない" "$(grep -c -- "--method POST" "$WORK/gh.log")" "0"
    expect_eq "状態は remaining" "$(state status) $(state remaining_count)" "remaining 1"
    if grep -q '秘密の指摘の文' "$WORK/remote.md" && grep -q '場所: backend/internal/user.go:4' "$WORK/remote.md"; then
        ok "指摘を非公開のリポジトリに書く"
    else
        ng "指摘を非公開のリポジトリに書く"
    fi
    if grep -q '秘密の指摘の文' "$WORK/stdout" "$WORK/stderr"; then ng "ログに指摘を出さない"; else ok "ログに指摘を出さない"; fi

    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    expect_eq "変更が同じなら審査し直さない" "$RC $(out action) $(out reason)" "0 skip remaining"
    if grep -q -e remaining -e "指摘" "$WORK/stdout" "$WORK/stderr"; then ng "審査しない理由をログに出さない"; else ok "審査しない理由をログに出さない"; fi

    git commit -q --allow-empty -m '空のコミット' && git push -q -f origin "HEAD:refs/pull/$PR/head"
    HEAD_SHA=$(git rev-parse HEAD)
    printf '{"state":"open","head":{"sha":"%s"}}' "$HEAD_SHA" >"$WORK/pr.json"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$HEAD_SHA"
    expect_eq "アプリのコードの変更が同じなら、head が変わっても審査し直さない" "$(out action) $(out reason)" "skip remaining"
    AGAIN=true FINDINGS_TOKEN=read-token ci prepare "$PR" "$HEAD_SHA"
    expect_eq "AGAIN なら審査し直す" "$(out action)" "review"

    for n in 2 3; do
        change_app "user := findRaw$n(id)"
        review_round
    done
    expect_eq "指摘が残った審査を数える" "$(state remaining_count)" "3"
    change_app 'user := findRaw4(id)'
    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    expect_eq "指摘が残った審査が3回続けば止まる" "$(out action) $(out reason)" "skip limit"
    echo ok >"$WORK/claude_mode"
    AGAIN=true review_round
    expect_eq "AGAIN で審査して指摘が無ければ、数を0にする" "$(state status) $(state remaining_count)" "recorded 0"
fi

# 使い方: incomplete_case <名前> <偽の claude の場合> <報告の理由の一部>
incomplete_case() {
    start_pr
    change_app 'user := findX(id)'
    echo "$2" >"$WORK/claude_mode"
    review_round
    expect_eq "$1: 状態は incomplete" "$(state status) $(state incomplete_count)" "incomplete 1"
    if grep -q -- "$3" "$WORK/remote.md"; then ok "$1: 理由を書く"; else ng "$1: 理由を書く($(grep '^- 受け持ち' "$WORK/remote.md"))"; fi
    expect_eq "$1: 初めの1回と審査し直しの2回で止める" "$(grep -c . "$WORK/claude.calls")" "3"
    if grep -q -- "--method POST" "$WORK/gh.log"; then
        ng "$1: 記録のコメントを付けない"
    else
        ok "$1: 記録のコメントを付けない"
    fi
}

if want incomplete; then
    incomplete_case "モデル" badmodel "Opus の系統ではありません"
    incomplete_case "範囲を絞った Read" partial "範囲を絞らない Read で読んでいません"
    incomplete_case "READ_ALL" readall_no "読み切れていません"
    incomplete_case "往復の上限" maxturns "往復の上限"
    incomplete_case "時間切れ" timeout "時間で打ち切りました"

    # 同じ変更で3回続けて済まなければ止まる
    for _ in 2 3; do
        review_round
    done
    expect_eq "済まなかった審査を数える" "$(state incomplete_count)" "3"
    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    expect_eq "同じ変更で3回続けて済まなければ止まる" "$(out action) $(out reason)" "skip stuck"
    change_app 'user := findY(id)'
    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    expect_eq "変更が変われば審査する" "$(out action)" "review"
fi

if want report_forms; then
    for mode in fenced relative limit_ok nodash nodash_fenced; do
        start_pr
        change_app 'user := findZ(id)'
        echo "$mode" >"$WORK/claude_mode"
        review_round
        expect_eq "$mode: 報告を読める" "$(state status)" "recorded"
    done
    start_pr
    change_app 'user := findZ(id)'
    echo nodash_finding >"$WORK/claude_mode"
    review_round
    expect_eq "欄の頭の「- 」が無くても指摘を読める" "$(state status) $(grep -c '^- 場所: backend/internal/user.go:4$' "$WORK/remote.md")" "remaining 1"
    start_pr
    change_app 'user := findZ(id)'
    echo nodash_fenced_finding >"$WORK/claude_mode"
    review_round
    expect_eq "コードブロックの中の「- 」が無い報告から、囲みの行を除いて指摘を読む" \
        "$(state status) $(grep -m 1 -A 1 '^秘密の指摘の文。$' "$WORK/remote.md" | tail -n 1)" "remaining "
fi

if want broken_fields; then
    incomplete_case "欄が無い" nofield "報告の欄 READ_ALL を読めません"
    incomplete_case "同じ欄が2つある" twofields "報告の欄 READ_ALL を読めません"
    incomplete_case "同じ欄の2つめの値に言葉が続く" twofields_words "報告の欄 READ_ALL を読めません"
    incomplete_case "同じ欄がコードブロックの外にもある" twofields_outside "報告の欄 READ_ALL を読めません"
    incomplete_case "審査の番号が違う" wrongid "REVIEW_ID が審査の番号と違います"
fi

# 使い方: retry_run <claude.plan の行…>   受け持ちが3つの PR を審査し、CI のログを $WORK/run.log に残す
retry_run() {
    start_pr
    change_app_3_parts 'user := findR(id)'
    printf '%s\n' "$@" >"$WORK/claude.plan"
    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    cat "$WORK/stdout" "$WORK/stderr" >"$WORK/run.log"
    PUBLISH=$(out publish)
    [ "$PUBLISH" = true ] || return 0
    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish "$PR"
    cat "$WORK/stdout" "$WORK/stderr" >>"$WORK/run.log"
}
calls() { tr '\n' ' ' <"$WORK/claude.calls"; }

if want retry; then
    retry_run "2 1 readall_no"
    expect_eq "済まなかった受け持ちだけを審査し直す" "$(calls)" "1 2 2 3 "
    expect_eq "審査し直して済めば記録を付ける" "$(state status) $(state incomplete_count)" "recorded 0"
    if grep -q '^## 審査が済まなかった回の理由$' "$WORK/remote.md" && grep -q '^- 受け持ち 2 の 1 回目: .*読み切れていません' "$WORK/remote.md"; then
        ok "審査し直した理由を非公開のリポジトリに書く"
    else
        ng "審査し直した理由を非公開のリポジトリに書く"
    fi

    retry_run "1 1 maxturns" "1 2 nofield" "3 1 readall_no"
    expect_eq "回数は受け持ちごとに数える" "$(calls) $(state status)" "1 1 1 2 3 3  recorded"

    retry_run "2 1 nofield" "2 2 readall_no" "2 3 maxturns"
    expect_eq "3回とも済まなければ、残りの受け持ちを審査して終える" "$(calls)" "1 2 2 2 3 "
    expect_eq "3回とも済まなければ incomplete にし、検査1回を1と数える" "$(state status) $(state incomplete_count)" "incomplete 1"
    if grep -q '^## 審査が済まなかった理由$' "$WORK/remote.md" && [ "$(grep -c '^- 受け持ち 2 の [123] 回目: ' "$WORK/remote.md")" = 3 ]; then
        ok "すべての回の理由を非公開のリポジトリに書く"
    else
        ng "すべての回の理由を非公開のリポジトリに書く"
    fi
fi

if want retry_findings; then
    retry_run "2 1 readall_no_finding"
    expect_eq "済まなかった回の指摘は、審査し直して指摘が無くても残す" "$(calls) $(state status)" "1 2 2 3  remaining"
    expect_eq "済まなかった回の指摘を書く" "$(grep -c '^- 場所: backend/internal/user.go:4$' "$WORK/remote.md")" "1"
    expect_eq "記録のコメントを付けない" "$(grep -c -- '--method POST' "$WORK/gh.log")" "0"
    if grep -q -e '秘密の指摘の文' -e remaining "$WORK/run.log"; then ng "審査し直したときもログに指摘を出さない"; else ok "審査し直したときもログに指摘を出さない"; fi

    for mode in badkind_finding badheading_finding countonly; do
        retry_run "2 1 $mode"
        expect_eq "$mode: 欄を読めなかった指摘があれば、審査し直して指摘が無くても残す" "$(calls) $(state status) $(grep -c '^- 場所: 不明$' "$WORK/remote.md")" "1 2 2 3  remaining 1"
    done
fi

if want retry_unavailable; then
    retry_run "2 1 readall_no" "2 2 usage"
    expect_eq "審査し直しの途中で使用量の上限に届けば、結果を書かずに終える" "$(calls) $PUBLISH" "1 2 2  false"
    retry_run "2 1 readall_no_finding" "2 2 usage"
    expect_eq "使用量の上限に届いても、審査し直す前の回の指摘を残す" "$(calls) $PUBLISH $(state status)" "1 2 2  true remaining"
    if grep -q '^- 受け持ち 3 を審査していません$' "$WORK/remote.md"; then ok "審査していない受け持ちを書く"; else ng "審査していない受け持ちを書く"; fi

    retry_run "3 1 timeout"
    expect_eq "時間切れの受け持ちだけを審査し直す" "$(calls) $(state status)" "1 2 3 3  recorded"

    retry_run "2 1 readall_no" "2 2 nofield" "2 3 usage"
    expect_eq "2回目の審査し直しで使用量の上限に届けば、済まなかったものとして終える" "$(calls) $PUBLISH $(state status)" "1 2 2 2  true incomplete"
    expect_eq "使用量の上限に届いても、すべての回の理由を書く" "$(grep -c '^- 受け持ち 2 の [123] 回目: ' "$WORK/remote.md")" "3"

    retry_run "1 1 nofield" "1 2 nofield" "1 3 nofield" "2 1 usage"
    expect_eq "済まなかった受け持ちがあれば、ほかの受け持ちで使用量の上限に届いても理由を書く" "$(calls) $PUBLISH $(state status)" "1 1 1 2  true incomplete"

    VULN_REVIEW_START_LIMIT=0 retry_run
    expect_eq "時間が足りなければ、審査を始めずに済まなかったものとして終える" \
        "$PUBLISH $(state status) $(grep -c '^- 時間が足りないので' "$WORK/remote.md") $(grep -c '^- 受け持ち [123] を審査していません$' "$WORK/remote.md")" "true incomplete 1 3"
fi

if want unavailable; then
    start_pr
    change_app 'user := findW(id)'
    echo usage >"$WORK/claude_mode"
    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    expect_eq "usage: 結果を書かない" "$RC $(out publish)" "0 false"
    if grep -q "検査を動かし直すと審査し直します" "$WORK/stdout"; then ok "usage: 動かし直し方を伝える"; else ng "usage: 動かし直し方を伝える"; fi
    start_pr
    change_app 'user := findW(id)'
    echo auth >"$WORK/claude_mode"
    ci check "$PR"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$(out head)"
    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    expect_eq "鍵が使えなければ失敗で終わる" "$RC" "1"
    if grep -q 'CLAUDE_CODE_OAUTH_TOKEN' "$WORK/stderr"; then ok "鍵を確かめるよう伝える"; else ng "鍵を確かめるよう伝える"; fi
    ci run
    expect_eq "鍵が無ければ失敗で終わる" "$RC" "1"
fi

if want failures; then
    start_pr
    change_app 'user := findV(id)'
    ci check "$PR"
    head=$(out head)
    ci prepare "$PR" "$head"
    expect_eq "読むトークンが無ければ失敗で終わる" "$RC" "1"
    echo 'bad' >"$WORK/remote.md"
    echo sha0 >"$WORK/remote_sha"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$head"
    expect_eq "状態の行が無いファイルは、状態が無いものとして審査する" "$RC $(out action)" "0 review"
    FINDINGS_TOKEN=read-token ci prepare "$PR" 0000000000000000000000000000000000000000
    expect_eq "head を読めなければ失敗で終わる" "$RC" "1"
    FINDINGS_TOKEN=read-token ci prepare "$PR" "$head"
    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    touch "$WORK/put_fail"
    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish "$PR"
    expect_eq "非公開のリポジトリに書けなければ失敗で終わる" "$RC" "1"
    rm -f "$WORK/put_fail"
    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish 8
    expect_eq "控えと違う PR の番号は失敗で終わる" "$RC" "1"
    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish "$PR"
    expect_eq "前のファイルの sha を渡して書き換える" "$RC $(cat "$WORK/put_sha_arg")" "0 sha0"
fi

if want app_tree; then
    # 記録の D が、検査と同じ決まりの木であることを確かめる
    start_pr
    change_app 'user := findU(id)'
    review_round
    expect_eq "記録の木は、アプリのコードの木と同じ" "$(state tree)" "$(perl "$APP_TREE" HEAD)"
    expect_eq "記録の分かれ目は、main との分かれ目と同じ" "$(state base)" "$(git merge-base HEAD main)"
    expect_eq "記録のコメントの形" "$(grep -c "<!-- $NAMESPACE v1 ci $(git merge-base HEAD main) $(perl "$APP_TREE" HEAD) -->" "$WORK/pages")" "1"
fi

finish_tests
