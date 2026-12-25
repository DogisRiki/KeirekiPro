#!/usr/bin/env bash
# =====================================================================
# 棚卸し: 使っている版とサポート期限の表(audit-inventory CI から使う)
#
# 対象の一覧は .github/audit/inventory-targets.json に書く。対象ごとに、
# リポジトリのファイルに書かれた版(宣言)を読み、1対象1行の表にする。
# 表は台帳のIssueの本文に書き、することがあるときだけ、コメントで所有者に知らせる。
#
# 使い方: collect-inventory.sh <targets.json のパス>
#   環境変数 GH_TOKEN GITHUB_REPOSITORY GITHUB_REPOSITORY_OWNER GITHUB_SERVER_URL
#   GITHUB_RUN_ID(必須)、ENDOFLIFE_BASE PYPI_BASE DOCKERHUB_BASE NOW_EPOCH(任意。テスト用)
#   宣言のファイルは、このスクリプトの置き場所の2つ上(リポジトリのルート)から読む。
#   表を組み立て、棚卸しの台帳のIssue(タイトル「棚卸し台帳: 版とサポート期限」、
#   ラベル audit)の本文を書き換える。台帳が無ければ作る。台帳への書き込みは
#   lib-ledger-issue.sh の関数だけで行う(台帳の作成・本文の書き換え・コメント・
#   担当者の割り当てに限る)。
#
# 終了コード:
#   0 = 台帳に書けた(取得できなかった欄や、することがあっても 0)
#   2 = 書けなかった(引数・環境変数の不足、設定ファイルの形の違反、表を
#       組み立てられない、台帳のIssueを探せない・作れない・読めない・書けない)
#   1 は使わない
#
# することがあると判定するもの(inv_find_actions と inv_main):
#   - サポートが終わった系列と、_INV_NOTICE_MONTHS か月以内に終わる系列。3か月なのは、
#     判定が月1回で、1回失敗しても期限の前に2回は知らせるため
#   - リポジトリのファイルから版を読めなかった場所
#   - 前の回から続けて取得できなかった欄。外部のサービスの一時的な不調では知らせない
#   - 前の半年ごとの見直しから _INV_REVIEW_MONTHS か月たったこと。見直しの日は、台帳の
#     Issue のコメントのうち、リポジトリに書き込める人が _INV_REVIEW_MARK で始めて
#     書いたものから読む。1件も無ければ、台帳のIssueを作った日から数える
#   どれも無い回は、本文を書き換えるだけでコメントしない。GitHub は担当者に、
#   メンションの無いコメントも知らせるためである。
#
# 本文の最後の行は、取得できなかった欄の名前を JSON の配列で持つ HTML のコメントで、
# 次の回が読む。画面には出ない。
#
# 表の形:
#   | 対象 | 使っている版(書いてある場所) | 最新のリリース | 使っている系列のサポート期限 | 期限切れ | 最新の系列 |
#   「使っている版」の欄は、宣言から読んだ版を、最初に現れた順に <br> で並べる。
#   同じ版が複数の場所にあれば「版(最初の場所 ほかNか所)」とまとめる。
#   読めなかった場所は「読み取れず(ファイル)」と出す。
#   設定ファイルの support が null の対象(サポート期限の公表が無い対象)は、
#   期限・期限切れ・最新の系列の3列を「公表なし」にする。
#
# 表の行の材料(記録):
#   inv_read_target が宣言を読んで {name, used, support_published} を作る。
#   最新のリリース(latest)とサポート期限の3列(support)は、外部の取得元に
#   問い合わせる inv_collect_external が作り、記録に足してから inv_table_row に渡す。
#     latest    文字列、または文字列の配列(<br> で並べる)
#     support   {deadline, eol, latest_cycle}。各値は文字列または文字列の配列。
#               support_published が false の対象では使わない
#     failures  取得できなかった欄の理由(文字列の配列)。表の下に並べる
#   inv_table_row は値の中身を解釈しない。表に入れる前に `|` と改行(CR・LF)を
#   取り除くだけにする。表の崩れと、コメントへの任意の Markdown の差し込みを
#   防ぐため(外部の応答も、リポジトリのファイルから読んだ値も同じ扱い)。
#
# 宣言の正規表現(設定ファイルの pattern):
#   jq の正規表現(Oniguruma)で書き、名前付きグループ version を1つ持たせる。
#   ファイル全体に対して一致を全て取り、version の位置から行番号を数える。
#   jq の正規表現では `^` はテキストの先頭にしか一致しないため、行の先頭に
#   合わせるときは `(?m)^` と書く。複数行にまたがる正規表現も書ける
#   (例: tflint の AWS 用ルールセットは plugin "aws" のブロックの中の version)。
#   ファイルが無い・一致が0件・正規表現の誤り・version が空のときは、その場所を
#   読めなかった場所として残す。正規表現の書き誤りで止めず、表の欄で見せる。
#
# 系列(設定ファイルの support.cycle_pattern):
#   使っている版から、サポート期限を問い合わせる系列を取り出す正規表現。
#   名前付きグループ cycle を1つ持たせる(例: 24-bookworm-slim → 24、1.16.4 → 1.16)。
#   support.newest_in_cycle が true の対象では、取り出した値を系列の頭として扱い、
#   endoflife.date の系列の一覧から、その頭で始まる系列のうち最も新しいもの
#   (sort -V で最大)の期限を出す(例: 8 → 8.1)。主な版だけを宣言し、細かい版を
#   提供元が自動で上げる対象(ElastiCache Serverless の major_engine_version)に使う。
#   本番で動くのはその主な版の最新の細かい版で、所有者が主な版を上げる作業が要る
#   のはその系列の期限が来たときのため。
#
# 外部の取得元(設定ファイルの latest.type と support.type):
#   github-release  gh api repos/{repo}/releases/latest の tag_name
#   pypi            GET {PYPI_BASE}/{package}/json の info.version
#   npm             GET {NPM_BASE}/{package}/latest の version(package の / は %2f にする)
#   dockerhub-tags  GET {DOCKERHUB_BASE}/namespaces/{ns}/repositories/{repo}/tags
#                   ?page_size=100&ordering=last_updated の results[].name のうち、
#                   tag_pattern に一致するものの版として最大のもの(sort -V)
#   endoflife       GET {ENDOFLIFE_BASE}/products/{product}/releases/{系列}(使っている
#                   系列ごと)と /releases/latest(最新の系列。latest.type が endoflife
#                   なら、その latest.name を最新のリリースにもする)。support.newest_in_cycle
#                   が true の対象は、先に GET {ENDOFLIFE_BASE}/products/{product}(系列の
#                   一覧。対象ごとに1回)の result.releases[].name から系列を選ぶ
#   既定の接続先: ENDOFLIFE_BASE=https://endoflife.date/api/v1、
#   PYPI_BASE=https://pypi.org/pypi、NPM_BASE=https://registry.npmjs.org、
#   DOCKERHUB_BASE=https://hub.docker.com/v2
#   (テストで差し替える)。GitHub 以外は curl -sS --max-time 20 の GET だけで、
#   認証ヘッダを付けない。送るのは URL の中の製品名・パッケージ名だけ。
#   eolFrom が null は「未定」、isEol は「はい」「いいえ」と書き、isLts が false の
#   最新の系列には「(LTS ではない)」を添える。値は公表されているまま出す。
#   200 以外・タイムアウト・JSON として読めない・期待のキーが無いときは、その欄を
#   「取得できず」にし、理由を表の下に書いて、他の欄と対象の取得を続ける。
#
# 関数と戻り値(source して使う。シェルの設定と trap を変えない。
# 直接実行したときだけ inv_main を動かす):
#   inv_validate_targets <targets.json>
#     設定ファイルの形を確かめる。0 = 正しい / 1 = 読めない・形が違う
#   inv_read_target <repo_root> <target_json>
#     対象の宣言を読み、記録 {name, used, support_published} を JSON で出す。
#     used は [{file, line, version}]。読めなかった場所は line と version が null
#     0 = 出した / 1 = 対象の JSON を扱えなかった
#   inv_cycle_of <cycle_pattern> <version>
#     系列を出す。0 = 出した / 1 = 取り出せない・正規表現の誤り
#   inv_table_header
#     表の見出しの2行を出す
#   inv_table_row <record_json>
#     記録から表の1行を出す。0 = 出した / 1 = latest が無い、公表がある対象で
#     support の3列がそろっていない、記録が JSON として読めない
#   inv_collect_external <record_json> <target_json>
#     外部の取得元に問い合わせ、記録に latest・support・failures を足して出す。
#     取得の失敗では失敗にしない。0 = 出した / 1 = 記録か対象の JSON を扱えなかった
#   inv_build_table <repo_root> <targets.json> [記録のファイル]
#     記録のファイルを渡すと、対象ごとの記録を1行ずつ書き足す。
#     全ての対象の表を出し、取得できなかった欄があれば、空行に続けて
#     「取得できなかった欄の理由:」と1件1行の箇条書きを出す。
#     0 = 出した / 1 = 設定ファイルや記録を扱えなかった
#   inv_add_months <YYYY-MM-DD> <月の数>
#     月を足した日付を出す。日はそのまま残すので、2月30日のような無い日になることがある。
#     文字列として大小を比べるためだけに使う
#   inv_find_actions <記録のファイル> <前の回に取得できなかった欄(JSON の配列)> <今日> <期限の境>
#     することがあるものを1件1行で出す。0 = 出した(0件のときは何も出さない)/
#     1 = 記録を扱えなかった
#   inv_main <targets.json>
#     台帳のIssueに書く。戻り値は上の終了コードと同じ(0 / 2)
#
# テスト: .github/scripts/tests/test-collect-inventory.sh
# =====================================================================

# 設定ファイル inventory-targets.json の形。
# jq の and は左が偽なら右を評価しないため、型を先に確かめてから中を見る。
_INV_JQ_VALIDATE='
def nonempty_str: type == "string" and length > 0;
(.targets | type == "array" and length > 0)
and all(.targets[];
    type == "object"
    and (.name | nonempty_str)
    and (.declarations | type == "array" and length > 0
        and all(.[];
            type == "object"
            and (.files | type == "array" and length > 0 and all(.[]; nonempty_str))
            and (.pattern | nonempty_str)))
    and (.latest | type == "object"
        and ((.type == "github-release" and (.repo | nonempty_str))
            or (.type == "pypi" and (.package | nonempty_str))
            or (.type == "npm" and (.package | nonempty_str))
            or (.type == "dockerhub-tags" and (.repository | nonempty_str) and (.tag_pattern | nonempty_str))
            or (.type == "endoflife" and (.product | nonempty_str))))
    and has("support")
    and (.support == null
        or (.support | type == "object" and .type == "endoflife"
            and (.product | nonempty_str) and (.cycle_pattern | nonempty_str)
            and ((has("newest_in_cycle") | not) or (.newest_in_cycle | type == "boolean")))))
'

# 1つのファイルから version を全て取り出す。行番号は version の開始位置より前の
# 改行の数 + 1(match の offset と文字列の切り出しは、どちらも文字単位)。
# $text $p $f は jq の変数(シェルでは展開しない)。
# shellcheck disable=SC2016
_INV_JQ_MATCH='
[ $text | match($p; "g") | .captures[]
  | select(.name == "version" and .string != null and .string != "")
  | {file: $f,
     line: (($text[0:.offset] | explode | map(select(. == 10)) | length) + 1),
     version: .string} ]
'

# $r(記録)と $e $i は jq の変数(シェルでは展開しない)。
# shellcheck disable=SC2016
_INV_JQ_ROW='
def inv_clean: tostring | gsub("[|\r\n]"; "");
def inv_cell: if type == "array" then map(inv_clean) | join("<br>") else inv_clean end;
def inv_used_lines:
    ( [ .[] | select(.version != null) ]
      | reduce .[] as $e ([];
            (map(.version) | index($e.version)) as $i
            | if $i == null then . + [{version: $e.version, places: [$e]}]
              else .[$i].places += [$e] end)
      | map("\(.version | inv_clean)(\(.places[0].file | inv_clean):\(.places[0].line)"
            + (if (.places | length) > 1 then " ほか\((.places | length) - 1)か所" else "" end)
            + ")") )
    + [ .[] | select(.version == null) | "読み取れず(\(.file | inv_clean))" ];
$r
| if .latest == null then error("記録に latest がありません") else . end
| if .support_published != false
     and ((.support | type) != "object"
          or .support.deadline == null or .support.eol == null or .support.latest_cycle == null)
  then error("記録に support の3列がそろっていません") else . end
| [ (.name | inv_clean),
    (.used | inv_used_lines | join("<br>")),
    (.latest | inv_cell) ]
  + (if .support_published == false then ["公表なし", "公表なし", "公表なし"]
     else [ (.support.deadline | inv_cell), (.support.eol | inv_cell), (.support.latest_cycle | inv_cell) ] end)
| "| " + join(" | ") + " |"
'

inv_validate_targets() {
    local file="${1:-}"
    if [ -z "$file" ] || [ ! -f "$file" ]; then
        echo "::error::設定ファイルがありません: ${file}" >&2
        return 1
    fi
    if ! jq -e "$_INV_JQ_VALIDATE" "$file" >/dev/null 2>&1; then
        echo "::error::設定ファイルの形が想定と違います: ${file}" >&2
        return 1
    fi
    return 0
}

inv_read_target() {
    local root="$1" target="$2" items item file pattern found used="[]"
    items=$(jq -c '.declarations[] | .pattern as $p | .files[] | {file: ., pattern: $p}' <<<"$target") || return 1
    while IFS= read -r item; do
        [ -n "$item" ] || continue
        file=$(jq -r '.file' <<<"$item") || return 1
        pattern=$(jq -r '.pattern' <<<"$item") || return 1
        found="[]"
        if [ -f "${root}/${file}" ]; then
            if ! found=$(jq -n -c --rawfile text "${root}/${file}" --arg p "$pattern" --arg f "$file" \
                "$_INV_JQ_MATCH" 2>/dev/null); then
                echo "::warning::宣言の正規表現を使えませんでした: ${file}" >&2
                found="[]"
            fi
        fi
        if [ "$found" = "[]" ]; then
            found=$(jq -n -c --arg f "$file" '[{file: $f, line: null, version: null}]') || return 1
        fi
        used=$(jq -c --argjson add "$found" '. + $add' <<<"$used") || return 1
    done <<<"$items"
    jq -n -c --argjson t "$target" --argjson used "$used" \
        '{name: $t.name, used: $used, support_published: ($t.support != null)}' || return 1
}

inv_cycle_of() {
    local cycle
    cycle=$(jq -n -r --arg p "$1" --arg v "$2" \
        '[$v | match($p) | .captures[] | select(.name == "cycle" and .string != null and .string != "") | .string] | first // empty' \
        2>/dev/null) || return 1
    [ -n "$cycle" ] || return 1
    printf '%s\n' "$cycle"
}

inv_table_header() {
    printf '%s\n' '| 対象 | 使っている版(書いてある場所) | 最新のリリース | 使っている系列のサポート期限 | 期限切れ | 最新の系列 |'
    printf '%s\n' '|---|---|---|---|---|---|'
}

inv_table_row() {
    jq -n -r --argjson r "$1" "$_INV_JQ_ROW" || return 1
}

# 既定の接続先(環境変数 ENDOFLIFE_BASE / PYPI_BASE / NPM_BASE / DOCKERHUB_BASE で差し替える)
_INV_ENDOFLIFE_DEFAULT='https://endoflife.date/api/v1'
_INV_PYPI_DEFAULT='https://pypi.org/pypi'
_INV_NPM_DEFAULT='https://registry.npmjs.org'
_INV_DOCKERHUB_DEFAULT='https://hub.docker.com/v2'

# _inv_json_array <文字列...>  文字列を JSON の配列にする(0個なら [])
_inv_json_array() {
    jq -n -c '$ARGS.positional' --args "$@"
}

# _inv_is_json <文字列>  JSON として読めて、値が1つ以上あれば 0
_inv_is_json() {
    jq -n -e '[inputs] | length > 0' >/dev/null 2>&1 <<<"$1"
}

# _inv_fetch <url>
# GET して、状態コード 200 で JSON として読める本文を出す。認証ヘッダは付けない。
# 0 = 本文を出した / 1 = 失敗(標準出力に理由を出す)
_inv_fetch() {
    local url="$1" out rc=0 code
    out=$(curl -sS --max-time 20 -w '\nHTTP_CODE:%{http_code}' "$url" 2>/dev/null) || rc=$?
    if [ "$rc" -ne 0 ]; then
        printf '接続できない、またはタイムアウト(curl の終了コード %s)' "$rc"
        return 1
    fi
    code="${out##*HTTP_CODE:}"
    case "$code" in
    200) ;;
    '' | *[!0-9]*)
        printf '応答の状態コードを読めない'
        return 1
        ;;
    *)
        printf 'HTTP %s' "$code"
        return 1
        ;;
    esac
    out="${out%$'\n'HTTP_CODE:*}"
    if ! _inv_is_json "$out"; then
        printf '形式が想定と違う(JSON として読めない)'
        return 1
    fi
    printf '%s' "$out"
}

# _inv_pick <json> <jq のパス>
# パスの値が空でない文字列なら出す。0 = 出した / 1 = 無い(標準出力に理由を出す)
_inv_pick() {
    local v
    if v=$(jq -r -e "[$2 | select(type == \"string\" and length > 0)] | first // empty" <<<"$1" 2>/dev/null) \
        && [ -n "$v" ]; then
        printf '%s' "$v"
        return 0
    fi
    printf '形式が想定と違う(%s が無い)' "$2"
    return 1
}

# _inv_github_release <owner/repo>  最新のリリースの tag_name を出す
# GitHub だけは gh api を使う(認証は gh が GH_TOKEN で行う。curl には渡さない)
_inv_github_release() {
    local repo="$1" out rc=0 err errfile
    errfile=$(mktemp) || {
        printf '一時ファイルを作れない'
        return 1
    }
    out=$(gh api "repos/${repo}/releases/latest" 2>"$errfile") || rc=$?
    err=$(grep -oE 'HTTP [0-9]+' "$errfile" | tail -n 1 || true)
    rm -f "$errfile"
    if [ "$rc" -ne 0 ]; then
        printf '%s' "${err:-gh api の失敗(終了コード ${rc})}"
        return 1
    fi
    if ! _inv_is_json "$out"; then
        printf '形式が想定と違う(JSON として読めない)'
        return 1
    fi
    _inv_pick "$out" '.tag_name'
}

# _inv_pypi_latest <パッケージ>  PyPI の info.version を出す
_inv_pypi_latest() {
    local body
    body=$(_inv_fetch "${PYPI_BASE:-$_INV_PYPI_DEFAULT}/$1/json") || {
        printf '%s' "$body"
        return 1
    }
    _inv_pick "$body" '.info.version'
}

# _inv_npm_latest <パッケージ>  npm の registry の latest の version を出す。
# スコープ付きの名前(@scope/name)の / は %2f にして URL に入れる
_inv_npm_latest() {
    local body
    body=$(_inv_fetch "${NPM_BASE:-$_INV_NPM_DEFAULT}/${1//\//%2f}/latest") || {
        printf '%s' "$body"
        return 1
    }
    _inv_pick "$body" '.version'
}

# _inv_dockerhub_latest <namespace/repository> <tag_pattern>
# 最終更新の新しい順の100件のタグから、tag_pattern に一致するものを版として比べ、
# 最大のものを出す(sort -V)。別名(2026.08.4)や -arm64 付きは tag_pattern で除く
_inv_dockerhub_latest() {
    local repository="$1" pattern="$2" base body tags top
    base="${DOCKERHUB_BASE:-$_INV_DOCKERHUB_DEFAULT}"
    if ! jq -n --arg p "$pattern" '"" | test($p)' >/dev/null 2>&1; then
        printf 'tag_pattern の正規表現を使えない'
        return 1
    fi
    body=$(_inv_fetch "${base}/namespaces/${repository%%/*}/repositories/${repository#*/}/tags?page_size=100&ordering=last_updated") || {
        printf '%s' "$body"
        return 1
    }
    if ! tags=$(jq -r --arg p "$pattern" \
        '.results | if type == "array" then .[] | .name? | strings | select(test($p)) else error("results") end' \
        <<<"$body" 2>/dev/null); then
        printf '形式が想定と違う(.results[].name が無い)'
        return 1
    fi
    top=$(printf '%s\n' "$tags" | sed '/^$/d' | sort -V | tail -n 1)
    if [ -z "$top" ]; then
        printf 'tag_pattern に一致するタグが無い'
        return 1
    fi
    printf '%s' "$top"
}

# _inv_eol_url <product> <系列 または latest>
_inv_eol_url() {
    printf '%s/products/%s/releases/%s' "${ENDOFLIFE_BASE:-$_INV_ENDOFLIFE_DEFAULT}" "$1" "$2"
}

# _inv_eol_product_url <product>  系列の一覧の URL
_inv_eol_product_url() {
    printf '%s/products/%s' "${ENDOFLIFE_BASE:-$_INV_ENDOFLIFE_DEFAULT}" "$1"
}

# _inv_eol_newest_in <本文> <系列の頭>
# 系列の一覧の応答から、名前が「頭」と同じか「頭.」で始まる系列のうち、最も新しい
# もの(sort -V で最大)を出す。0 = 出した / 1 = 一覧の形が違う・当てはまる系列が
# 無い(理由を出す)
_inv_eol_newest_in() {
    local names top
    if ! names=$(jq -r -e '.result.releases | select(type == "array")
            | [.[] | .name | select(type == "string") | gsub("[\r\n]"; "")] | .[]' \
        <<<"$1" 2>/dev/null); then
        printf '形式が想定と違う(.result.releases が無い)'
        return 1
    fi
    top=$(printf '%s\n' "$names" | awk -v p="$2" '$0 == p || index($0, p ".") == 1' \
        | sort -V | tail -n 1)
    if [ -z "$top" ]; then
        printf '系列の一覧に %s で始まる系列が無い' "$2"
        return 1
    fi
    printf '%s' "$top"
}

# _inv_eol_cycle_values <本文>
# 系列の応答から、期限(eolFrom。null は「未定」)と期限切れ(isEol を「はい」
# 「いいえ」)を1行ずつ出す。0 = 出した / 1 = キーが無い(理由を出す)
_inv_eol_cycle_values() {
    local v
    if v=$(jq -r -e '.result | select(type == "object")
            | select((.isEol | type) == "boolean"
                and has("eolFrom")
                and (.eolFrom == null
                    or (.eolFrom | type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))))
            | (.eolFrom // "未定"), (if .isEol then "はい" else "いいえ" end)' \
        <<<"$1" 2>/dev/null); then
        printf '%s' "$v"
        return 0
    fi
    printf '形式が想定と違う(.result.isEol または .result.eolFrom が無い)'
    return 1
}

# _inv_eol_latest_cycle <本文>
# 最新の系列の名前を出す。isLts が false なら「(LTS ではない)」を添える
_inv_eol_latest_cycle() {
    local v
    if v=$(jq -r -e '.result | select(type == "object")
            | select((.name | type) == "string" and (.name | length) > 0 and (.isLts | type) == "boolean")
            | (.name | gsub("[\r\n]"; "")) + (if .isLts then "" else "(LTS ではない)" end)' \
        <<<"$1" 2>/dev/null); then
        printf '%s' "$v"
        return 0
    fi
    printf '形式が想定と違う(.result.name または .result.isLts が無い)'
    return 1
}

# inv_collect_external <record_json> <target_json>
# 記録に、最新のリリース(latest)、サポート期限の3列(support)、取得できなかった
# 欄の理由(failures)を足して出す。取得の失敗は、その欄を「取得できず」にして
# 理由を failures に足し、他の欄の取得を続ける。
#   support の deadline と eol は「系列: 値」の配列で、使っている版から作った
#   系列ごとに1つ(系列を取り出せない版は「版: 取得できず」)。latest_cycle は文字列。
#   support が null の対象は support を null にし、endoflife.date に問い合わせない。
# 0 = 出した / 1 = 記録または対象の JSON を扱えなかった
inv_collect_external() {
    local record="$1" target="$2" name ltype latest lrc=0 v c body reason vals
    local sproduct cpattern lcycle="" support="null" versions
    local lp_product="" lp_body="" lp_rc=0
    local newest="false" pl_loaded=0 pl_body="" pl_rc=0 picked
    local -a failures=() deadlines=() eols=()
    local -A seen=()
    name=$(jq -r '.name' <<<"$record") || return 1
    ltype=$(jq -r '.latest.type' <<<"$target") || return 1

    case "$ltype" in
    github-release)
        latest=$(_inv_github_release "$(jq -r '.latest.repo' <<<"$target")") || lrc=1
        ;;
    pypi)
        latest=$(_inv_pypi_latest "$(jq -r '.latest.package' <<<"$target")") || lrc=1
        ;;
    npm)
        latest=$(_inv_npm_latest "$(jq -r '.latest.package' <<<"$target")") || lrc=1
        ;;
    dockerhub-tags)
        latest=$(_inv_dockerhub_latest "$(jq -r '.latest.repository' <<<"$target")" \
            "$(jq -r '.latest.tag_pattern' <<<"$target")") || lrc=1
        ;;
    endoflife)
        # 応答はサポート期限の最新の系列でも使う
        lp_product=$(jq -r '.latest.product' <<<"$target")
        lp_body=$(_inv_fetch "$(_inv_eol_url "$lp_product" latest)") || lp_rc=1
        if [ "$lp_rc" -eq 0 ]; then
            latest=$(_inv_pick "$lp_body" '.result.latest.name') || lrc=1
        else
            latest="$lp_body"
            lrc=1
        fi
        ;;
    *)
        latest="取得元の種類が不明(${ltype})"
        lrc=1
        ;;
    esac
    if [ "$lrc" -ne 0 ]; then
        failures+=("${name} の最新のリリース: ${latest}")
        latest="取得できず"
    fi

    if [ "$(jq -r '.support != null' <<<"$target")" = "true" ]; then
        sproduct=$(jq -r '.support.product' <<<"$target")
        cpattern=$(jq -r '.support.cycle_pattern' <<<"$target")
        newest=$(jq -r '.support.newest_in_cycle == true' <<<"$target") || return 1
        versions=$(jq -r '[.used[] | select(.version != null) | .version | gsub("[\r\n]"; "")]
            | reduce .[] as $v ([]; if any(.[]; . == $v) then . else . + [$v] end) | .[]' <<<"$record") || return 1
        while IFS= read -r v; do
            [ -n "$v" ] || continue
            if ! c=$(inv_cycle_of "$cpattern" "$v"); then
                deadlines+=("${v}: 取得できず")
                eols+=("${v}: 取得できず")
                failures+=("${name} のサポート期限と期限切れ: 版 ${v} から系列を取り出せない")
                continue
            fi
            # 系列の頭から、その頭で始まる最も新しい系列を選ぶ(一覧は対象ごとに1回だけ取る)
            if [ "$newest" = "true" ]; then
                if [ "$pl_loaded" -eq 0 ]; then
                    pl_loaded=1
                    pl_body=$(_inv_fetch "$(_inv_eol_product_url "$sproduct")") || pl_rc=1
                fi
                if [ "$pl_rc" -ne 0 ]; then
                    reason="系列の一覧: ${pl_body}"
                elif ! picked=$(_inv_eol_newest_in "$pl_body" "$c"); then
                    reason="系列の一覧: ${picked}"
                else
                    reason=""
                fi
                if [ -n "$reason" ]; then
                    [ -z "${seen[$c]:-}" ] || continue
                    seen[$c]=1
                    deadlines+=("${c}: 取得できず")
                    eols+=("${c}: 取得できず")
                    failures+=("${name} の ${c} 系列のサポート期限と期限切れ: ${reason}")
                    continue
                fi
                c="$picked"
            fi
            [ -z "${seen[$c]:-}" ] || continue
            seen[$c]=1
            if ! body=$(_inv_fetch "$(_inv_eol_url "$sproduct" "$c")"); then
                reason="$body"
            elif ! vals=$(_inv_eol_cycle_values "$body"); then
                reason="$vals"
            else
                deadlines+=("${c}: $(sed -n 1p <<<"$vals")")
                eols+=("${c}: $(sed -n 2p <<<"$vals")")
                continue
            fi
            deadlines+=("${c}: 取得できず")
            eols+=("${c}: 取得できず")
            failures+=("${name} の ${c} 系列のサポート期限と期限切れ: ${reason}")
        done <<<"$versions"
        if [ "${#deadlines[@]}" -eq 0 ]; then
            deadlines=("取得できず")
            eols=("取得できず")
            failures+=("${name} のサポート期限と期限切れ: 使っている版を読み取れないため、系列を決められない")
        fi

        if [ "$sproduct" != "$lp_product" ]; then
            lp_product="$sproduct"
            lp_rc=0
            lp_body=$(_inv_fetch "$(_inv_eol_url "$sproduct" latest)") || lp_rc=1
        fi
        if [ "$lp_rc" -ne 0 ]; then
            failures+=("${name} の最新の系列: ${lp_body}")
            lcycle="取得できず"
        elif ! lcycle=$(_inv_eol_latest_cycle "$lp_body"); then
            failures+=("${name} の最新の系列: ${lcycle}")
            lcycle="取得できず"
        fi
        support=$(jq -n -c --argjson d "$(_inv_json_array "${deadlines[@]}")" \
            --argjson e "$(_inv_json_array "${eols[@]}")" --arg l "$lcycle" \
            '{deadline: $d, eol: $e, latest_cycle: $l}') || return 1
    fi

    jq -c --arg latest "$latest" --argjson support "$support" \
        --argjson failures "$(_inv_json_array "${failures[@]}")" \
        '. + {latest: $latest, support: $support, failures: $failures}' <<<"$record" || return 1
}

# inv_build_table <repo_root> <targets.json> [記録のファイル]
# 全ての対象の表と、表の下の「取得できなかった欄の理由」を出す。理由が無ければ
# 表だけを出す。取得の失敗では止めない。
# 0 = 出した / 1 = 設定ファイルや記録を扱えなかった
inv_build_table() {
    local root="$1" file="$2" records="${3:-}" targets target record reasons="[]"
    targets=$(jq -c '.targets[]' "$file") || return 1
    inv_table_header
    while IFS= read -r target; do
        [ -n "$target" ] || continue
        record=$(inv_read_target "$root" "$target") || return 1
        record=$(inv_collect_external "$record" "$target") || return 1
        inv_table_row "$record" || return 1
        if [ -n "$records" ]; then
            printf '%s\n' "$record" >>"$records" || return 1
        fi
        reasons=$(jq -c --argjson r "$record" '. + $r.failures' <<<"$reasons") || return 1
    done <<<"$targets"
    jq -r 'if length > 0 then "", "取得できなかった欄の理由:", (.[] | "- " + gsub("[|\r\n]"; "")) else empty end' \
        <<<"$reasons" || return 1
}

_INV_LEDGER_TITLE='棚卸し台帳: 版とサポート期限'
_INV_LEDGER_LABEL='audit'
_INV_LEDGER_LEAD='月1回、audit-inventory.yaml がこの本文を最新の表に書き換え、することがあるときだけコメントで知らせる。人が編集しない。'
_INV_ASK_TEXT='/audit 棚卸し台帳の知らせを片付けて'
_INV_NOTICE_MONTHS=3
_INV_REVIEW_MONTHS=6
_INV_REVIEW_MARK='半年ごとの見直しを終えました'
_INV_STATE_PREFIX='<!-- 取得できなかった欄: '
_INV_STATE_SUFFIX=' -->'
_INV_WORK=""

# $prev $today $limit は jq の変数(シェルでは展開しない)。
# shellcheck disable=SC2016
_INV_JQ_ACTIONS='
def inv_clean: tostring | gsub("[|\r\n]"; "");
.[] as $r
| ($r.name | inv_clean) as $name
| ( $r.used[] | select(.version == null)
    | "\($name): \(.file | inv_clean) から版を読めませんでした" ),
  ( ($r.support // {deadline: [], eol: []}) as $s
    | range($s.deadline | length) as $i
    | ($s.eol[$i] | inv_clean | endswith(": はい")) as $ended
    | ($s.deadline[$i] | inv_clean | capture("^(?<cycle>.*): (?<date>[^:]*)$"))
    | (.date | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")) as $dated
    | if $ended or ($dated and .date < $today)
      then "\($name): \(.cycle) 系列のサポートは終わっています(期限 \(.date))"
      elif $dated and .date <= $limit
      then "\($name): \(.cycle) 系列のサポートが \(.date) に終わります"
      else empty end ),
  ( $r.failures[] | inv_clean
    | (split(": ")[0]) as $key
    | select($prev | index([$key]))
    | "前の回から続けて取得できません。\(.)" )
'

inv_add_months() {
    local y="${1:0:4}" m="${1:5:2}" d="${1:8:2}" total
    total=$((10#$y * 12 + 10#$m - 1 + $2))
    printf '%04d-%02d-%s\n' "$((total / 12))" "$((total % 12 + 1))" "$d"
}

inv_find_actions() {
    jq -s -r --argjson prev "$2" --arg today "$3" --arg limit "$4" "$_INV_JQ_ACTIONS" "$1" || return 1
}

# _inv_last_review <Issue の番号> <Issue の JSON>
# 最後の見直しの日を出す。0 = 出した / 1 = 読めなかった
_inv_last_review() {
    local comments day
    if ! comments=$(gh api --paginate "repos/${GITHUB_REPOSITORY}/issues/$1/comments?per_page=100" 2>/dev/null); then
        return 1
    fi
    day=$(jq -s -r --arg mark "$_INV_REVIEW_MARK" --argjson issue "$2" '
        ([ .[][]
           | select(.author_association | IN("OWNER", "MEMBER", "COLLABORATOR"))
           | select(.body | startswith($mark))
           | .created_at ] | max) // $issue.created_at
        | .[0:10]' <<<"$comments" 2>/dev/null) || return 1
    [[ "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || return 1
    printf '%s\n' "$day"
}

# inv_main <targets.json>
# 台帳に触る前に、引数・環境変数・設定ファイル・表を確かめる(足りないまま gh を呼ばない)。
inv_main() {
    local targets self_dir root v table number today issue prev failed last_review actions run_line verdict
    if [ "$#" -ne 1 ]; then
        echo "::error::引数は1個必要です: <targets.json のパス>" >&2
        return 2
    fi
    targets="$1"
    for v in GH_TOKEN GITHUB_REPOSITORY GITHUB_REPOSITORY_OWNER GITHUB_SERVER_URL GITHUB_RUN_ID; do
        if [ -z "${!v:-}" ]; then
            echo "::error::環境変数 ${v} が必要です" >&2
            return 2
        fi
    done
    if ! today=$(date -u -d "@${NOW_EPOCH:-$(date -u +%s)}" +%Y-%m-%d); then
        echo "::error::今日の日付を決められません" >&2
        return 2
    fi
    if ! self_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) \
        || ! root=$(cd "${self_dir}/../.." && pwd); then
        echo "::error::スクリプトの置き場所からリポジトリのルートを決められません" >&2
        return 2
    fi
    # shellcheck source=.github/scripts/lib-ledger-issue.sh
    if ! source "${self_dir}/lib-ledger-issue.sh"; then
        echo "::error::lib-ledger-issue.sh を読み込めません" >&2
        return 2
    fi
    inv_validate_targets "$targets" || return 2

    if ! _INV_WORK=$(mktemp -d) || [ -z "$_INV_WORK" ]; then
        echo "::error::一時ディレクトリを作れませんでした" >&2
        return 2
    fi
    if ! table=$(inv_build_table "$root" "$targets" "${_INV_WORK}/records.jsonl"); then
        echo "::error::表を組み立てられませんでした(設定ファイルか記録を扱えない)" >&2
        return 2
    fi

    if ! printf '%s\n' "$_INV_LEDGER_LEAD" >"${_INV_WORK}/initial.md" \
        || ! number=$(ledger_find_or_create "$_INV_LEDGER_TITLE" "${_INV_WORK}/initial.md" "$_INV_LEDGER_LABEL"); then
        echo "::error::棚卸しの台帳のIssueを探せない、または作れませんでした" >&2
        return 2
    fi
    if ! issue=$(gh api "repos/${GITHUB_REPOSITORY}/issues/${number}" 2>/dev/null) \
        || ! last_review=$(_inv_last_review "$number" "$issue"); then
        echo "::error::棚卸しの台帳のIssue #${number} を読めませんでした" >&2
        return 2
    fi

    # 記録が無いか読めない本文では、前の回に取得できなかった欄は無いものとする
    prev=$(jq -r '.body // ""' <<<"$issue" | tr -d '\r' \
        | awk -v p="$_INV_STATE_PREFIX" -v s="$_INV_STATE_SUFFIX" \
            'index($0, p) == 1 { v = substr($0, length(p) + 1); v = substr(v, 1, length(v) - length(s)) } END { print v }')
    prev=$(jq -c 'if type == "array" then map(strings) else [] end' <<<"$prev" 2>/dev/null) || prev="[]"
    [ -n "$prev" ] || prev="[]"

    if ! failed=$(jq -s -c '[.[].failures[] | gsub("[|\r\n]"; "") | split(": ")[0]] | unique' "${_INV_WORK}/records.jsonl") \
        || ! actions=$(inv_find_actions "${_INV_WORK}/records.jsonl" "$prev" "$today" \
            "$(inv_add_months "$today" "$_INV_NOTICE_MONTHS")"); then
        echo "::error::することがあるかを判定できませんでした" >&2
        return 2
    fi
    if [[ ! "$(inv_add_months "$last_review" "$_INV_REVIEW_MONTHS")" > "$today" ]]; then
        actions="${actions:+${actions}$'\n'}半年ごとの見直しの時期です(前の見直しは ${last_review})"
    fi
    if [ -n "$actions" ]; then
        actions="- ${actions//$'\n'/$'\n'- }"
        verdict=$(printf 'することがあります。\n\n%s' "$actions")
    else
        verdict='することはありません。'
    fi

    run_line="実行の記録: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
    # 1行目は説明にする(ledger_comment が1行目の頭にメンションを付けるため)。
    # 箇条書きの直後に続けて書くと箇条書きの一部になるため、段ごとに空行を挟む
    if ! {
        printf '%s\n\n' "$_INV_LEDGER_LEAD" "## ${today} の判定" "$verdict" "$table" "$run_line"
        printf '%s%s%s\n' "$_INV_STATE_PREFIX" "$failed" "$_INV_STATE_SUFFIX"
    } >"${_INV_WORK}/body.md" \
        || ! {
            # shellcheck disable=SC2016 # バッククォートは Markdown のコードの囲み
            printf '棚卸しで、することが見つかりました。Claude Code に次の文を送ってください。\n\n```text\n%s\n```\n\n' "$_INV_ASK_TEXT"
            printf '%s\n\n表は、この Issue の本文にあります。\n\n%s\n' "$actions" "$run_line"
        } >"${_INV_WORK}/comment.md"; then
        echo "::error::台帳に書く文を組み立てられませんでした" >&2
        return 2
    fi
    echo "--- 台帳の本文 ---"
    cat "${_INV_WORK}/body.md"
    echo "---"

    if ! ledger_replace_body "$number" "${_INV_WORK}/body.md"; then
        echo "::error::棚卸しの台帳のIssue #${number} に表を書けませんでした" >&2
        return 2
    fi
    if [ -z "$actions" ]; then
        echo "することが無いので、コメントしません。"
        return 0
    fi
    if ! ledger_comment "$number" "${_INV_WORK}/comment.md"; then
        echo "::error::棚卸しの台帳のIssue #${number} にコメントできませんでした" >&2
        return 2
    fi
    return 0
}

# 終了時の後始末。一時ディレクトリを消し、0 以外の終わり方を 2 にそろえる
# (set -u の未定義の変数など、想定外の終わり方でも 1 を使わないため)
_inv_on_exit() {
    local rc=$?
    rm -rf "${_INV_WORK:-}"
    if [ "$rc" -ne 0 ]; then
        exit 2
    fi
}

# 直接実行したときだけ動かす(テストは source して関数だけを使う)。
# set -e は使わない。取得の失敗は欄に閉じ込め、台帳に書けない失敗だけを
# inv_main が 2 で返すため。
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    set -uo pipefail
    trap _inv_on_exit EXIT
    inv_main "$@"
    exit $?
fi
