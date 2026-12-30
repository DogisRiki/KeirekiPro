# shellcheck shell=bash
# =====================================================================
# バージョンの公開日時を調べるスクリプトのテストが共通に使う処理
#
# test-check-ci-tool-release-age.sh、test-check-go-release-age.sh、test-ci-tool-version-update.sh、
# test-lib-ci-tool-releases.sh が、lib-test.sh のあとに読み込む。
#
# 読み込むと、偽の gh と curl を $WORK/bin に置いて PATH の先頭に入れ、git と配布元の環境変数を設定し、
# 次の関数を定義する。
#   応答を足す関数              : fx、node_rel、trivy_rel、node_tag
#   PR のブランチを作る関数     : commit_as、base_commit、branch_head、finish
#   検査の結果を確認する関数    : expect
# テストは、応答を足す前に、FAKE_MAP と FAKE_LOG に空のファイルの場所を入れ、場合ごとに N を1つ増やす。
# =====================================================================

# 応答のファイルの名前に入れる、場合の番号
N=0

# 偽の gh と curl はどちらも、FAKE_MAP の「取り先<TAB>HTTP の状態<TAB>応答のファイル」の行で応答を返し、
# 呼ばれた取り先を FAKE_LOG に1行ずつ書く。取り先は「gh <API のパス>」か「curl <URL>」と書く。
# 行の無い取り先には 404 を返す。
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'SH'
#!/usr/bin/env bash
[ "${1:-}" = api ] || { echo "偽の gh: 知らない呼び方です: $*" >&2; exit 9; }
key="gh $2"
printf '%s\n' "$key" >>"$FAKE_LOG"
row=$(awk -F '\t' -v k="$key" '$1 == k { print; exit }' "$FAKE_MAP")
if [ -z "$row" ]; then
    echo '{"message":"Not Found"}'
    echo "gh: Not Found (HTTP 404)" >&2
    exit 1
fi
st=$(printf '%s\n' "$row" | cut -f2)
cat "$(printf '%s\n' "$row" | cut -f3)"
if [ "$st" -ge 400 ]; then
    echo "gh: Server Error (HTTP ${st})" >&2
    exit 1
fi
SH
cat >"$WORK/bin/curl" <<'SH'
#!/usr/bin/env bash
out="" fmt="" url=""
while [ "$#" -gt 0 ]; do
    case "$1" in
    -o) out="$2"; shift 2 ;;
    -w) fmt="$2"; shift 2 ;;
    --max-time | --retry) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
    esac
done
key="curl $url"
printf '%s\n' "$key" >>"$FAKE_LOG"
row=$(awk -F '\t' -v k="$key" '$1 == k { print; exit }' "$FAKE_MAP")
st=404 body=/dev/null
if [ -n "$row" ]; then
    st=$(printf '%s\n' "$row" | cut -f2)
    body=$(printf '%s\n' "$row" | cut -f3)
fi
[ -n "$fmt" ] && printf '%s' "$st"
if [ "$st" -ge 400 ]; then
    echo "curl: (22) The requested URL returned error: ${st}" >&2
    exit 22
fi
if [ -n "$out" ]; then cat "$body" >"$out"; else cat "$body"; fi
SH
chmod +x "$WORK/bin/gh" "$WORK/bin/curl"

export PATH="$WORK/bin:$PATH"
export CTR_NODE_DIST_URL="https://node.test/dist"
export CTR_HASHICORP_API="https://hc.test"
export CTR_DOCKER_HUB="https://hub.test"
export FAKE_MAP FAKE_LOG
# git の設定は、この PC の設定を読まず、コミットの名前とメールを環境変数で渡す
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.test
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.test

# 使い方: fx <gh|curl> <取り先> <HTTP の状態> <応答の本文>
fx() {
    local f
    f="$WORK/fx$N-$(wc -l <"$FAKE_MAP" | tr -d ' ').json"
    printf '%s\n' "$4" >"$f"
    printf '%s %s\t%s\t%s\n' "$1" "$2" "$3" "$f" >>"$FAKE_MAP"
}

# 使い方: node_rel <版> <公開日時> / trivy_rel <版> <公開日時>。GitHub の Release の応答を足す
node_rel() {
    fx gh "repos/nodejs/node/releases/tags/v$1" 200 "{\"tag_name\":\"v$1\",\"published_at\":\"$2\"}"
}
trivy_rel() {
    fx gh "repos/aquasecurity/trivy/releases/tags/v$1" 200 "{\"tag_name\":\"v$1\",\"published_at\":\"$2\"}"
}

# 使い方: node_tag <版> <digest> <tag_last_pushed>。Docker Hub の node のタグの応答を足す
node_tag() {
    fx curl "https://hub.test/v2/namespaces/library/repositories/node/tags/$1-bookworm-slim" 200 \
        "{\"name\":\"$1-bookworm-slim\",\"digest\":\"$2\",\"tag_last_pushed\":\"$3\"}"
}

# 次の4つの関数は、作業のリポジトリ $G/work の main に分かれ目のコミットを作り、head のブランチで
# PR の変更をコミットする。両方を $G/remote.git に push し、head のブランチを履歴の深さ1で $G/head に取る。
# テストは、$G/work を作ってから呼び、検査を $G/head の中で流す。

# 使い方: commit_as <変数の名前>。作業のリポジトリの変更をコミットし、SHA を変数に入れる
commit_as() {
    git -C "$G/work" add -A
    git -C "$G/work" commit -q -m "$1"
    printf -v "$1" '%s' "$(git -C "$G/work" rev-parse HEAD)"
}

# 使い方: base_commit。分かれ目のコミットを作り、MB と MAIN_SHA に入れる
base_commit() {
    commit_as MB
    MAIN_SHA="$MB"
}

# 使い方: branch_head。分かれ目のコミットから head のブランチを作る
branch_head() {
    git -C "$G/work" checkout -q -b head "$MB"
}

# 使い方: finish [<HTTP の状態> <応答の本文>]。head のコミットを作り、リモートに push して、head を履歴の
# 深さ1で取る。引数は比較の API の応答で、省くと、分かれ目のコミットを返す
finish() {
    commit_as HEAD_SHA
    git init -q --bare "$G/remote.git"
    git -C "$G/remote.git" config uploadpack.allowAnySHA1InWant true
    git -C "$G/work" push -q "file://$G/remote.git" main head 2>/dev/null
    git clone -q --depth 1 --branch head "file://$G/remote.git" "$G/head" 2>/dev/null
    [ "$#" -gt 0 ] || set -- 200 "{\"status\":\"ahead\",\"merge_base_commit\":{\"sha\":\"${MB}\"}}"
    fx gh "repos/o/r/compare/${MAIN_SHA}...${HEAD_SHA}" "$1" "$2"
}

# 使い方: expect <説明> <終了コード> [<確かめ> <値>]...
# RC と、次のファイルを確認する。値はそのままの文字で比べる。
#   out は $WORK/out.txt、summary は $WORK/summary.md、changed は $WORK/changed.tsv、log は $FAKE_LOG
# 確かめは次のどれか。
#   <ファイル>: 値と同じ行がある
#   has-<ファイル>: 値を含む行がある
#   no-<ファイル>: 値を含む行が無い
#   lines-<ファイル>: 行の数が値と同じ
expect() {
    local name="$1" rc="$2" kind f
    shift 2
    if [ "$RC" -ne "$rc" ]; then
        fail "$name" "終了コードが ${RC}(期待は ${rc})。出力: $(head -c 800 "$WORK/out.txt") / 標準エラー: $(head -c 300 "$WORK/err.txt")"
        return
    fi
    while [ "$#" -ge 2 ]; do
        kind="$1"
        case "${kind#*-}" in
        out) f="$WORK/out.txt" ;;
        summary) f="$WORK/summary.md" ;;
        changed) f="$WORK/changed.tsv" ;;
        log) f="$FAKE_LOG" ;;
        esac
        case "$kind" in
        no-*)
            if grep -qF -- "$2" "$f"; then
                fail "$name" "${kind#no-} に「$2」を含む行があります: $(grep -F -- "$2" "$f" | head -n 1)"
                return
            fi
            ;;
        has-*)
            if ! grep -qF -- "$2" "$f"; then
                fail "$name" "${kind#has-} に「$2」を含む行がありません。中身: $(head -c 800 "$f")"
                return
            fi
            ;;
        lines-*)
            if [ "$(grep -c '' "$f" 2>/dev/null)" != "$2" ]; then
                fail "$name" "${kind#lines-} の行の数が $(grep -c '' "$f" 2>/dev/null)(期待は $2)。中身: $(tr '\n' '|' <"$f" 2>/dev/null)"
                return
            fi
            ;;
        *)
            if ! grep -qxF -- "$2" "$f" 2>/dev/null; then
                fail "$name" "${kind} に「$2」の行がありません。中身: $(head -c 800 "$f" 2>/dev/null)"
                return
            fi
            ;;
        esac
        shift 2
    done
    pass "$name"
}
