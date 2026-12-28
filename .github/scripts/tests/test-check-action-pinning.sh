#!/usr/bin/env bash
# =====================================================================
# check-action-pinning.sh の自動テスト(guardrails CI から実行)
#
# 一時gitリポジトリにワークフローを置き、終了コードを検証する。
#   0 = 緑(通過) / 1 = 赤(SHA固定されていない参照あり)
# 併せて、Summaryへ出す報告の内容も検証する。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-action-pinning.sh"
# 一時領域の確保に失敗したまま進むと rm -rf が意図しない絶対パスを対象にするため、
# ディレクトリが実在することを確認してから trap を設定する
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

SHA_A=3d3c42e5aac5ba805825da76410c181273ba90b1
SHA_B=249970729cb0ef3589644e2896645e5dc5ba9c38

seed() {
    rm -rf "$WORK/repo"
    mkdir -p "$WORK/repo/.github/workflows"
    cd "$WORK/repo" || exit 1
    git init -q .
    cat >.github/workflows/base.yaml <<EOF
name: Base
on: [pull_request]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@$SHA_A # v7.0.1
      - uses: actions/setup-node@$SHA_B # v6.5.0
EOF
}

# 失敗させるケースが本物のジョブSummaryへ追記されないよう、
# 検査対象のSummaryは捨てる(内容の検証は check_summary が行う)
# 使い方: check <期待exit> <説明> <変更を加える関数>
check() {
    local want="$1" name="$2" mutate="$3" got
    seed
    "$mutate"
    git add -A
    GITHUB_STEP_SUMMARY=/dev/null bash "$SCRIPT" >/dev/null 2>&1
    got=$?
    if [ "$got" = "$want" ]; then
        printf 'ok   %s\n' "$name"
    else
        printf 'FAIL %s (期待 exit=%s / 実際 exit=%s)\n' "$name" "$want" "$got"
        FAILED=1
    fi
}

# 使い方: check_summary <期待する文字列> <説明> <変更を加える関数>
check_summary() {
    local want="$1" name="$2" mutate="$3" summary
    seed
    "$mutate"
    git add -A
    summary="$WORK/summary.md"
    : >"$summary"
    GITHUB_STEP_SUMMARY="$summary" bash "$SCRIPT" >/dev/null 2>&1
    if grep -q "$want" "$summary"; then
        printf 'ok   %s\n' "$name"
    else
        printf 'FAIL %s (Summaryに "%s" が無い)\n' "$name" "$want"
        FAILED=1
    fi
}

add_step() { printf '      - uses: %s\n' "$1" >>.github/workflows/base.yaml; }

m_none() { :; }
m_tag() { add_step "actions/cache@v5"; }
m_major_tag_with_comment() { add_step "actions/cache@v5 # v5.1.0"; }
m_branch() { add_step "actions/cache@main"; }
m_short_sha() { add_step "actions/cache@caa2961 # v5.1.0"; }
m_no_comment() { add_step "actions/cache@caa296126883cff596d87d8935842f9db880ef25"; }
m_empty_comment() { add_step "actions/cache@caa296126883cff596d87d8935842f9db880ef25 #"; }
m_docker() { add_step "docker://alpine:3.20"; }
m_self_workflow() { add_step '$/.github/workflows/base.yaml'; }
m_workspace_workflow() { add_step "./.github/workflows/base.yaml"; }
m_self_action() { add_step '$/.github/actions/setup'; }
m_workspace_action() { add_step "./.github/actions/setup"; }
m_subdir_action() { add_step "github/codeql-action/init@caa296126883cff596d87d8935842f9db880ef25 # v3.28.0"; }
m_uppercase_sha() { add_step "actions/cache@CAA296126883CFF596D87D8935842F9DB880EF25 # v5.1.0"; }
m_composite_action_tag() {
    mkdir -p .github/actions/setup
    printf 'runs:\n  using: composite\n  steps:\n    - uses: actions/cache@v5\n' >.github/actions/setup/action.yml
}
m_unrelated_file() { printf 'uses: actions/cache@v5\n' >notes.md; }
m_deep_indent() { printf '        - uses: actions/cache@v5\n' >>.github/workflows/base.yaml; }

check 0 "すべてSHA固定" m_none
check 1 "タグ参照" m_tag
check 1 "タグ参照(コメント付きでも不可)" m_major_tag_with_comment
check 1 "ブランチ参照" m_branch
check 1 "短縮SHA" m_short_sha
check 1 "SHA固定だがバージョンのコメントが無い" m_no_comment
check 1 "コメント記号だけで中身が無い" m_empty_comment
check 1 "docker://参照" m_docker
check 1 "composite action 内のタグ参照" m_composite_action_tag
check 1 "深いインデントのタグ参照" m_deep_indent
check 0 "\$/ で呼ぶ同じリポジトリのワークフロー" m_self_workflow
check 1 "./ で呼ぶ同じリポジトリのワークフロー" m_workspace_workflow
check 0 "\$/ で呼ぶ共通の手順" m_self_action
check 1 "./ で呼ぶ共通の手順" m_workspace_action
check 0 "サブディレクトリを持つアクション" m_subdir_action
check 0 "大文字のSHA" m_uppercase_sha
check 0 "検査対象外のファイルのタグ参照" m_unrelated_file

check_summary "actions/cache@v5" "違反した参照がSummaryに出る" m_tag
check_summary "base.yaml:9" "違反した箇所のファイルと行番号がSummaryに出る" m_tag

# 使い方: append_step <printf の書式>   base.yaml の9行目から、手順を1つ書き足す
# shellcheck disable=SC2059 # 改行を書式で書くため
append_step() { printf "$1" >>.github/workflows/base.yaml; }
m_quoted_key() { append_step '      - "uses": actions/cache@v5\n'; }
m_single_quoted_key() { append_step "      - 'uses': actions/cache@v5\n"; }
m_flow_mapping() { append_step '      - {uses: actions/cache@v5}\n'; }
m_flow_mapping_second_key() { append_step '      - {name: Cache, "uses":actions/cache@v5}\n'; }
m_flow_mapping_split_key() { append_step '      - {uses\n        : actions/cache@v5}\n'; }
m_flow_after_allowed() { append_step '      - {\n        uses: $/.github/actions/setup}, {uses: actions/cache@v5}\n'; }
m_space_before_colon() { append_step '      - uses : actions/cache@v5\n'; }
m_value_on_next_line() { append_step '      - uses:\n          actions/cache@v5\n'; }
m_explicit_key() { append_step '      - ? uses\n        : actions/cache@v5\n'; }
m_escaped_key() { append_step '      - "\\x75ses": actions/cache@v5\n'; }
m_continued_key() { append_step '      - {"us\\\n        es": actions/cache@v5}\n'; }
m_alias_key() { append_step '      - env: {K: &a uses}\n        *a : actions/cache@v5\n'; }
m_after_multiline_string() { append_step '      - {name: "Cache\n          # 1", uses: actions/cache@v5}\n'; }
m_after_allowed_in_string() { append_step '      - {name: "Cache\n        uses: $/.github/actions/setup # ", uses: actions/cache@v5}\n'; }
m_after_pinned_in_string() { append_step "      - {name: 'Cache\n        uses: actions/cache@$SHA_A # v5', \"\\\\x75ses\": actions/cache@v5}\n"; }
m_wide_space_before_hash() { append_step '      - {name: Cache,\n　#1, uses: actions/cache@v5}\n'; }
m_wide_space_comment() { add_step "actions/cache@$SHA_A # 　"; }
m_carriage_return() { append_step '      # note\r      - uses: actions/cache@v5\n'; }
m_pinned_flow() { append_step "      - {uses: actions/cache@$SHA_A} # v5.1.0\n"; }
m_parent_path() { add_step '$/.github/actions/../../tools/setup'; }
m_invalid_utf8() { append_step '      # \377\n'; }
m_non_ascii_name() { printf 'jobs:\n  a:\n    steps:\n      - uses: actions/cache@v5\n' >.github/workflows/追加.yaml; }
m_top_level_action() {
    mkdir -p .github/actions
    printf 'runs:\n  using: composite\n  steps:\n    - uses: actions/cache@v5\n' >.github/actions/action.yml
}
m_japanese_line() { append_step '      - {name: 準備, uses: actions/cache@v5}\n'; }
m_crlf() { sed 's/$/\r/' .github/workflows/base.yaml >"$WORK/crlf" && cp "$WORK/crlf" .github/workflows/base.yaml; }
m_word_in_text() { append_step '      - name: Job uses the cache\n        run: echo "reuses: 1"\n      # uses: actions/cache@v5\n'; }
m_no_target() { rm .github/workflows/base.yaml; }

check 1 "二重引用符で囲んだキー" m_quoted_key
check 1 "一重引用符で囲んだキー" m_single_quoted_key
check 1 "波括弧の中のキー" m_flow_mapping
check 1 "波括弧の中の2つ目のキー" m_flow_mapping_second_key
check 1 "波括弧の中で、コロンを次の行に書いたキー" m_flow_mapping_split_key
check 1 "許可する参照と同じ行に続けて書いたタグ参照" m_flow_after_allowed
check 1 "コロンの前に空白を置いたキー" m_space_before_colon
check 1 "参照を次の行に書く形" m_value_on_next_line
check 1 "? で始めるキー" m_explicit_key
check 1 "文字を番号で書いたキー" m_escaped_key
check 1 "行末の \\ で次の行に続けたキー" m_continued_key
check 1 "エイリアスで書いたキー" m_alias_key
check 1 "次の行に続く文字列の中の # のあとのキー" m_after_multiline_string
check 1 "次の行に続く文字列の中に書いた \$/ の参照のあとのキー" m_after_allowed_in_string
check 1 "次の行に続く文字列の中に書いたSHA固定の参照のあとのキー" m_after_pinned_in_string
check 1 "全角の空白と # のあとのキー" m_wide_space_before_hash
check 1 "コメントが全角の空白だけ" m_wide_space_comment
check 1 "復帰だけの改行のあとのタグ参照" m_carriage_return
check 1 "SHA固定でも、波括弧の中に書いた参照" m_pinned_flow
check 1 "\$/ の参照の途中で上のフォルダへ移る形" m_parent_path
check 1 "UTF-8 として読めないファイル" m_invalid_utf8
check 1 "名前が日本語のファイルのタグ参照" m_non_ascii_name
check 1 ".github/actions/ の直下の action.yml のタグ参照" m_top_level_action
check 1 "検査対象のファイルが1つも無い" m_no_target
check 0 "CRLF の改行" m_crlf
check 0 "キーではない uses の語と、注釈の中の参照" m_word_in_text

check_summary "base.yaml:9" "引用符で囲んだキーの行番号がSummaryに出る" m_quoted_key
check_summary "base.yaml:9" "波括弧の中のキーの行番号がSummaryに出る" m_flow_mapping
check_summary "base.yaml:9" "コロンの前に空白を置いたキーの行番号がSummaryに出る" m_space_before_colon
check_summary "base.yaml:9" "参照を次の行に書く形の行番号がSummaryに出る" m_value_on_next_line
check_summary "base.yaml:9: LF と CRLF のほかの改行の文字があります" "復帰だけの改行の説明が、文字化けせずにSummaryに出る" m_carriage_return
check_summary "{name: 準備, uses:" "日本語を含む行が、文字化けせずにSummaryに出る" m_japanese_line
check_summary "workflows/追加.yaml:4" "日本語のファイルの名前が、文字化けせずにSummaryに出る" m_non_ascii_name

mkdir -p "$WORK/outside" && cd "$WORK/outside" || exit 1
out=$(GIT_CEILING_DIRECTORIES="$WORK" GITHUB_STEP_SUMMARY=/dev/null bash "$SCRIPT" 2>&1)
expect_eq "git が一覧を返せないときは失敗する" "$?" 1
expect_eq "git が一覧を返せないときは、調べられなかったことを表示する" "$(grep -c '調べられませんでした' <<<"$out")" 1

finish_tests
