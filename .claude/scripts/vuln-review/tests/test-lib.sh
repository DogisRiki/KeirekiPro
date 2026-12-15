#!/usr/bin/env bash
# =====================================================================
# lib.sh(脆弱性の審査の、登録の確認、署名、状態、ロックの関数)の自動テスト
#
# 実行: bash .claude/scripts/vuln-review/tests/test-lib.sh
# 前提: bash・git・ssh-keygen・perl(JSON::PP)
# 一時のリポジトリと origin を作り、PC の審査のフォルダは KP_VULN_REVIEW_HOME で一時のフォルダにする。
# gh は、呼ばれたら失敗する偽のプログラムに置き換えるので、ネットワークを使わない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
LIB="$(dirname "$TESTS_DIR")/lib.sh"
ROOT="$(cd "$TESTS_DIR/../../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
CASE_HOOK=show_case
export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

mkdir -p "$WORK/bin"
printf '#!/usr/bin/env bash\necho "偽の gh: lib.sh は gh を呼ばない: $*" >&2\nexit 1\n' >"$WORK/bin/gh"
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

# shellcheck source=.claude/scripts/vuln-review/lib.sh
. "$LIB"

NAMESPACE=keirekipro-vuln-review

# 使い方: make_home <フォルダ>   鍵の組だけを置いた、PC の審査のフォルダを作る
make_home() {
    mkdir -p "$1" && (cd "$1" && ssh-keygen -q -t ed25519 -N '' -C '' -f key </dev/null >/dev/null)
}

# 使い方: signer_line <行の名前> <PC の審査のフォルダ>   一覧の1行を出す
signer_line() { echo "$1 namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$2/key.pub")"; }

# 使い方: make_origin <一覧の中身のファイル>   一覧を main に入れた origin と、その clone の work を作り直す
make_origin() {
    rm -rf "$WORK/origin.git" "$WORK/work" "$WORK/other"
    # Windows の git は /tmp で始まるパスを読めないので、フォルダに移って名前だけを渡す
    (cd "$WORK" && git init -q --bare -b main origin.git && git clone -q origin.git work 2>/dev/null) || return 1
    (
        cd "$WORK/work" &&
            git config user.name test && git config user.email test@example.invalid &&
            git config commit.gpgsign false && git config core.autocrlf false &&
            mkdir -p .github/vuln-review && cp "$1" .github/vuln-review/allowed_signers &&
            git add . && git commit -q -m list && git push -q origin main 2>/dev/null
    )
}

OWNER_HOME="$WORK/owner"
DEVELOPER_HOME="$WORK/developer"
STRANGER_HOME="$WORK/stranger"
for home in "$OWNER_HOME" "$DEVELOPER_HOME" "$STRANGER_HOME"; do
    make_home "$home" || exit 1
done
{
    echo '# 注釈の行'
    echo
    signer_line owner-main-pc "$OWNER_HOME"
    signer_line developer-pc-2 "$DEVELOPER_HOME"
} >"$WORK/signers"
make_origin "$WORK/signers" || exit 1

# 使い方: registration <PC の審査のフォルダ> [フォルダ]   そのフォルダの git で vr_registration を動かし、出力を $WORK/out に書く
registration() {
    (cd "${2:-$WORK/work}" && KP_VULN_REVIEW_HOME="$1" vr_registration) >"$WORK/out" 2>"$WORK/err"
}

if want "準備が無い、一覧に無い、developer、owner の4つを見分け、前の2つでは手順書の場所を出す"; then
    rc=0
    registration "$WORK/none" || rc=$?
    expect_eq "準備の無い PC の答え" "$rc $(head -n1 "$WORK/out")" "0 no-setup"
    if grep -qF '参加者セットアップ手順.md の節「脆弱性の審査の準備」' "$WORK/out"; then ok "準備の無い PC では、準備の手順書の場所を出す"; else ng "準備の手順書の場所が出ません: [$(cat "$WORK/out")]"; fi
    rc=0
    registration "$STRANGER_HOME" || rc=$?
    expect_eq "一覧に無い PC の答え" "$rc $(head -n1 "$WORK/out")" "0 not-listed"
    if grep -qF '監査手順.md の節「脆弱性の審査の PC を認める」' "$WORK/out"; then ok "一覧に無い PC では、所有者に認めてもらう手順書の場所を出す"; else ng "所有者に認めてもらう手順書の場所が出ません: [$(cat "$WORK/out")]"; fi
    rc=0
    registration "$DEVELOPER_HOME" || rc=$?
    expect_eq "開発者の PC の答え" "$rc $(cat "$WORK/out")" "0 developer developer-pc-2"
    rc=0
    registration "$OWNER_HOME" || rc=$?
    expect_eq "所有者の PC の答え" "$rc $(cat "$WORK/out")" "0 owner owner-main-pc"
fi

if want "別の作業フォルダからも同じ鍵の登録を読む"; then
    # 別の clone では、一覧から開発者の行を消したブランチを取り出しておく。登録は、取り出したブランチではなく origin/main で決まる
    (
        cd "$WORK" && git clone -q origin.git other 2>/dev/null && cd other &&
            git config user.name test && git config user.email test@example.invalid && git config commit.gpgsign false &&
            git checkout -q -b topic && grep -v '^developer-pc-2 ' "$WORK/signers" >.github/vuln-review/allowed_signers &&
            git commit -q -am remove
    )
    registration "$DEVELOPER_HOME" "$WORK/other"
    expect_eq "別の clone からも、同じ PC の審査のフォルダの登録を origin/main で読む" "$(cat "$WORK/out")" "developer developer-pc-2"
    (cd "$WORK/work" && git worktree add -q ../wt -b wt 2>/dev/null)
    registration "$OWNER_HOME" "$WORK/wt"
    expect_eq "worktree からも、同じ PC の審査のフォルダの登録を読む" "$(cat "$WORK/out")" "owner owner-main-pc"
fi

if want "一覧から行を消すと、一覧に無い PC になる"; then
    grep -v '^developer-pc-2 ' "$WORK/signers" >"$WORK/signers-removed"
    make_origin "$WORK/signers-removed"
    registration "$DEVELOPER_HOME"
    expect_eq "行を消した PC の答え" "$(head -n1 "$WORK/out")" "not-listed"
    make_origin "$WORK/signers"
fi

if want "壊れた一覧と、同じ名前の行が2つある一覧と、読めない一覧では 2 を返す"; then
    { cat "$WORK/signers"; echo 'developer-pc-2 ssh-ed25519 AAAA'; } >"$WORK/signers-broken"
    make_origin "$WORK/signers-broken"
    rc=0
    registration "$OWNER_HOME" || rc=$?
    expect_eq "形の違う行のある一覧" "$rc $(cat "$WORK/out")" "2 "
    { cat "$WORK/signers"; signer_line owner-main-pc "$STRANGER_HOME"; } >"$WORK/signers-twice"
    make_origin "$WORK/signers-twice"
    rc=0
    registration "$STRANGER_HOME" || rc=$?
    expect_eq "同じ名前の行が2つある一覧" "$rc $(cat "$WORK/out")" "2 "
    make_origin "$WORK/signers"
    (cd "$WORK/work" && git update-ref -d refs/remotes/origin/main)
    rc=0
    registration "$OWNER_HOME" || rc=$?
    expect_eq "origin/main の無いリポジトリ" "$rc $(cat "$WORK/out")" "2 "
    make_origin "$WORK/signers"
fi

if want "審査の記録の行を、一覧の鍵で検証できる形で作って置く"; then
    b0=$(printf 'a%.0s' $(seq 1 40))
    tree=$(printf 'b%.0s' $(seq 1 40))
    rc=0
    line=$(KP_VULN_REVIEW_HOME="$DEVELOPER_HOME" vr_make_record K7Q2M developer-pc-2 "$b0" "$tree") || rc=$?
    expect_eq "終了コード" "$rc" 0
    expect_eq "records に置いた行は、出した行と同じ" "$(cat "$DEVELOPER_HOME/records/K7Q2M")" "$line"
    pattern="^<!-- $NAMESPACE v1 developer-pc-2 $b0 $tree ([A-Za-z0-9+/]+=*) -->\$"
    if [[ "$line" =~ $pattern ]]; then
        ok "記録の行の形"
        {
            echo '-----BEGIN SSH SIGNATURE-----'
            printf '%s\n' "${BASH_REMATCH[1]}" | fold -w 70
            echo '-----END SSH SIGNATURE-----'
        } >"$WORK/record.sig"
        printf '%s v1\nbase %s\ntree %s\n' "$NAMESPACE" "$b0" "$tree" >"$WORK/record.msg"
        cp "$WORK/signers" "$WORK/record.signers"
        if (cd "$WORK" && ssh-keygen -Y verify -f record.signers -I developer-pc-2 -n "$NAMESPACE" -s record.sig <record.msg >/dev/null 2>&1); then
            ok "記録の署名を、一覧の鍵で検証できる"
        else
            ng "記録の署名を、一覧の鍵で検証できません"
        fi
    else
        ng "記録の行の形が違います: [$line]"
    fi
    rc=0
    KP_VULN_REVIEW_HOME="$DEVELOPER_HOME" vr_make_record ../X developer-pc-2 "$b0" "$tree" >/dev/null 2>&1 || rc=$?
    expect_eq "審査の番号の形が違えば作らない" "$rc $(cd "$DEVELOPER_HOME/records" && printf "%s " *)" "2 K7Q2M "
    rc=0
    KP_VULN_REVIEW_HOME="$WORK/none" vr_make_record K7Q2N developer-pc-2 "$b0" "$tree" >/dev/null 2>&1 || rc=$?
    expect_eq "鍵が無ければ作らない" "$rc $([ -e "$WORK/none/records/K7Q2N" ] && echo ある)" "2 "
fi

if want "対象の名前は、ファイルの名前に使えない文字と英大文字を16進の文字に置き換える"; then
    expect_eq "ブランチ" "$(vr_target_name branch feat/Ab_c.d-1)" "branch-feat_2f_41b_5fc.d-1"
    expect_eq "PR の番号" "$(vr_target_name pr 1166)" "pr-1166"
    rc=0
    vr_target_name pr 12a >/dev/null 2>&1 || rc=$?
    expect_eq "数でない PR の番号" "$rc" 2
    expect_eq "対象のファイルの場所" "$(KP_VULN_REVIEW_HOME=/h vr_target_file branch-main)" "/h/targets/branch-main.json"
    rc=0
    vr_target_file 'branch-../x' >/dev/null 2>&1 || rc=$?
    expect_eq "フォルダをさかのぼる対象の名前" "$rc" 2
fi

if want "審査と指摘のファイルの場所は、番号の形が合うときだけ出す"; then
    expect_eq "審査のファイル" "$(KP_VULN_REVIEW_HOME=/h vr_review_file K7Q2M)" "/h/reviews/K7Q2M.json"
    expect_eq "記録のファイル" "$(KP_VULN_REVIEW_HOME=/h vr_record_file K7Q2M)" "/h/records/K7Q2M"
    expect_eq "認めた指摘のファイル" "$(KP_VULN_REVIEW_HOME=/h vr_accepted_file K7Q2M-12)" "/h/accepted/K7Q2M-12.json"
    for bad in K7Q2 K7Q2O k7q2m ../K7Q2M "K7Q2M-0"; do
        rc=0
        vr_review_file "$bad" >/dev/null 2>&1 || rc=$?
        rc2=0
        vr_accepted_file "$bad" >/dev/null 2>&1 || rc2=$?
        expect_eq "形の違う番号 [$bad]" "$rc $rc2" "2 2"
    done
fi

if want "状態のファイルに、文字と数と配列を書いて読む"; then
    file="$WORK/state/targets/branch-x.json"
    vr_state_put "$file" running=K7Q2M streak:=2 'files:=["diff/001.diff","diff/002.diff"]' 'note=日本語の説明'
    expect_eq "文字" "$(vr_state_get "$file" running)" "K7Q2M"
    expect_eq "数" "$(vr_state_get "$file" streak)" "2"
    expect_eq "配列" "$(vr_state_get "$file" files)" '["diff/001.diff","diff/002.diff"]'
    expect_eq "日本語の文字" "$(vr_state_get "$file" note)" "日本語の説明"
    vr_state_put "$file" running:=null streak:=0
    expect_eq "null にした欄は空" "$(vr_state_get "$file" running)" ""
    expect_eq "ほかの欄は残る" "$(vr_state_get "$file" streak) $(vr_state_get "$file" note)" "0 日本語の説明"
    expect_eq "無い欄は空" "$(vr_state_get "$file" nothing)" ""
    expect_eq "無いファイルは空" "$(vr_state_get "$WORK/state/none.json" running)" ""
    expect_eq "一時ファイルが残らない" "$(ls -A "$WORK/state/targets")" "branch-x.json"
    printf '{broken' >"$WORK/state/broken.json"
    rc=0
    vr_state_get "$WORK/state/broken.json" running >/dev/null 2>&1 || rc=$?
    expect_eq "壊れたファイルを読むと 2" "$rc" 2
    rc=0
    vr_state_put "$WORK/state/broken.json" running=X 2>/dev/null || rc=$?
    expect_eq "壊れたファイルに書くと 2 で、中身を変えない" "$rc $(cat "$WORK/state/broken.json")" "2 {broken"
fi

if want "認めた指摘の番号を並べて出す"; then
    home="$WORK/accepted-home"
    expect_eq "認めた指摘が無ければ何も出さない" "$(KP_VULN_REVIEW_HOME="$home" vr_accepted_ids)" ""
    for id in K7Q2M-2 ABCDE-1 K7Q2M-1; do
        vr_state_put "$(KP_VULN_REVIEW_HOME="$home" vr_accepted_file "$id")" kind=x
    done
    expect_eq "番号の並び" "$(KP_VULN_REVIEW_HOME="$home" vr_accepted_ids | tr '\n' ' ')" "ABCDE-1 K7Q2M-1 K7Q2M-2 "
fi

if want "指摘の場所にある、そのコミットのコードの文字を出す"; then
    (
        cd "$WORK/work" && mkdir -p backend &&
            printf 'line 1\nline 2\nline 3\n' >backend/c.go && git add backend/c.go && git commit -q -m code
    ) || ng "テストの準備: コミットを作れません"
    place_code() { (cd "$WORK/work" && vr_place_code HEAD "$1"); }
    expect_eq "1行" "$(place_code backend/c.go:2)" "line 2"
    expect_eq "行の範囲" "$(place_code backend/c.go:2-3)" $'line 2\nline 3'
    for bad in backend/c.go:4 backend/c.go:2-4 backend/c.go:3-2 backend/c.go:0 backend/c.go backend/none.go:1; do
        rc=0
        out=$(place_code "$bad") || rc=$?
        expect_eq "場所が $bad なら何も出さずに 1 を返す" "$rc [$out]" "1 []"
    done
fi

if want "ロックは、対象の状態の書き換えを1つずつ行わせる"; then
    home="$WORK/lock-home"
    export KP_VULN_REVIEW_HOME="$home"
    file=$(vr_target_file branch-x)
    vr_state_put "$file" count:=0
    # ロックの中で、読んでから書くまでの間をあける。ロックが効かなければ、足した回数が失われる
    bump() {
        local n
        n=$(vr_state_get "$file" count)
        sleep 0.05
        vr_state_put "$file" "count:=$((n + 1))"
    }
    for _ in 1 2 3; do
        (for _ in 1 2 3 4 5; do vr_with_lock branch-x bump || exit 1; done) &
    done
    wait
    expect_eq "3つの会話が5回ずつ足すと15" "$(vr_state_get "$file" count)" "15"
    expect_eq "終わるとロックが残らない" "$(ls -A "$home/locks")" ""
    vr_lock branch-x
    rc=0
    (VR_LOCK_WAIT_STEPS=2 && vr_lock branch-x) 2>/dev/null || rc=$?
    expect_eq "ほかの会話がロックを持つ間は、待ったあとに 2" "$rc" 2
    vr_unlock branch-x
    mkdir "$home/locks/branch-x.lock"
    touch -t 202001010000 "$home/locks/branch-x.lock"
    rc=0
    (VR_LOCK_WAIT_STEPS=2 && vr_lock branch-x) 2>/dev/null || rc=$?
    expect_eq "古いロックは捨てて取る" "$rc" 0
    vr_unlock branch-x
    rc=0
    vr_with_lock branch-x false || rc=$?
    expect_eq "コマンドの終了コードを返し、ロックを外す" "$rc $(ls -A "$home/locks")" "1 "
    unset KP_VULN_REVIEW_HOME
fi

finish_tests
