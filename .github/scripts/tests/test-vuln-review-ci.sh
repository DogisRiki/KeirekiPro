#!/usr/bin/env bash
# =====================================================================
# vuln-review-ci.sh の自動テスト
#
# 一時の origin に main と PR の head(refs/pull/<番号>/head)を作り、main を取り出した作業フォルダでスクリプトを動かす。
# gh と claude は偽物に替える。
#   偽の gh: 同じフォルダの fake-findings-gh.pl が、非公開のリポジトリの Issue とファイル、PR とコメントを、
#     $WORK/store.json に持つ。人の操作は store の関数で行う。
#   偽の claude: $WORK/claude_mode の場合の名前に合わせて、stream-json の出力を作る。
#     $WORK/claude.plan に「<受け持ち> <何回目か> <場合の名前>」の行があれば、その回だけ、その場合の出力を作る。
#     指摘の欄 ORIGIN、SAME_AS、PLACE は、$WORK/claude.origin、claude.same_as、claude.place の値にする。
#     呼ばれるたびに、受け持ちの番号を $WORK/claude.calls に1行足す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 空なら、場合ごとにこのテストを起動し直し、すべての場合を同時に流す(lib-test.sh の run_cases_in_parallel)。
# =====================================================================
# perl に渡す式と Markdown の ` を、単引用符の中にそのまま書く
# shellcheck disable=SC2016
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/vuln-review-ci.sh"
APP_TREE="$(dirname "$TESTS_DIR")/vuln-review-app-tree.pl"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

# 場合は、それぞれ自分の一時フォルダに origin と偽物を作り、start_pr で状態を作り直してから始まるので、
# 同時に実行しても互いの結果を変えない
if [ -z "$CASE" ]; then
    run_cases_in_parallel "$0"
    finish_tests
    exit
fi

export LC_ALL=C
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE AGAIN GH_TOKEN FINDINGS_TOKEN CLAUDE_CODE_OAUTH_TOKEN HAS_KEYS HEAD_REPO BASE_REPO HEAD_REF LABELS
NAMESPACE=keirekipro-vuln-review
PR=7
export STATE_KEY=test-key VULN_STATE_WAIT=0

mkdir -p "$WORK/bin"
printf '#!/usr/bin/env bash\nexec perl "%s" "$@"\n' "$TESTS_DIR/fake-findings-gh.pl" >"$WORK/bin/gh"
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
    my ($mode, $cwd, $origin, $same_as, $place, $targets) = @ARGV;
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
    $report .= "\n### FINDING 1\n\n- KIND: injection\n- PLACE: $place\n- ORIGIN: $origin\n- SAME_AS: $same_as\n\n秘密の指摘の文。\n"
        if $findings;
    if ($mode =~ /targets_last/) { $report .= $targets } else { $report =~ s/差分を読んだ。\n\K/$targets/ }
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
' "$mode" "$PWD" "$(cat "$fake/claude.origin" 2>/dev/null || echo pr)" "$(cat "$fake/claude.same_as" 2>/dev/null || echo none)" \
    "$(cat "$fake/claude.place" 2>/dev/null || echo backend/internal/user.go:4)" \
    "$(cat "$fake/claude.targets$part" 2>/dev/null || cat "$fake/claude.targets" 2>/dev/null)" <"$fake/claude.stdin"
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
printf '# Claude\nDogisRiki-bot\n' >.github/vuln-review/claude-accounts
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

# 使い方: store <perl の文>   偽の GitHub の状態を変えるか読む。書き方は fake-findings-gh.pl の冒頭にある
store() { perl "$TESTS_DIR/fake-findings-gh.pl" store "$1"; }

set_pr() {
    store "\$s->{prs}{$1} = { state => '${3:-open}', number => $1, merged_at => '${4:-}' || undef,
        head => { sha => '$2', ref => 'fix/a', repo => { full_name => '${HEAD_FULL:-o/r}' } } }"
}

# 使い方: save <メッセージ>   開発のリポジトリの変更をすべてコミットし、PR の head として origin に送る
save() {
    git add -A && git commit -q --allow-empty -m "$1" && git push -q -f origin "HEAD:refs/pull/$PR/head"
    HEAD_SHA=$(git rev-parse HEAD)
    set_pr "$PR" "$HEAD_SHA"
}

# PR のブランチを最初のコミットから作り直し、偽物の状態を消す
start_pr() {
    cd "$WORK/dev" || exit 1
    git checkout -q -B main "$ROOT"
    git push -q -f origin main
    git checkout -q -B pr
    rm -f "$WORK"/gh.log "$WORK"/store.json "$WORK"/fail "$WORK"/claude.*
    echo ok >"$WORK/claude_mode"
}

# いまの状態(2つのリポジトリ、CI の作業フォルダ、偽物の状態)を取っておき、restore_state で同じ状態に戻す。
# 同じ変更と審査から始まる確かめのたびに、審査を最初からやり直すと長くかかるためである
STATE_DIRS=(dev origin.git ci rt)
keep_state() {
    rm -rf "$WORK/kept"
    mkdir "$WORK/kept" || exit 1
    (cd "$WORK" && cp -a "${STATE_DIRS[@]}" store.json gh.log claude_mode claude.* kept/) || exit 1
}
restore_state() {
    cd "$WORK" || exit 1
    rm -rf "${STATE_DIRS[@]}" "$WORK"/fail "$WORK"/claude.*
    cp -a kept/. . || exit 1
    cd "$WORK/dev" || exit 1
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
    ACTION=none
    ci check "$PR"
    [ "$RC" -eq 0 ] && [ "$(out changed)" = true ] || return 0
    prepare "$(out need)" "$(out head)"
    [ "$RC" -eq 0 ] && [ "$ACTION" != none ] || return 0
    if [ "$ACTION" = review ]; then
        CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
        cat "$WORK/stdout" "$WORK/stderr" >>"$WORK/round.log"
        [ "$RC" -eq 0 ] || return 0
    fi
    publish
}
prepare() {
    NEED="$1" GH_TOKEN=pr-token FINDINGS_TOKEN=read-token ci prepare "$PR" "$2"
    ACTION=$(out action)
    cat "$WORK/stdout" "$WORK/stderr" >"$WORK/round.log"
}
publish() {
    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish "$PR"
    cat "$WORK/stdout" "$WORK/stderr" >>"$WORK/round.log"
}
# 0 は、PR が検査を通ることを表す
gate() {
    local rc=0
    (cd "$WORK/ci" && bash "$(dirname "$SCRIPT")/check-vuln-review.sh" "$PR" "$HEAD_SHA") >/dev/null 2>&1 || rc=$?
    echo "$rc"
}

# 非公開のリポジトリの状態のファイルの中身を出す
remote() { store "use MIME::Base64; print decode_base64(\$s->{files}{$PR}{content})"; }
state() {
    remote | perl -MJSON::PP -e '
        my $key = shift;
        while (<STDIN>) {
            next unless /\A<!-- vuln-review-ci-state (\{.*\}) -->/;
            print JSON::PP->new->utf8->decode($1)->{$key} // "";
            last;
        }
    ' "$1"
}
# Issue ごとに「<番号>:<OPEN か CLOSED>:<ラベル>」を並べて出す
issues() {
    store 'show(join " ", map { my $i = $_; "$i->{number}:$i->{state}:" . join ",", map { $_->{name} } @{ $i->{labels}{nodes} } } @{ $s->{issues} })'
}
# 使い方: human <番号> <操作> [<値>]   開発者が Issue を操作する。前の判定のあとに時間が空いたことにする
human() { store "act($1, '$2', 'owner-user', '${3:-}')"; }
mkdir -p "$WORK/rt"

no_record_post() {
    if grep -q -- "--method POST repos/o/r/issues/$PR/comments" "$WORK/gh.log"; then ng "$1"; else ok "$1"; fi
}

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
    skipped_log=$(cat "$WORK/stdout" "$WORK/stderr")
    allow_case "審査する PR" true true o/r feat/a '[]'
    expect_eq "ログの文は、審査するかによらず同じ" "$skipped_log" "$(cat "$WORK/stdout" "$WORK/stderr")"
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
    expect_eq "文書だけの変更は審査しない" "$RC $(out changed) $(out need) $(out head)" "0 false false $HEAD_SHA"
    change_app 'user := findSafe(id)'
    ci check "$PR"
    expect_eq "アプリのコードの変更に記録が無ければ審査する" "$RC $(out changed) $(out need) $(out head)" "0 true true $HEAD_SHA"
    if grep -q '::error::' "$WORK/stdout" "$WORK/stderr"; then ng "判定の文をログに出さない"; else ok "判定の文をログに出さない"; fi
    set_pr "$PR" "$HEAD_SHA" closed
    ci check "$PR"
    expect_eq "閉じた PR は審査しない" "$RC $(out changed) $(out need)" "0 false false"
    rm -f "$WORK/gh.log"
    ci check "$PR" "$HEAD_SHA"
    expect_eq "head を渡せば、PR の状態を読まずにその head を調べる" "$RC $(out need) $(out head)" "0 true $HEAD_SHA"
    if grep -q "pulls/" "$WORK/gh.log"; then ng "head を渡せば PR を読まない"; else ok "head を渡せば PR を読まない"; fi
    ci check "$PR" abc
    expect_eq "渡した head の形が違えば失敗で終わる" "$RC" "1"
    echo 'pulls/7' >"$WORK/fail"
    ci check "$PR"
    expect_eq "PR を読めなければ失敗で終わる" "$RC" "1"
fi

if want recorded; then
    start_pr
    change_app 'user := findSafe(id)'
    mkdir -p backend/.claude
    echo '指示' >backend/.claude/notes.md
    save "指示の文書を足す"
    prepare true "$HEAD_SHA"
    expect_eq "状態が無ければ審査する" "$RC $ACTION" "0 review"
    m="$WORK/rt/vuln-review-ci/materials"
    if [ -f "$m/diff/001.diff" ] && [ -f "$m/after/backend/internal/user.go" ] && [ -f "$m/before/backend/internal/user.go" ] &&
        grep -q 'すでに知られている指摘はありません' "$m/known.md"; then
        ok "材料のフォルダに差分と写しと知られている指摘の一覧を書く"
    else
        ng "材料のフォルダに差分と写しと知られている指摘の一覧を書く"
    fi
    if [ -e "$m/after/backend/.claude/notes.md" ]; then ng ".claude/ の下を写しに書き出さない"; else ok ".claude/ の下を写しに書き出さない"; fi
    expect_eq "状態の記録は読むトークンで読む" "$(grep -c '^read-token .*commits.*prs/7.md' "$WORK/gh.log")" "1"

    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    expect_eq "Claude が審査を終える" "$RC" "0"
    expect_eq "Claude は材料のフォルダで動く" "$(cat "$WORK/claude.cwd")" "$m"
    if grep -q -e '^GH_TOKEN=' -e '^FINDINGS_TOKEN=' -e '^GITHUB_' -e '^STATE_KEY=' "$WORK/claude.env"; then
        ng "Claude に GitHub のトークンと署名の鍵と環境変数を渡さない"
    else
        ok "Claude に GitHub のトークンと署名の鍵と環境変数を渡さない"
    fi
    expect_eq "Claude に鍵だけを渡す" "$(grep -c '^CLAUDE_CODE_OAUTH_TOKEN=claude-key$' "$WORK/claude.env")" "1"
    expect_eq "Claude に読む道具だけを渡す" "$(grep -A1 -x -- '--tools' "$WORK/claude.args" | tail -n 1)" "Read,Grep,Glob"
    expect_eq "Claude を Opus で動かす" "$(grep -A1 -x -- '--model' "$WORK/claude.args" | tail -n 1)" "opus"
    if grep -q '^name: vuln-reviewer' "$WORK/claude.stdin"; then ng "審査役の文書の冒頭の設定を渡さない"; else ok "審査役の文書の冒頭の設定を渡さない"; fi
    if grep -q '審査役の指示の本文' "$WORK/claude.stdin" && grep -q '^脆弱性をレビューしてください。' "$WORK/claude.stdin"; then
        ok "審査役の指示と依頼文を渡す"
    else
        ng "審査役の指示と依頼文を渡す"
    fi
    if grep -q '"deny"' "$WORK/rt/vuln-review-ci/settings.json" && grep -q '"Bash"' "$WORK/rt/vuln-review-ci/settings.json"; then
        ok "設定で Bash を断る"
    else
        ng "設定で Bash を断る"
    fi

    publish
    expect_eq "結果を書き終える" "$RC" "0"
    expect_eq "記録のコメントを App のトークンで付ける" "$(grep -c '^comment-token api --method POST repos/o/r/issues/7/comments' "$WORK/gh.log")" "1"
    expect_eq "結果を書くトークンで非公開のリポジトリに書く" "$(grep -c '^write-token api --method PUT repos/o/f/contents/prs/7.md' "$WORK/gh.log")" "1"
    expect_eq "状態は recorded" "$(state status) $(state head)" "recorded $HEAD_SHA"
    expect_eq "検査が合う記録を見つける" "$(gate)" "0"

    review_round
    expect_eq "記録があり、操作も無ければ何もしない" "$RC $ACTION" "0 none"

    change_app 'user := findSafer(id)'
    review_round
    expect_eq "状態の中身は読むトークンだけで読む" \
        "$(grep 'contents/prs/7.md' "$WORK/gh.log" | grep -v -- '--method PUT' | cut -d ' ' -f 1 | sort -u)" "read-token"
    expect_eq "コードが変わればもう一度審査し、記録のコメントを付け直す" \
        "$ACTION $(gate) $(store 'show(join " ", map { $_->{id} } @{ $s->{comments} })')" "review 0 901"

    CLEAN_LOG=$(cat "$WORK/round.log")

    store '$s->{comments}[0]{updated_at} = "2099-01-01T00:00:00Z"'
    expect_eq "書き換えられた記録のコメントは認めない" "$(gate)" "1"
    review_round
    expect_eq "書き換えられた記録は、審査した結果から付け直す" "$ACTION $(gate)" "settle 0"
    SETTLE_LOG=$(cat "$WORK/round.log")

    start_pr
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    review_round
    expect_eq "ログの文は、指摘があってもなくても同じ" "$(cat "$WORK/round.log")" "$CLEAN_LOG"
    review_round
    expect_eq "判定し直したときのログの文も、指摘があってもなくても同じ" "$ACTION $(cat "$WORK/round.log")" "settle $SETTLE_LOG"
fi

if want remaining; then
    start_pr
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    review_round
    expect_eq "指摘があれば記録のコメントを付けず、検査は赤になる" "$(store 'show(scalar @{ $s->{comments} })') $(gate)" "0 1"
    expect_eq "状態は remaining" "$(state status) $(state remaining_count)" "remaining 1"
    expect_eq "指摘1件につき Issue を1つ作る" "$(issues)" "1:OPEN:origin/pr"
    store 'show(issue(1)->{body})' >"$WORK/body"
    if grep -q '秘密の指摘の文' "$WORK/body" && grep -q '場所: `backend/internal/user.go:4`' "$WORK/body"; then ok "指摘を Issue に書く"; else ng "指摘を Issue に書く"; fi
    if grep -q '^知らせる開発者: @owner-user$' "$WORK/body"; then
        ok "Claude のアカウントを除いた開発者の名前を書く"
    else
        ng "Claude のアカウントを除いた開発者の名前を書く"
    fi
    if grep -q -e '秘密の指摘の文' -e remaining -e unfiled "$WORK/round.log"; then ng "ログに指摘を出さない"; else ok "ログに指摘を出さない"; fi

    review_round
    expect_eq "変更が同じなら Claude を動かさずに判定し直す" "$ACTION $(grep -c . "$WORK/claude.calls") $(state status) $(issues)" "settle 1 remaining 1:OPEN:origin/pr"
    if grep -q -e remaining -e "指摘" "$WORK/round.log"; then ng "判定し直したときもログに指摘を出さない"; else ok "判定し直したときもログに指摘を出さない"; fi
    save "空のコミット"
    review_round
    expect_eq "アプリのコードの変更が同じなら、head が変わっても審査し直さない" \
        "$ACTION $(grep -c . "$WORK/claude.calls") $(state status) $(state head)" "settle 1 remaining $HEAD_SHA"
    AGAIN=true review_round
    expect_eq "AGAIN なら審査し直し、同じ指摘の Issue を増やさない" "$ACTION $(issues)" "review 1:OPEN:origin/pr"

    store 'age(3600)'
    for n in 2 3; do
        change_app "user := findRaw$n(id)"
        review_round
    done
    expect_eq "指摘が残った審査を数える" "$(state remaining_count)" "3"
    change_app 'user := findRaw4(id)'
    review_round
    expect_eq "指摘が残った審査が3回続けば、審査せずに止まる" "$ACTION $(state halt) $(gate)" "settle limit 1"
    echo ok >"$WORK/claude_mode"
    AGAIN=true review_round
    expect_eq "AGAIN で審査して指摘が無ければ、数を0にし、直った Issue を閉じる" \
        "$(state status) $(state remaining_count) $(issues | grep -c OPEN) $(gate)" "recorded 0 0 0"
fi

if want dismiss; then
    start_pr
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    review_round
    human 1 close NOT_PLANNED
    review_round
    expect_eq "開発者が取り下げれば、Claude を動かさずに合格にする" "$ACTION $(gate) $(grep -c . "$WORK/claude.calls") $(issues)" "settle 0 1 1:CLOSED:origin/pr"
    human 1 reopen
    review_round
    expect_eq "取り下げを取り消せば、記録を消して赤に戻す" "$ACTION $(gate) $(state status)" "settle 1 remaining"
    human 1 close NOT_PLANNED
    review_round
    expect_eq "もう一度取り下げれば合格にする" "$(gate)" "0"

    change_app 'user := findOther(id)'
    echo vuln-1 >"$WORK/claude.same_as"
    review_round
    expect_eq "取り下げのあとに指摘のコードが変われば、審査でまた見つかった指摘は赤にする" "$ACTION $(gate) $(issues)" "review 1 1:OPEN:origin/pr"

    start_pr
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    review_round
    store 'act(1, "close", "DogisRiki-bot", "NOT_PLANNED")'
    review_round
    expect_eq "Claude のアカウントが閉じても取り下げにせず、開き直す" "$(gate) $(issues)" "1 1:OPEN:origin/pr"
    human 1 close COMPLETED
    review_round
    expect_eq "開発者が completed で閉じても取り下げにせず、開き直す" "$(gate) $(issues)" "1 1:OPEN:origin/pr"
    human 1 close NOT_PLANNED
    store 'act(1, "edit", "owner-user", issue(1)->{body})'
    review_round
    expect_eq "閉じたあとに本文を書き換えられた取り下げは認めない" "$(gate)" "1"
fi

if want evidence; then
    start_pr
    printf 'package internal\n\nfunc check(id string) bool {\n\treturn id != ""\n}\n' >backend/internal/check.go
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    review_round
    anchor=$(perl "$(dirname "$SCRIPT")/vuln-findings.pl" anchor --commit="$HEAD_SHA" --place=backend/internal/check.go:4)
    body="<!-- vuln-evidence v1 {\"commit\":\"$HEAD_SHA\",\"anchors\":[$anchor]} -->"
    store "act(1, 'comment', 'DogisRiki-bot', q{$body
根拠の文})"
    human 1 close NOT_PLANNED
    review_round
    keep_state
    dismissed_head=$HEAD_SHA
    expect_eq "根拠のある取り下げで合格にする" "$(gate)" "0"
    echo vuln-1 >"$WORK/claude.same_as"
    printf 'package internal\n\nfunc unrelated() {}\n' >backend/internal/unrelated.go
    save "関わらないコードを足す"
    review_round
    expect_eq "場所と根拠のコードが変わらなければ、別のコードを変えても取り下げが効く" "$ACTION $(gate) $(issues)" "review 0 1:CLOSED:origin/pr"
    sed -i 's/id != ""/true/' backend/internal/check.go
    save "根拠のコードを変える"
    review_round
    expect_eq "根拠のコードが変われば、取り下げは効かなくなる" "$ACTION $(gate) $(issues)" "review 1 1:OPEN:origin/pr"

    restore_state
    HEAD_SHA=$dismissed_head
    echo vuln-1 >"$WORK/claude.same_as"
    AGAIN=true review_round
    keep_state
    # 使い方: evidence_broken <名前> <コメントを変える perl の文>
    evidence_broken() {
        local before
        restore_state
        before=$(gate)
        store "$2"
        AGAIN=true review_round
        expect_eq "$1" "$before $(gate)" "0 1"
    }
    evidence_broken "根拠の文が閉じたあとに書き換えられた取り下げは認めない" 'act(1, "editcomment", "DogisRiki-bot", 0, issue(1)->{comments}{nodes}[0]{body} . "足した文")'
    evidence_broken "根拠のコメントの印が書き換えで消えた取り下げは認めない" 'act(1, "editcomment", "DogisRiki-bot", 0, "印の無い文")'
    evidence_broken "根拠のコメントが消された取り下げは認めない" 'act(1, "uncomment", "DogisRiki-bot", 0)'
fi

if want existing; then
    start_pr
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    echo existing >"$WORK/claude.origin"
    review_round
    expect_eq "前からあった指摘だけなら合格にし、Issue を残す" "$(state status) $(gate) $(issues)" "recorded 0 1:OPEN:origin/existing"
    expect_eq "前からあった指摘でも、開発者の名前を書く" "$(store 'show(issue(1)->{body})' | grep -c '^知らせる開発者: @owner-user$')" "1"

    for origin in pr existing; do
        start_pr
        change_app 'user := findRaw(id)'
        echo finding >"$WORK/claude_mode"
        echo "$origin" >"$WORK/claude.origin"
        echo 'o/f/(collaborators|assignees)' >"$WORK/fail"
        review_round
        expect_eq "$origin: 開発者の名前を読めなければ、起票の失敗として赤にする" "$(state status) $(gate) $(issues)" "unfiled 1 "
    done

    start_pr
    change_app 'user := findRaw(id)'
    echo finding >"$WORK/claude_mode"
    echo unknown >"$WORK/claude.origin"
    review_round
    expect_eq "決められない指摘は赤にする" "$(gate) $(issues)" "1 1:OPEN:origin/unknown"
    human 1 label origin/existing
    review_round
    expect_eq "開発者がラベルを付ければ合格にし、Issue は開いたまま残す" "$ACTION $(gate) $(issues)" "settle 0 1:OPEN:origin/unknown,origin/existing"
    human 1 unlabel origin/existing
    review_round
    expect_eq "ラベルを外せば赤に戻す" "$(gate)" "1"
    store 'act(1, "label", "DogisRiki-bot", "origin/existing")'
    review_round
    expect_eq "Claude のアカウントが付けたラベルは外す" "$(gate) $(issues)" "1 1:OPEN:origin/unknown"
fi

if want targets; then
    # 使い方: known_issue   Claude が起票した脆弱性の Issue と、ブランチ fix/a で直すと書いたコメントを足す
    known_issue() {
        local anchor
        anchor=$(perl "$(dirname "$SCRIPT")/vuln-findings.pl" anchor --commit="$ROOT" --place=backend/internal/user.go:4)
        BODY="<!-- vuln-report v1 {\"anchor\":$anchor,\"area\":\"app\",\"kind\":\"injection\",\"place\":\"backend/internal/user.go:4\",\"tree\":\"0\"} -->
<!-- vuln-description-start -->
直すはずの穴
<!-- vuln-description-end -->" store 'utf8::decode(my $body = $ENV{BODY});
            push @{ $s->{issues} }, { number => 1, title => "t", state => "OPEN", createdAt => tick(), author => actor("DogisRiki-bot"),
                body => $body, labels => { nodes => [ { name => "origin/existing" } ] }, comments => { nodes => [] }, timelineItems => { nodes => [] } };
            act(1, "comment", "DogisRiki-bot", qq{<!-- vuln-fix v1 {"branch":"fix/a","result":"pass"} -->\n直す})'
    }
    judged() { remote | perl -MJSON::PP -e '
        while (<STDIN>) {
            next unless /\A<!-- vuln-review-ci-state (\{.*\}) -->/;
            print join " ", map { "$_->{number}:$_->{result}" } @{ JSON::PP->new->utf8->decode($1)->{targets} };
            last;
        }'; }
    # 使い方: target_round <名前> <期待する状態と判定> <claude のふるまい> <審査役が書く節>
    target_round() {
        start_pr
        known_issue
        change_app 'user := findRaw(id)'
        echo "$3" >"$WORK/claude_mode"
        echo existing >"$WORK/claude.origin"
        printf '%s' "$4" >"$WORK/claude.targets"
        review_round
        expect_eq "$1" "$(state status) $(gate) $(judged)" "$2"
    }
    gone=$'\n## 直すはずの脆弱性\n- vuln-1: gone\n確認が止める。\n'
    target_round "残っていないと書けば、残っていないとする" "recorded 0 1:gone" ok "$gone"
    expect_eq "審査役に、直すはずの脆弱性を伝える" "$(grep -c '^- この PR が直すはずの脆弱性: はい$' "$WORK/rt/vuln-review-ci/materials/known.md")" "1"
    expect_eq "審査の結果に、判定を書く" "$(remote | grep -c '^- #1: 残っていない$')" "1"
    expect_eq "公開の場所に、直すはずの脆弱性があることを書かない" "$(grep -c -e '脆弱性' -e 'vuln-1' "$WORK/round.log")" "0"
    target_round "節が無くても審査は済み、判定できないとする" "recorded 0 1:unknown" ok ''
    target_round "値の形が違えば、判定できないとする" "recorded 0 1:unknown" ok $'\n## 直すはずの脆弱性\n- vuln-1: たぶん直った\n'
    target_round "まだ残っていても、前からあった穴なので PR は止めない" "recorded 0 1:remains" finding \
        $'\n## 直すはずの脆弱性\n- vuln-1: remains\n別の経路から届く。\n'
    target_round "指摘のあとに書いた節も読む" "recorded 0 1:remains" finding_targets_last $'\n## 直すはずの脆弱性\n- vuln-1: remains\n別の経路から届く。\n'
    expect_eq "指摘の説明に、直すはずの脆弱性の節を混ぜない" "$(store 'show(issue(1)->{body} . $#{ $s->{issues} })' | grep -c '別の経路')" "0"

    HEAD_FULL=x/r
    target_round "フォークの PR のブランチは、名前が同じでも、直すブランチとしない" "recorded 0 " ok "$gone"
    HEAD_FULL=''

    # 使い方: parts_round <名前> <期待する判定> <受け持ち2の値>
    parts_round() {
        start_pr
        known_issue
        change_app_3_parts 'user := findRaw(id)'
        printf '%s' "$gone" >"$WORK/claude.targets"
        printf '\n## 直すはずの脆弱性\n- vuln-1: %s\n' "$3" >"$WORK/claude.targets2"
        review_round
        expect_eq "$1" "$(judged)" "$2"
    }
    parts_round "受け持ちの全員が残っていないと書けば、残っていないとする" "1:gone" gone
    parts_round "1人でも残っていると書けば、残っているとする" "1:remains" remains
    parts_round "1人でも決められなければ、判定できないとする" "1:unknown" unknown
    gone=$'\n## 直すはずの脆弱性\n- vuln-1: gone\n- vuln-1: gone\n'
    parts_round "1人が2回書いても、2人分に数えない" "1:unknown" unknown
    parts_round "1人が2回書き、もう1人が書かなければ、判定できないとする" "1:unknown" ''
fi

if want filing; then
    for broken in 'POST repos/o/f/issues$' 'POST repos/o/f/labels$'; do
        start_pr
        change_app 'user := findRaw(id)'
        echo finding >"$WORK/claude_mode"
        echo "$broken" >"$WORK/fail"
        review_round
        expect_eq "$broken: 起票に失敗すれば赤にし、失敗を結果に書く" "$RC $(state status) $(state incomplete_count) $(gate)" "0 unfiled 1 1"
        if remote | grep '秘密の指摘の文' >/dev/null; then ok "$broken: 指摘を状態のファイルに残す"; else ng "$broken: 指摘を状態のファイルに残す"; fi
        rm -f "$WORK/fail"
        review_round
        expect_eq "$broken: 動かし直せば審査し直して起票する" "$ACTION $(state status) $(issues)" "review remaining 1:OPEN:origin/pr"
    done
    remote_text=$(remote | sed 's/remaining/recorded/')
    FORGED="$remote_text" store 'use MIME::Base64; $s->{files}{7}{content} = encode_base64($ENV{FORGED})'
    review_round
    expect_eq "書き換えられた状態のファイルは使わずに、審査し直す" "$ACTION $(state status) $(issues)" "review remaining 1:OPEN:origin/pr"

    start_pr
    change_app 'user := findSafe(id)'
    review_round
    store '$s->{before} = $s->{files}{7}{content}'
    AGAIN=true review_round
    keep_state
    # 使い方: distrusted <名前> <状態のファイルを変える perl の文>   合格にした PR で、状態を使わずに審査し直すかを確かめる
    distrusted() {
        restore_state
        review_round
        expect_eq "$1: 前は、状態を使う" "$ACTION" "none"
        store "$2"
        review_round
        expect_eq "$1: 状態を使わずに審査し直す" "$ACTION $(state status)" "review recorded"
        review_round
        expect_eq "$1: 書き直した状態を使う" "$ACTION" "none"
    }
    distrusted "CI が前に書いた中身に、ほかの人が戻した" 'pushed(7, "someone", "push", $s->{before})'
    distrusted "CI が前に書いた中身を、強制 push で戻した" 'pushed(7, "keirekipro-ci[bot]", "force_push", $s->{before})'
    distrusted "push の記録を確かめられない" '$s->{files}{7}{commit} = "f" x 40; $s->{unseen}{"f" x 40} = 1'
    distrusted "状態のファイルを、ほかの人が消した" 'pushed(7, "someone", "push"); $s->{removed}{7} = "e" x 40; delete $s->{files}{7}'
fi

# 使い方: incomplete_case <名前> <偽の claude の場合> <報告の理由の一部>
incomplete_case() {
    start_pr
    change_app 'user := findX(id)'
    echo "$2" >"$WORK/claude_mode"
    review_round
    remote >"$WORK/remote.md"
    expect_eq "$1: 状態は incomplete" "$(state status) $(state incomplete_count)" "incomplete 1"
    if grep -q -- "$3" "$WORK/remote.md"; then ok "$1: 理由を書く"; else ng "$1: 理由を書く($(grep '^- 受け持ち' "$WORK/remote.md"))"; fi
    expect_eq "$1: 初めの1回と審査し直しの2回で止める" "$(grep -c . "$WORK/claude.calls")" "3"
    expect_eq "$1: 検査は赤になる" "$(gate)" "1"
    no_record_post "$1: 記録のコメントを付けない"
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
    review_round
    expect_eq "同じ変更で3回続けて済まなければ止まる" "$ACTION $(state halt)" "settle stuck"
    if remote | sed -n '/^## 理由$/,/^<!--/p' | grep '^- 受け持ち' >/dev/null; then
        ok "止まったあとも、済まなかった理由を残す"
    else
        ng "止まったあとも、済まなかった理由を残す"
    fi
    change_app 'user := findY(id)'
    prepare true "$HEAD_SHA"
    expect_eq "変更が変われば審査する" "$ACTION" "review"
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
    expect_eq "欄の頭の「- 」が無くても指摘を読める" "$(state status) $(issues)" "remaining 1:OPEN:origin/pr"
    start_pr
    change_app 'user := findZ(id)'
    echo nodash_fenced_finding >"$WORK/claude_mode"
    review_round
    expect_eq "コードブロックの中の「- 」が無い報告から、囲みの行を除いて指摘を読む" \
        "$(state status) $(store 'show(issue(1)->{body})' | grep -m 1 -A 1 '^秘密の指摘の文。$' | tail -n 1)" "remaining <!-- vuln-description-end -->"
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
    review_round
    remote >"$WORK/remote.md"
}
calls() { tr '\n' ' ' <"$WORK/claude.calls"; }

if want retry; then
    retry_run "2 1 readall_no"
    expect_eq "済まなかった受け持ちだけを審査し直す" "$(calls)" "1 2 2 3 "
    expect_eq "審査し直して済めば記録を付ける" "$(state status) $(state incomplete_count)" "recorded 0"
    if grep -q '^## 理由$' "$WORK/remote.md" && grep -q '^- 受け持ち 2 の 1 回目: .*読み切れていません' "$WORK/remote.md"; then
        ok "審査し直した理由を非公開のリポジトリに書く"
    else
        ng "審査し直した理由を非公開のリポジトリに書く"
    fi

    retry_run "1 1 maxturns" "1 2 nofield" "3 1 readall_no"
    expect_eq "回数は受け持ちごとに数える" "$(calls) $(state status)" "1 1 1 2 3 3  recorded"

    retry_run "2 1 nofield" "2 2 readall_no" "2 3 maxturns"
    expect_eq "3回とも済まなければ、残りの受け持ちを審査して終える" "$(calls)" "1 2 2 2 3 "
    expect_eq "3回とも済まなければ incomplete にし、検査1回を1と数える" "$(state status) $(state incomplete_count)" "incomplete 1"
    if grep -q '^## 理由$' "$WORK/remote.md" && [ "$(grep -c '^- 受け持ち 2 の [123] 回目: ' "$WORK/remote.md")" = 3 ]; then
        ok "すべての回の理由を非公開のリポジトリに書く"
    else
        ng "すべての回の理由を非公開のリポジトリに書く"
    fi
fi

if want retry_findings; then
    retry_run "2 1 readall_no_finding"
    expect_eq "済まなかった回の指摘は、審査し直して指摘が無くても残す" "$(calls) $(state status)" "1 2 2 3  remaining"
    expect_eq "済まなかった回の指摘を書く" "$(issues)" "1:OPEN:origin/pr"
    expect_eq "検査は赤になる" "$(gate)" "1"
    no_record_post "記録のコメントを付けない"
    if grep -q -e '秘密の指摘の文' -e remaining "$WORK/round.log"; then ng "審査し直したときもログに指摘を出さない"; else ok "審査し直したときもログに指摘を出さない"; fi

    for mode in badkind_finding badheading_finding countonly; do
        retry_run "2 1 $mode"
        expect_eq "$mode: 欄を読めなかった指摘があれば、審査し直して指摘が無くても残す" "$(calls) $(state status) $(issues) $(store 'show(issue(1)->{body})' | grep -c '^- 場所: `不明`$')" "1 2 2 3  remaining 1:OPEN:origin/unknown 1"
    done
fi

if want retry_unavailable; then
    retry_run "2 1 readall_no" "2 2 usage"
    expect_eq "審査し直しの途中で使用量の上限に届けば、審査を始められなかったものとして終える" "$(calls) $(state status)" "1 2 2  unavailable"
    retry_run "2 1 readall_no_finding" "2 2 usage"
    expect_eq "使用量の上限に届いても、審査し直す前の回の指摘を残す" "$(calls) $(state status) $(grep -c '^## 済まなかった審査の指摘 1$' "$WORK/remote.md")" "1 2 2  incomplete 1"
    if grep -q '^- 受け持ち 3 を審査していません$' "$WORK/remote.md"; then ok "審査していない受け持ちを書く"; else ng "審査していない受け持ちを書く"; fi

    retry_run "3 1 timeout"
    expect_eq "時間切れの受け持ちだけを審査し直す" "$(calls) $(state status)" "1 2 3 3  recorded"

    retry_run "2 1 readall_no" "2 2 nofield" "2 3 usage"
    expect_eq "2回目の審査し直しで使用量の上限に届けば、済まなかったものとして終える" "$(calls) $(state status)" "1 2 2 2  incomplete"
    expect_eq "使用量の上限に届いても、すべての回の理由を書く" "$(grep -c '^- 受け持ち 2 の [123] 回目: ' "$WORK/remote.md")" "3"

    retry_run "1 1 nofield" "1 2 nofield" "1 3 nofield" "2 1 usage"
    expect_eq "済まなかった受け持ちがあれば、ほかの受け持ちで使用量の上限に届いても理由を書く" "$(calls) $(state status)" "1 1 1 2  incomplete"

    VULN_REVIEW_START_LIMIT=0 retry_run
    expect_eq "時間が足りなければ、審査を始めずに済まなかったものとして終える" \
        "$(state status) $(grep -c '^- 時間が足りないので' "$WORK/remote.md") $(grep -c '^- 受け持ち [123] を審査していません$' "$WORK/remote.md")" "incomplete 1 3"
fi

if want unavailable; then
    for mode in usage auth; do
        start_pr
        change_app 'user := findW(id)'
        echo "$mode" >"$WORK/claude_mode"
        review_round
        expect_eq "$mode: 理由を結果に書き、済まなかった回数に数えない" "$RC $(state status) $(state incomplete_count) $(gate)" "0 unavailable 0 1"
        expect_eq "$mode: 理由は1つ以上ある" "$([ "$(remote | sed -n '/^## 理由$/,/^<!--/p' | grep -c '^- ')" -ge 1 ] && echo yes)" "yes"
        case "$mode" in
        usage) want_reason='使用量の上限' ;;
        auth) want_reason='CLAUDE_CODE_OAUTH_TOKEN を確かめてください' ;;
        esac
        if remote | sed -n '/^## 理由$/,/^<!--/p' | grep -- "$want_reason" >/dev/null; then
            ok "$mode: 何を確かめればよいかを理由に書く"
        else
            ng "$mode: 何を確かめればよいかを理由に書く($(remote | sed -n '/^## 理由$/,/^<!--/p'))"
        fi
        echo ok >"$WORK/claude_mode"
        review_round
        expect_eq "$mode: 動かし直せば審査し直す" "$ACTION $(gate)" "review 0"
    done
    ci run
    expect_eq "鍵が無くても、終了コードとログの文は審査が済んだときと同じ" "$RC $(cat "$WORK/stdout" "$WORK/stderr")" "0 審査役を動かし終えました"
fi

if want broken_run; then
    # 使い方: broken_run <名前> <期待する理由> <壊す文>   審査役を動かす手順の前に壊し、理由が非公開のリポジトリに残ることを確かめる
    broken_run() {
        start_pr
        change_app 'user := findQ(id)'
        prepare true "$HEAD_SHA"
        (eval "$3; CLAUDE_CODE_OAUTH_TOKEN=\${KEY-claude-key} ci run; cat \"\$WORK/stdout\" \"\$WORK/stderr\"") >"$WORK/run.log"
        publish
        expect_eq "$1: 審査を始められなかったものとして書く" "$RC $(state status) $(state incomplete_count) $(gate)" "0 unavailable 0 1"
        expect_eq "$1: 理由を書く" "$(remote | sed -n '/^## 理由$/,/^<!--/p' | grep -c -- "^- .*$2")" "1"
        no_record_post "$1: 記録のコメントを付けない"
    }
    broken_run "CLI が無い" "Claude の CLI が PATH にありません" 'mv "$WORK/bin/claude" "$WORK/claude.away"; trap "mv \"$WORK/claude.away\" \"$WORK/bin/claude\"" EXIT'
    expect_eq "済まなかったときも、ログの文は済んだときと同じ" "$(cat "$WORK/run.log")" "審査役を動かし終えました"
    broken_run "受け持ちの範囲を読めない" "受け持ちの範囲を読めません" 'rm "$WORK/rt/vuln-review-ci/range-1.txt"'
    broken_run "CLI の署名を確かめられず、PATH に別の claude がある" "Claude の CLI を入れられませんでした: 署名が違います" \
        'echo "::error::署名が違います" >"$WORK/rt/verified-claude-failed"; trap "rm \"$WORK/rt/verified-claude-failed\"" EXIT'
    expect_eq "CLI を入れられなくても、ログの文は済んだときと同じ" "$(cat "$WORK/run.log")" "審査役を動かし終えました"
    broken_run "鍵が無い" "Claude の鍵がありません" 'KEY='
    expect_eq "鍵が無くても、ログの文は済んだときと同じ" "$(cat "$WORK/run.log")" "審査役を動かし終えました"
    broken_run "結果をまとめられない" "審査役を動かす手順が途中で失敗しました" 'mkdir "$WORK/rt/vuln-review-ci/outcome.new"'
    expect_eq "結果をまとめられなくても、ログの文は済んだときと同じ" "$(cat "$WORK/run.log")" "審査役を動かし終えました"
    broken_run "run が結果を書く前に終わる" "審査役を動かす手順が途中で失敗しました" 'ci() { :; }'

    start_pr
    change_app 'user := findQ(id)'
    printf '#!/bin/sh\n[ "$1" != checkout-index ] || exit 1\nexec "%s" "$@"\n' "$(command -v git)" >"$WORK/bin/git"
    chmod +x "$WORK/bin/git"
    review_round
    rm -f "$WORK/bin/git"
    expect_eq "材料を作れなければ、理由を書いて赤にする" \
        "$RC $ACTION $(state status) $(gate) $(remote | grep -c '^- .*写しを書けません')" "0 settle unavailable 1 1"
fi

if want workflow; then
    for workflow in vuln-review vuln-review-ci; do
        file="$(cd "$TESTS_DIR/../.." && pwd)/workflows/$workflow.yaml"
        # 使い方: step_if <手順の名前>   手順の if の式を出す
        step_if() {
            awk -v name="$1" '/^      - name: /{ on = ($0 == "      - name: " name) } on && /^        if: /{ sub(/^        if: /, ""); print }' "$file"
        }
        expect_eq "$workflow: CLI を入れられなかったことをログに出さない" "$(grep -A 3 'actions/verified-claude$' "$file" | grep -c "^          quiet: 'true'$")" "1"
        for step in "Create findings token" "Create comment token" "Publish result"; do
            expect_eq "$workflow: 審査が失敗しても動かす: $step" "$(step_if "$step")" \
                "\${{ !cancelled() && (steps.prepare.outputs.action == 'settle' || steps.prepare.outputs.action == 'review') }}"
        done
    done
fi

if want failures; then
    start_pr
    change_app 'user := findV(id)'
    ci prepare "$PR" "$HEAD_SHA"
    expect_eq "読むトークンが無ければ失敗で終わる" "$RC" "1"
    prepare true 0000000000000000000000000000000000000000
    expect_eq "head を読めなければ失敗で終わる" "$RC" "1"
    for broken in graphql 'o/f/commits' 'o/f/activity'; do
        echo "$broken" >"$WORK/fail"
        prepare true "$HEAD_SHA"
        expect_eq "$broken を読めなければ失敗で終わる" "$RC" "1"
    done
    rm -f "$WORK/fail"
    prepare true "$HEAD_SHA"
    CLAUDE_CODE_OAUTH_TOKEN=claude-key ci run
    echo 'PUT' >"$WORK/fail"
    publish
    expect_eq "非公開のリポジトリに書けなければ失敗で終わり、記録を付けない" "$RC $(gate)" "1 1"
    rm -f "$WORK/fail"
    publish
    # 記録のコメントを書けない失敗の文から、審査の結果が分からないようにする
    start_pr
    change_app 'user := findV(id)'
    echo 'POST repos/o/r/issues' >"$WORK/fail"
    review_round
    expect_eq "記録のコメントを付けられなければ失敗で終わる" "$RC $(gate)" "1 1"
    post_failure=$(cat "$WORK/stderr")
    rm -f "$WORK/fail"
    review_round
    change_app 'user := findV2(id)'
    echo finding >"$WORK/claude_mode"
    echo '(DELETE|PATCH) repos/o/r/issues/comments' >"$WORK/fail"
    review_round
    expect_eq "記録のコメントを書けない失敗の文は、審査の結果によらず同じ" "$RC $(cat "$WORK/stderr")" "1 $post_failure"
    rm -f "$WORK/fail"
    start_pr
    change_app 'user := findV(id)'
    review_round
    echo 'contents/prs' >"$WORK/fail"
    prepare true "$HEAD_SHA"
    expect_eq "状態のファイルを読めなければ失敗で終わる" "$RC" "1"
    rm -f "$WORK/fail"
    GH_TOKEN=comment-token FINDINGS_TOKEN=write-token ci publish 8
    expect_eq "控えと違う PR の番号は失敗で終わる" "$RC" "1"
fi

if want app_tree; then
    # 記録の D が、検査と同じ決まりの木であることを確かめる
    start_pr
    change_app 'user := findU(id)'
    review_round
    expect_eq "記録の木は、アプリのコードの木と同じ" "$(state tree)" "$(perl "$APP_TREE" HEAD)"
    expect_eq "記録の分かれ目は、main との分かれ目と同じ" "$(state base)" "$(git merge-base HEAD main)"
    expect_eq "記録のコメントの形" "$(store 'show($s->{comments}[0]{body})' | grep -c "<!-- $NAMESPACE v1 ci $(git merge-base HEAD main) $(perl "$APP_TREE" HEAD) -->")" "1"
fi

finish_tests
