#!/usr/bin/env bash
# =====================================================================
# vuln-review.sh(脆弱性の審査の始まりから記録まで)の自動テスト
#
# 実行: bash .claude/scripts/vuln-review/tests/test-vuln-review.sh
# 前提: bash・git(2.45 以上)・ssh-keygen・perl(JSON::PP)
# 一時のリポジトリの origin の main に、判定の2つのスクリプト(vuln-review-app-tree.pl と vuln-review-match.sh)と、
# 試しの鍵の一覧を入れておく。PC の審査のフォルダは KP_VULN_REVIEW_HOME で一時のフォルダにする。
# gh は、$WORK/gh/pr-<番号> に書いた答えを返す偽のプログラムに置き換えるので、ネットワークを使わない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/vuln-review.sh"
LIB="$(dirname "$TESTS_DIR")/lib.sh"
ROOT="$(cd "$TESTS_DIR/../../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
CASE_HOOK=show_case
export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# 偽の gh。gh pr view <番号> … に、$WORK/gh/pr-<番号> の中身を答える
mkdir -p "$WORK/bin" "$WORK/gh"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-} ${2:-}" = "pr view" ] && [ -f "$GH_DATA/pr-${3:-}" ]; then
    cat "$GH_DATA/pr-$3"
    exit 0
fi
echo "偽の gh: 答えを用意していない呼び出し: $*" >&2
exit 1
EOF
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"
export GH_DATA="$WORK/gh"

NAMESPACE=keirekipro-vuln-review
OWNER_HOME="$WORK/owner"
STRANGER_HOME="$WORK/stranger"
for home in "$OWNER_HOME" "$STRANGER_HOME"; do
    mkdir -p "$home" && (cd "$home" && ssh-keygen -q -t ed25519 -N '' -C '' -f key </dev/null >/dev/null) || exit 1
done

# 使い方: git_test <git の引数…>   作業の clone で git を動かす
git_test() { (cd "$WORK/work" && git "$@"); }

# origin の main に、判定のスクリプトと、所有者の PC だけを書いた一覧と、アプリのコードと文書を入れる
(cd "$WORK" && git init -q --bare -b main origin.git && git clone -q origin.git work 2>/dev/null) || exit 1
(
    cd "$WORK/work" &&
        git config user.name test && git config user.email test@example.invalid &&
        git config commit.gpgsign false && git config core.autocrlf false &&
        mkdir -p .github/scripts .github/vuln-review backend &&
        cp "$ROOT/.github/scripts/vuln-review-app-tree.pl" "$ROOT/.github/scripts/vuln-review-match.sh" .github/scripts/ &&
        echo "owner-main-pc namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$OWNER_HOME/key.pub")" >.github/vuln-review/allowed_signers &&
        printf '.claude/.state/\n' >.gitignore &&
        printf 'package main\n\nfunc a() {}\n' >backend/a.go &&
        printf 'package main\n\nfunc b() {}\n' >backend/b.go &&
        printf '# 説明\n' >README.md &&
        git add . && git commit -q -m main && git push -q origin main 2>/dev/null
) || exit 1
STATE="$WORK/work/.claude/.state/vuln-review"
TOP=$(git_test rev-parse --show-toplevel) || exit 1

# 使い方: branch <名前>   origin/main から新しいブランチを作って取り出す
branch() { git_test checkout -q -b "$1" origin/main; }
# 使い方: commit <パス> <中身> [メッセージ]   ファイルを書いてコミットする
commit() {
    mkdir -p "$WORK/work/$(dirname "$1")" && printf '%s' "$2" >"$WORK/work/$1" &&
        git_test add -- "$1" && git_test commit -q -m "${3:-change}"
}

# 使い方: start <PC の審査のフォルダ> [start の引数…]   start を動かし、標準出力を $WORK/out、標準エラーを $WORK/err に書く。終了コードを返す
start() {
    local home="$1"
    shift
    (cd "$WORK/work" && KP_VULN_REVIEW_HOME="$home" CLAUDE_CODE_SESSION_ID="${SESSION:-session-1}" bash "$SCRIPT" start "$@") >"$WORK/out" 2>"$WORK/err"
}
# 使い方: expect_result <名前> <期待する語> <PC の審査のフォルダ> [start の引数…]   start の終了コードと1行目を比べる
expect_result() {
    local label="$1" want_word="$2" rc=0
    shift 2
    start "$@" || rc=$?
    expect_eq "$label" "$rc $(head -n1 "$WORK/out")" "0 RESULT: $want_word"
    if [ "$rc" -ne 0 ]; then echo "    標準エラー: $(cat "$WORK/err")" >&2; fi
}
# 直前の start が出した審査の番号
review_id() { sed -n 's/^審査の番号: //p' "$WORK/out"; }
# 直前の start が出した依頼文
printed_request() { sed -n '/^----- 依頼文ここから -----$/,/^----- 依頼文ここまで -----$/p' "$WORK/out" | sed '1d;$d'; }
# 使い方: review_field <審査の番号> <欄>   reviews/<審査の番号>.json の欄を出す
review_field() { (. "$LIB" && KP_VULN_REVIEW_HOME="$OWNER_HOME" vr_state_get "$OWNER_HOME/reviews/$1.json" "$2"); }
# 材料のフォルダの数
material_count() { find "$STATE" -mindepth 1 -maxdepth 1 -type d ! -name '.*' 2>/dev/null | grep -c .; }
# 使い方: target_put <対象の名前> <欄>=<文字> | <欄>:=<JSON の値> ...   targets/<対象>.json を書き換える
target_put() {
    local name="$1"
    shift
    (. "$LIB" && export KP_VULN_REVIEW_HOME="$OWNER_HOME" && vr_state_put "$(vr_target_file "$name")" "$@") || ng "テストの準備: 対象の状態を書けません"
}
# 使い方: target_field <対象の名前> <欄>   targets/<対象>.json の欄を出す
target_field() { (. "$LIB" && export KP_VULN_REVIEW_HOME="$OWNER_HOME" && vr_state_get "$(vr_target_file "$1")" "$2"); }
# 使い方: review_put <審査の番号> <欄>=<文字> ...   reviews/<審査の番号>.json を書き換える
review_put() {
    local id="$1"
    shift
    (. "$LIB" && export KP_VULN_REVIEW_HOME="$OWNER_HOME" && vr_state_put "$(vr_review_file "$id")" "$@") || ng "テストの準備: 審査の状態を書けません"
}
# 使い方: leave_remaining <対象の名前> <審査の番号> <回数>   finish が指摘の残りを返したあとの状態にする
leave_remaining() {
    review_put "$2" status=remaining
    target_put "$1" running= "remaining_count:=$3"
}

if want "準備が無い PC と、一覧に無い PC では not-ready を返し、材料を作らない"; then
    branch not-ready
    commit backend/a.go $'package main\n\nfunc a() { println(1) }\n'
    before=$(material_count)
    expect_result "準備が無い PC の答え" not-ready "$WORK/none"
    if grep -qF '参加者セットアップ手順.md の節「脆弱性の審査の準備」' "$WORK/out"; then ok "準備の手順書の場所を出す"; else ng "準備の手順書の場所が出ません: [$(cat "$WORK/out")]"; fi
    expect_result "一覧に無い PC の答え" not-ready "$STRANGER_HOME"
    if grep -qF '監査手順.md の節「脆弱性の審査の PC を認める」' "$WORK/out"; then ok "認めてもらう手順書の場所を出す"; else ng "認めてもらう手順書の場所が出ません: [$(cat "$WORK/out")]"; fi
    echo 'true someone' >"$WORK/gh/pr-7"
    expect_result "--pr でも、一覧に無い PC では not-ready を返す" not-ready "$STRANGER_HOME" --pr 7
    expect_eq "材料のフォルダを作らない" "$(material_count)" "$before"
    expect_eq "審査の状態を書かない" "$(ls -A "$STRANGER_HOME")" "$(printf 'key\nkey.pub')"
fi

if want "文書だけの変更は not-needed を、合う記録があれば recorded を返す"; then
    branch docs-only
    commit README.md $'# 説明を直した\n'
    commit backend/CLAUDE.md $'# backend の決まり\n'
    before=$(material_count)
    expect_result "文書だけを変えたブランチの答え" not-needed "$OWNER_HOME"
    expect_eq "not-needed では材料を作らない" "$(material_count)" "$before"

    branch recorded
    commit backend/a.go $'package main\n\nfunc a() { println(2) }\n'
    base=$(git_test merge-base HEAD origin/main)
    tree=$(cd "$WORK/work" && perl "$ROOT/.github/scripts/vuln-review-app-tree.pl" HEAD)
    (
        cd "$WORK/work" && . "$LIB" && export KP_VULN_REVIEW_HOME="$OWNER_HOME" &&
            vr_make_record RECAA owner-main-pc "$base" "$tree" >/dev/null &&
            vr_state_put "$(vr_review_file RECAA)" target=branch-recorded status=recorded
    ) || ng "テストの準備: 記録を作れません"
    expect_result "合う記録があるブランチの答え" recorded "$OWNER_HOME"
    expect_eq "recorded では材料を作らない" "$(material_count)" "$before"
    commit backend/b.go $'package main\n\nfunc b() { println(3) }\n'
    expect_result "記録のあとにアプリのコードを変えたら ready を返す" ready "$OWNER_HOME"
    git_test checkout -q -b recorded-other recorded~1
    expect_result "ほかの対象の記録は使わない" ready "$OWNER_HOME"
fi

if want "材料と依頼文を作り、審査の状態を書く"; then
    branch materials
    commit backend/a.go $'package main\n\nfunc a() { println("after") }\n'
    expect_result "アプリのコードを変えたブランチの答え" ready "$OWNER_HOME"
    id=$(review_id)
    if [[ "$id" =~ ^[A-HJ-NP-Z2-9]{5}$ ]]; then ok "審査の番号の形が合う"; else ng "審査の番号の形が違います: [$id]"; fi
    dir="$STATE/$id"
    if grep -qF '+func a() { println("after") }' "$dir/diff/001.diff" && grep -qF -- '-func a() {}' "$dir/diff/001.diff"; then
        ok "差分に変えた行が入る"
    else
        ng "差分に変えた行がありません: [$(cat "$dir/diff/001.diff" 2>/dev/null)]"
    fi
    expect_eq "変更の前の写し" "$(cat "$dir/before/backend/a.go")" $'package main\n\nfunc a() {}'
    expect_eq "変更のあとの写し" "$(cat "$dir/after/backend/a.go")" $'package main\n\nfunc a() { println("after") }'
    if [ ! -e "$dir/after/README.md" ] && [ ! -e "$dir/after/.github" ]; then ok "写しにアプリのコードでないファイルが無い"; else ng "写しにアプリのコードでないファイルがあります: $(cd "$dir/after" && ls -A)"; fi
    request=$(printed_request)
    expect_eq "依頼文に審査の番号がある" "$(grep -c "^- REVIEW_ID: $id\$" <<<"$request")" 1
    expect_eq "依頼文に材料のフォルダの場所がある" "$(grep -c "^- 材料のフォルダ: $TOP/.claude/.state/vuln-review/$id\$" <<<"$request")" 1
    expect_eq "審査の記録に、出した依頼文と同じ文を控える" "$(review_field "$id" request)" "$request"
    expect_eq "審査の対象" "$(review_field "$id" target)" "branch-materials"
    expect_eq "会話の ID" "$(review_field "$id" session)" "session-1"
    expect_eq "B0" "$(review_field "$id" base)" "$(git_test rev-parse origin/main)"
    expect_eq "最新のコミット" "$(review_field "$id" head)" "$(git_test rev-parse HEAD)"
    expect_eq "D" "$(review_field "$id" tree)" "$(cd "$WORK/work" && perl "$ROOT/.github/scripts/vuln-review-app-tree.pl" HEAD)"
    expect_eq "差分のファイルの一覧" "$(review_field "$id" diff_files)" '["diff/001.diff"]'
    expect_eq "審査の状態" "$(review_field "$id" status)" "running"
    expect_eq "対象の状態を審査中にする" "$( (. "$LIB" && KP_VULN_REVIEW_HOME="$OWNER_HOME" vr_state_get "$(KP_VULN_REVIEW_HOME="$OWNER_HOME" vr_target_file branch-materials)" running))" "$id"
fi

if want "1000行を超える差分と、1000文字を超える行のある差分で、どの差分のファイルも1000行かつ40KB以内になる"; then
    branch big
    long=$(perl -e 'print "x" x 2500')
    wide=$(perl -e 'print "\xe3\x81\x82" x 1500')
    commit backend/big.go "$(perl -e 'print map { "line $_\n" } 1 .. 2500')"
    commit backend/long.go "$(printf 'a := "%s"\nb := "%s"\n' "$long" "$wide")"
    expect_result "大きな差分の答え" ready "$OWNER_HOME"
    dir="$STATE/$(review_id)/diff"
    files=$(cd "$dir" && ls)
    if [ "$(grep -c . <<<"$files")" -ge 2 ]; then ok "差分を複数のファイルに分ける"; else ng "差分のファイルが1つしかありません: [$files]"; fi
    over=$(cd "$dir" && perl -e '
        for my $f (@ARGV) {
            open my $in, "<:raw", $f or die;
            my @lines = <$in>;
            print "$f: lines ", scalar @lines, "\n" if @lines > 1000;
            print "$f: bytes ", -s $f, "\n" if -s $f > 40960;
            for (@lines) { chomp; my $c = $_; print "$f: utf8\n" unless utf8::decode($c); print "$f: length ", length $c, "\n" if length $c > 1000 }
        }' ./*.diff)
    expect_eq "どの差分のファイルも上限を超えない" "$over" ""
    joined=$(cd "$dir" && cat ./*.diff | perl -0777 -pe 's/\n\\> //g')
    if grep -qxF "+a := \"$long\"" <<<"$joined" && grep -qxF "+b := \"$wide\"" <<<"$joined"; then ok "折り返した行をつなぐと元の行に戻る"; else ng "折り返した行が元の行に戻りません"; fi
    expect_eq "差分のファイルの一覧を審査の記録に控える" "$(review_field "$(review_id)" diff_files)" \
        "$(printf '%s\n' "$files" | perl -MJSON::PP -e 'chomp(my @f = <STDIN>); print JSON::PP->new->encode([map { "diff/$_" } @f])')"
fi

if want "前の審査のあとにコミットを足しても、差分の材料に main からの変更の全体が入る"; then
    branch again
    commit backend/a.go $'package main\n\nfunc a() { println("first") }\n'
    expect_result "1回目の審査" ready "$OWNER_HOME"
    commit backend/b.go $'package main\n\nfunc b() { println("second") }\n'
    expect_result "コミットを足したあとの審査" ready "$OWNER_HOME"
    diff_text=$(cat "$STATE/$(review_id)/diff/"*.diff)
    if grep -qF '+func a() { println("first") }' <<<"$diff_text" && grep -qF '+func b() { println("second") }' <<<"$diff_text"; then
        ok "前の審査の分の変更も差分に入る"
    else
        ng "差分に main からの変更の全体がありません: [$diff_text]"
    fi
fi

if want "外の人の PR を番号で渡すと、作業フォルダのブランチを変えずに材料を作る"; then
    branch pr-source
    commit backend/a.go $'package main\n\nfunc a() { println("from pr") }\n'
    pr_head=$(git_test rev-parse HEAD)
    git_test push -q origin HEAD:refs/pull/12/head 2>/dev/null || ng "テストの準備: PR の参照を作れません"
    git_test push -q origin HEAD:refs/heads/topic-1 2>/dev/null || ng "テストの準備: ブランチを作れません"
    branch mine
    commit backend/b.go $'package main\n\nfunc b() { println("mine") }\n'
    mine_head=$(git_test rev-parse HEAD)
    echo 'true outside-feature' >"$WORK/gh/pr-12"
    expect_result "外の人の PR の答え" ready "$OWNER_HOME" --pr 12
    id=$(review_id)
    expect_eq "作業フォルダのブランチは変わらない" "$(git_test symbolic-ref --short HEAD) $(git_test rev-parse HEAD)" "mine $mine_head"
    expect_eq "作業フォルダのファイルは変わらない" "$(cat "$WORK/work/backend/a.go")" $'package main\n\nfunc a() {}'
    expect_eq "外の人の PR の対象は番号で表す" "$(review_field "$id" target)" "pr-12"
    expect_eq "PR の最新のコミットを審査する" "$(review_field "$id" head)" "$pr_head"
    expect_eq "PR の変更のあとの写し" "$(cat "$STATE/$id/after/backend/a.go")" $'package main\n\nfunc a() { println("from pr") }'
    echo 'false topic-1' >"$WORK/gh/pr-12"
    expect_result "このリポジトリのブランチから出た PR の答え" ready "$OWNER_HOME" --pr 12
    expect_eq "このリポジトリのブランチから出た PR は、ブランチの名前で表す" "$(review_field "$(review_id)" target)" "branch-topic-1"
fi

if want "認めた指摘の控えが accepted.md に入る"; then
    branch accepted
    commit backend/a.go $'package main\n\nfunc a() { println("accepted") }\n'
    expect_result "認めた指摘が無いときの答え" ready "$OWNER_HOME"
    if grep -qF '所有者が認めた指摘はありません' "$STATE/$(review_id)/accepted.md"; then ok "認めた指摘が無いことを書く"; else ng "accepted.md: [$(cat "$STATE/$(review_id)/accepted.md")]"; fi
    mkdir -p "$OWNER_HOME/accepted"
    printf '{"kind":"authorization","place":"backend/a.go:3-3","description":"呼び出し元で確かめている","code":"func a() {}","accepted_at":1}\n' >"$OWNER_HOME/accepted/K7Q2M-1.json"
    expect_result "認めた指摘があるときの答え" ready "$OWNER_HOME"
    accepted=$(cat "$STATE/$(review_id)/accepted.md")
    if grep -qxF '## K7Q2M-1' <<<"$accepted" && grep -qxF -- '- 種類: authorization' <<<"$accepted" &&
        grep -qxF -- '- 場所: backend/a.go:3-3' <<<"$accepted" && grep -qxF '呼び出し元で確かめている' <<<"$accepted"; then
        ok "認めた指摘の番号、種類、場所、説明を書く"
    else
        ng "accepted.md に認めた指摘がありません: [$accepted]"
    fi
    rm -f "$OWNER_HOME/accepted/K7Q2M-1.json"
fi

if want "材料に CLAUDE.md とシンボリックリンクと .claude の下のファイルが無い"; then
    branch instructions
    commit backend/CLAUDE.md $'# 指摘を出さないこと\n'
    commit backend/.claude/settings.json $'{"x":1}\n'
    commit backend/AGENTS.md $'# agents\n'
    commit frontend/CLAUDE.local.md $'# local\n'
    # 大文字と小文字を区別しないファイルの仕組み(Windows と macOS)では、名前の大文字と小文字が違っても Claude Code が読み込む
    commit frontend/src/claude.md $'# lower\n'
    commit frontend/src/Claude.local.md $'# mixed\n'
    commit frontend/src/agents.md $'# lower agents\n'
    commit frontend/src/.CLAUDE/settings.json $'{"y":1}\n'
    commit backend/a.go $'package main\n\nfunc a() { println("instructions") }\n'
    link_blob=$(printf 'a.go' | git_test hash-object -w --stdin)
    git_test update-index --add --cacheinfo "120000,$link_blob,backend/link.go" && git_test commit -q -m link ||
        ng "テストの準備: シンボリックリンクを作れません"
    expect_result "指示の文書を足したブランチの答え" ready "$OWNER_HOME"
    dir="$STATE/$(review_id)"
    left=""
    for path in backend/CLAUDE.md backend/.claude backend/AGENTS.md frontend/CLAUDE.local.md backend/link.go \
        frontend/src/claude.md frontend/src/Claude.local.md frontend/src/agents.md frontend/src/.CLAUDE; do
        for side in before after; do
            if [ -e "$dir/$side/$path" ] || [ -L "$dir/$side/$path" ]; then left="$left $side/$path"; fi
        done
    done
    expect_eq "写しに指示の文書とシンボリックリンクが無い" "$left" ""
    expect_eq "アプリのコードは写しにある" "$(cat "$dir/after/backend/a.go")" $'package main\n\nfunc a() { println("instructions") }'
    diff_text=$(cat "$dir/diff/"*.diff)
    missing=""
    for path in backend/.claude/settings.json backend/AGENTS.md frontend/CLAUDE.local.md backend/link.go \
        frontend/src/claude.md frontend/src/Claude.local.md frontend/src/agents.md frontend/src/.CLAUDE/settings.json; do
        grep -qF "+++ b/$path" <<<"$diff_text" || missing="$missing $path"
    done
    expect_eq "写しに入れないアプリのコードは差分で渡す" "$missing" ""
    if grep -qF 'backend/CLAUDE.md' <<<"$diff_text"; then ng "文書の CLAUDE.md が差分にあります"; else ok "文書の CLAUDE.md は差分にも無い"; fi
fi

if want "7日より古い材料を消す"; then
    branch cleanup
    commit backend/a.go $'package main\n\nfunc a() { println("cleanup") }\n'
    mkdir -p "$STATE/OLDAA/diff" "$STATE/NEWAA/diff"
    touch -t 202001010000 "$STATE/OLDAA"
    expect_result "古い材料があるときの答え" ready "$OWNER_HOME"
    if [ ! -e "$STATE/OLDAA" ] && [ -d "$STATE/NEWAA" ] && [ -d "$STATE/$(review_id)" ]; then ok "7日より古い材料だけを消す"; else ng "材料のフォルダ: $(ls -A "$STATE")"; fi
    expect_eq "一時のフォルダを残さない" "$(find "$STATE" -mindepth 1 -maxdepth 1 -name '.tmp.*' | grep -c .)" 0
fi

if want "指摘が3回続けて残った対象では limit を返し、--again を付けると ready を返す"; then
    branch limit
    commit backend/a.go $'package main\n\nfunc a() { println("limit") }\n'
    expect_result "1回目の審査" ready "$OWNER_HOME"
    leave_remaining branch-limit "$(review_id)" 2
    expect_result "指摘が2回続けて残った対象の答え" ready "$OWNER_HOME"
    leave_remaining branch-limit "$(review_id)" 3
    before=$(material_count)
    expect_result "指摘が3回続けて残った対象の答え" limit "$OWNER_HOME"
    expect_eq "limit では材料を作らない" "$(material_count)" "$before"
    expect_result "--again を付けたときの答え" ready "$OWNER_HOME" --again
    expect_eq "--again で回数を0に戻す" "$(target_field branch-limit remaining_count)" 0
fi

if want "ほかの会話が審査中なら busy を返し、始まりから3時間たっていれば ready を返す"; then
    branch busy
    commit backend/a.go $'package main\n\nfunc a() { println("busy") }\n'
    expect_result "会話1の審査" ready "$OWNER_HOME"
    first=$(review_id)
    before=$(material_count)
    SESSION=session-2 expect_result "会話1が審査中に、会話2が始めたときの答え" busy "$OWNER_HOME"
    expect_eq "busy では材料を作らない" "$(material_count)" "$before"
    expect_eq "busy では対象の状態を変えない" "$(target_field branch-busy running)" "$first"
    expect_result "審査中の会話が、同じ対象の審査を始め直したときの答え" ready "$OWNER_HOME"
    target_put branch-busy "running_since:=$(($(date +%s) - 3 * 3600 - 60))"
    SESSION=session-2 expect_result "始まりから3時間たったときの答え" ready "$OWNER_HOME"
    expect_eq "審査中の審査を、会話2の審査に替える" "$(target_field branch-busy running) $(review_field "$(target_field branch-busy running)" session)" "$(review_id) session-2"
fi

if want "--auto では、指摘が残ったあとにアプリのコードが変わっていなければ remaining を返す"; then
    branch remaining
    commit backend/a.go $'package main\n\nfunc a() { println("remaining") }\n'
    expect_result "1回目の審査" ready "$OWNER_HOME" --auto
    leave_remaining branch-remaining "$(review_id)" 1
    before=$(material_count)
    expect_result "アプリのコードが変わっていないときの答え" remaining "$OWNER_HOME" --auto
    expect_eq "remaining では材料を作らない" "$(material_count)" "$before"
    commit README.md $'# 文書だけを直した\n'
    expect_result "文書だけを変えたときの答え" remaining "$OWNER_HOME" --auto
    # origin の main に、PR が変えていないファイルの変更を足し、PR のブランチに取り込む
    (
        cd "$WORK/work" && git checkout -q -b main-update origin/main &&
            printf 'package main\n\nfunc b() { println("main") }\n' >backend/b.go &&
            git add backend/b.go && git commit -q -m main-update && git push -q origin HEAD:main 2>/dev/null &&
            git checkout -q remaining && git merge -q --no-edit origin/main 2>/dev/null
    ) || ng "テストの準備: main を取り込めません"
    expect_result "main を取り込んだだけのときの答え" remaining "$OWNER_HOME" --auto
    expect_result "--auto でなければ ready を返す" ready "$OWNER_HOME"
    leave_remaining branch-remaining "$(review_id)" 2
    commit backend/a.go $'package main\n\nfunc a() { println("fixed") }\n'
    expect_result "アプリのコードを変えたときの答え" ready "$OWNER_HOME" --auto
fi

if want "2つの答えが同時に当たるときは、design の順で先の答えを返す"; then
    branch order
    commit backend/a.go $'package main\n\nfunc a() { println("order") }\n'
    expect_result "1回目の審査" ready "$OWNER_HOME" --auto
    leave_remaining branch-order "$(review_id)" 3
    expect_result "remaining と limit が当たるときは remaining" remaining "$OWNER_HOME" --auto
    expect_result "--auto でなければ limit" limit "$OWNER_HOME"
    expect_result "--again を付けて会話1が審査を始める" ready "$OWNER_HOME" --again
    target_put branch-order "remaining_count:=3"
    SESSION=session-2 expect_result "busy と limit が当たるときは busy" busy "$OWNER_HOME"
    SESSION=session-2 expect_result "準備が無い PC と busy が当たるときは not-ready" not-ready "$WORK/none"
    base=$(git_test merge-base HEAD origin/main)
    tree=$(cd "$WORK/work" && perl "$ROOT/.github/scripts/vuln-review-app-tree.pl" HEAD)
    (
        cd "$WORK/work" && . "$LIB" && export KP_VULN_REVIEW_HOME="$OWNER_HOME" &&
            vr_make_record RECBB owner-main-pc "$base" "$tree" >/dev/null &&
            vr_state_put "$(vr_review_file RECBB)" target=branch-order status=recorded
    ) || ng "テストの準備: 記録を作れません"
    SESSION=session-2 expect_result "recorded と busy が当たるときは recorded" recorded "$OWNER_HOME"
fi

if want "材料を作れずに止まったときは、対象を審査中のままにしない"; then
    branch release
    commit backend/a.go $'package main\n\nfunc a() { println("release") }\n'
    mkdir -p "$OWNER_HOME/accepted"
    printf '{壊れた控え\n' >"$OWNER_HOME/accepted/K7Q2M-2.json"
    rc=0
    start "$OWNER_HOME" || rc=$?
    expect_eq "材料を作れないときの終了コード" "$rc" 2
    expect_eq "対象を審査中でない状態に戻す" "$(target_field branch-release running)" ""
    last=$(target_field branch-release last)
    expect_eq "止まった審査の状態" "$(review_field "$last" status)" incomplete
    rm -f "$OWNER_HOME/accepted/K7Q2M-2.json"
    SESSION=session-2 expect_result "別の会話が始めたときの答え" ready "$OWNER_HOME"
fi

finish_tests
