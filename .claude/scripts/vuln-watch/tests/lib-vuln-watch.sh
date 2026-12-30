# shellcheck shell=bash
# =====================================================================
# .claude/scripts/vuln-watch/ のテストのうち、スタブの curl と gh を使うものが共通に使う処理
#
# 各テストは、このフォルダの場所を HERE に設定し、lib-check.sh を読み込んでから、次の2行で読み込む。
#   # shellcheck source=.claude/scripts/vuln-watch/tests/lib-vuln-watch.sh
#   . "$(dirname "$0")/lib-vuln-watch.sh"
# 名前が test- で始まらないので、CI はこのファイルを1本のテストとして実行しない。
#
# 読み込むと、一時フォルダを作り、テストの終了時に削除する。TMP_ROOT は bash の形、
# WORK は Windows の git と perl にも渡せる形(C:/...)の、同じ一時フォルダのパスである。
# =====================================================================

TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd -P; })

# 開発者の PC の git の設定によって、テストの結果が変わらないようにする
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

ORIG_PATH=$PATH
CASE_NO=0
# 場面ごとの一時フォルダ $CASE を作り、HOME をその中の空のフォルダに変更し、スタブを PATH の先頭に置く。
# 使い方: stub_case <curl か gh>...
stub_case() {
    CASE_NO=$((CASE_NO + 1))
    CASE="$WORK/c$CASE_NO"
    mkdir -p "$CASE/bin" "$CASE/curl" "$CASE/gh" "$CASE/work" "$CASE/home"
    # PATH は : で区切るので、C:/ の形でなく、bash の形のパスを置く
    local bin="$TMP_ROOT/c$CASE_NO/bin" cmd
    export PATH="$bin:$ORIG_PATH"
    for cmd in "$@"; do
        cp "$HERE/fixtures/fake-$cmd.sh" "$bin/$cmd"
        chmod +x "$bin/$cmd"
        if [ "$(command -v "$cmd")" != "$bin/$cmd" ]; then
            echo "スタブの $cmd が PATH の先頭にない: $(command -v "$cmd")" >&2
            exit 2
        fi
    done
    export HOME="$CASE/home"
    export KP_FAKE_CURL_DIR="$CASE/curl" KP_FAKE_GH_DIR="$CASE/gh" KP_FAKE_CURL_LOG="$CASE/curl.log"
    unset KP_FAKE_CURL_DELAY KP_FAKE_GH_FAIL
}

# スタブの curl が <URL> への応答に使うサンプルのパスを、拡張子を除いて出力する。
# スタブの curl は、URL の英数字でない文字を _ に置き換えた名前のファイルを読む。
# 使い方: sample <URL>
sample() { printf '%s/%s' "$KP_FAKE_CURL_DIR" "$(printf '%s' "$1" | perl -pe 's/[^A-Za-z0-9]/_/g')"; }

# スタブの curl が <URL> への応答に使うサンプルを置く
# 使い方: put <URL> <HTTP の状態> <本文のファイル>
put() {
    printf '%s' "$2" >"$(sample "$1").status"
    cp "$3" "$(sample "$1").body"
}

# テストの対象が $CASE/out.json に出力した JSON を $d に読み、perl の式を評価した値を出力する
# 使い方: out '<perl の式>'
out() { pj "$1" <"$CASE/out.json"; }

# git の準備に使う。失敗したまま確認に進まないように、テストを終了コード2で終了する
# 使い方: g <リポジトリ> <git の引数>...
g() { git -C "$@" >/dev/null 2>&1 || { echo "git の準備に失敗した: $*" >&2; exit 2; }; }
