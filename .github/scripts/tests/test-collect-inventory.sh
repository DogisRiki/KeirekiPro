#!/usr/bin/env bash
# =====================================================================
# collect-inventory.sh の自動テスト(audit-inventory CI の自己テストから実行)
#
# 仮のリポジトリ(一時ディレクトリ)に宣言のファイルを置き、次を確かめる。
#   - 設定ファイルの形の確認(今のリポジトリの設定ファイルと、形の違う設定)
#   - 宣言の読み取り(版と行番号、1つの対象の複数の宣言、ファイルが無い、
#     一致しない、正規表現の誤り、複数行にまたがる正規表現)
#   - 表の行の組み立て(複数の宣言を1行にまとめる、同じ版の場所の「ほかNか所」、
#     「読み取れず」、サポート期限の公表が無い対象の「公表なし」、
#     表に入れる値からの `|` と改行の除去、良し悪しの記号を付けないこと)
#   - 版から系列を取り出す正規表現
#   - 外部の取得元(GitHub のリリース、endoflife.date、PyPI、npm、Docker Hub)からの
#     最新版とサポート期限の取得。curl と gh は PATH の先頭の偽物に置き換える
#     (応答の値の変換、複数の系列、タグの選び方、取得の失敗の「取得できず」と
#     表の下の理由、curl の呼び出しに認証ヘッダが無いこと)
#   - 実行の全体。スクリプトを仮のリポジトリに写して実行し、台帳のIssueの
#     探し方と作成、コメントの本文の形(先頭行のメンション)、
#     終了コード(書けたら 0、書けない・設定や環境変数の不足は 2)を確かめる
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
#
# 今のリポジトリの宣言を読む検査:
#   環境変数 INVENTORY_CHECK_REPO=1 のときだけ動かす。設定ファイルの書き誤り
#   (場所や正規表現の誤り)を出荷前に見つけるためのもの。月1回の実行の自己
#   テストでは動かさない。後で宣言の書き方が変わっても、表は「読み取れず」の
#   欄つきで届けるため。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/collect-inventory.sh"
REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
REAL_TARGETS="${REPO_ROOT}/.github/audit/inventory-targets.json"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

if [ ! -f "$SCRIPT" ]; then
    echo "FAIL: ${SCRIPT} がありません"
    exit 1
fi
# shellcheck source=.github/scripts/collect-inventory.sh
source "$SCRIPT"

# 使い方: check_eq <期待> <実際> <説明>
check_eq() {
    if [ "$1" = "$2" ]; then
        pass "$3"
    else
        fail "$3"
        echo "     期待: $1"
        echo "     実際: $2"
    fi
}

# 使い方: check_rc <期待する戻り値> <実際の戻り値> <説明>
check_rc() {
    if [ "$1" -eq "$2" ]; then
        pass "$3"
    else
        fail "$3 (期待 $1 / 実際 $2)"
    fi
}

# 使い方: check_has <探す文字列> <対象の文字列> <説明>
check_has() {
    if grep -qF -- "$1" <<<"$2"; then
        pass "$3"
    else
        fail "$3"
        echo "     含むはず: $1"
        echo "     実際: $2"
    fi
}

ROOT="$WORK/repo"
mkdir -p "$ROOT/docker/frontend" "$ROOT/docker/terraform" "$ROOT/wf" "$ROOT/tf"

cat >"$ROOT/docker/frontend/Dockerfile" <<'TXT'
FROM node:24.21.0-bookworm-slim@sha256:0000
RUN echo
TXT
# 1本のファイルに2か所、別のファイルに1か所、同じ版がある。別の版も1か所ある
cat >"$ROOT/wf/a.yaml" <<'TXT'
jobs:
  a:
    node-version: '24.16.0'
  b:
    x: 1
    y: 2
    node-version: '24.16.0'
TXT
cat >"$ROOT/wf/b.yaml" <<'TXT'
steps:
  node-version: "24.16.0"
TXT
cat >"$ROOT/wf/c.yaml" <<'TXT'
a
b
c
d
  node-version: 22.1.0
TXT
cat >"$ROOT/docker/terraform/Dockerfile" <<'TXT'
# comment

FROM hashicorp/terraform:1.16.4@sha256:1111
TXT
cat >"$ROOT/wf/plan.yaml" <<'TXT'
env:
  TF_VERSION: '1.9.0'
TXT
cat >"$ROOT/wf/apply.yaml" <<'TXT'
on: push

env:
  TF_VERSION: '1.9.0'
TXT
cat >"$ROOT/wf/nomatch.txt" <<'TXT'
FROM alpine
TXT
# 複数行にまたがる正規表現と、前の行の日本語(文字の位置と行番号の対応を確かめる)
cat >"$ROOT/tf/.tflint.hcl" <<'TXT'
# 日本語の説明
plugin "terraform" {
  enabled = true
}

plugin "aws" {
  enabled = true
  version = "0.44.0"
}
TXT
# 表を崩す文字を含む値
cat >"$ROOT/wf/pipe.txt" <<'TXT'
ver: 1.0|evil
TXT

cat >"$WORK/targets.json" <<'JSON'
{
  "targets": [
    {
      "name": "Node.js",
      "declarations": [
        { "files": ["docker/frontend/Dockerfile"], "pattern": "(?m)^FROM node:(?<version>[0-9]+\\.[0-9]+\\.[0-9]+)" },
        { "files": ["wf/a.yaml", "wf/b.yaml", "wf/c.yaml"], "pattern": "(?m)^[ \\t]*node-version:[ \\t]*['\"]?(?<version>[0-9][0-9.]*)" }
      ],
      "latest": { "type": "endoflife", "product": "nodejs" },
      "support": { "type": "endoflife", "product": "nodejs", "cycle_pattern": "^(?<cycle>[0-9]+)" }
    },
    {
      "name": "Terraform",
      "declarations": [
        { "files": ["docker/terraform/Dockerfile"], "pattern": "(?m)^FROM hashicorp/terraform:(?<version>[0-9]+(?:\\.[0-9]+)*)" },
        { "files": ["wf/plan.yaml", "wf/apply.yaml"], "pattern": "(?m)^[ \\t]*TF_VERSION:[ \\t]*['\"]?(?<version>[0-9][0-9.]*)" }
      ],
      "latest": { "type": "endoflife", "product": "terraform" },
      "support": { "type": "endoflife", "product": "terraform", "cycle_pattern": "^(?<cycle>[0-9]+\\.[0-9]+)" }
    },
    {
      "name": "tflint",
      "declarations": [
        { "files": ["missing/Dockerfile", "wf/nomatch.txt", "wf/a.yaml"], "pattern": "(?m)^FROM ghcr\\.io/terraform-linters/tflint:(?<version>v[0-9.]+)" }
      ],
      "latest": { "type": "github-release", "repo": "terraform-linters/tflint" },
      "support": null
    },
    {
      "name": "ルールセット",
      "declarations": [
        { "files": ["tf/.tflint.hcl"], "pattern": "plugin \"aws\" \\{[^}]*?\\bversion[ \\t]*=[ \\t]*\"(?<version>[0-9][^\"]*)\"" }
      ],
      "latest": { "type": "github-release", "repo": "terraform-linters/tflint-ruleset-aws" },
      "support": null
    },
    {
      "name": "正規表現の誤り",
      "declarations": [
        { "files": ["wf/a.yaml"], "pattern": "(?<version>[0-9]" }
      ],
      "latest": { "type": "pypi", "package": "x" },
      "support": null
    },
    {
      "name": "名前付きグループなし",
      "declarations": [
        { "files": ["wf/a.yaml"], "pattern": "node-version" }
      ],
      "latest": { "type": "pypi", "package": "x" },
      "support": null
    },
    {
      "name": "区切り|を含む",
      "declarations": [
        { "files": ["wf/pipe.txt"], "pattern": "ver: (?<version>[^\\n]*)" }
      ],
      "latest": { "type": "dockerhub-tags", "repository": "a/b", "tag_pattern": "^[0-9]+$" },
      "support": { "type": "endoflife", "product": "x", "cycle_pattern": "^(?<cycle>[0-9]+)" }
    }
  ]
}
JSON

# 使い方: target_of <名前>  仮の設定の中の対象を1つ JSON で出す
target_of() {
    jq -c --arg n "$1" '.targets[] | select(.name == $n)' "$WORK/targets.json"
}

# 使い方: row_of <名前> <最新のリリースの欄(JSON)> <サポートの3列(JSON または null)>
# 宣言を読み、外から渡した欄と合わせて表の行を組み立てる
row_of() {
    local record
    record=$(inv_read_target "$ROOT" "$(target_of "$1")") || return 1
    record=$(jq -c --argjson latest "$2" --argjson support "$3" \
        '. + {latest: $latest, support: $support}' <<<"$record") || return 1
    inv_table_row "$record"
}

echo "--- 設定ファイルの形 ---"

inv_validate_targets "$REAL_TARGETS" >/dev/null 2>&1
check_rc 0 $? "今のリポジトリの設定ファイルは形が正しい"

count=$(jq '.targets | length' "$REAL_TARGETS" 2>/dev/null)
check_eq "13" "$count" "今のリポジトリの設定ファイルの対象は13件"

names=$(jq -r '[.targets[].name] | join(",")' "$REAL_TARGETS" 2>/dev/null)
check_eq "tflint,tflint の AWS 用ルールセット,checkov,Trivy,Go,Node.js,PostgreSQL(開発),PostgreSQL(本番),Valkey(開発),Valkey(本番),Terraform,Docker(dind),LocalStack" \
    "$names" "対象は設計の一覧のとおり(要件1-1)"

got=$(jq -r '.targets[] | select(.name == "LocalStack") | .latest.tag_pattern' "$REAL_TARGETS" 2>/dev/null)
check_eq '^[0-9]{4}\.[1-9][0-9]?\.[0-9]+$' "$got" "LocalStack のタグの正規表現は月の先頭の0を許さない"

got=$(jq -r '[.targets[] | select(.support == null) | .name] | join(",")' "$REAL_TARGETS" 2>/dev/null)
check_eq "tflint,tflint の AWS 用ルールセット,checkov,Trivy,LocalStack" "$got" \
    "サポート期限の公表が無い対象は support が null(要件1-5)"

# 本番の Valkey は ElastiCache Serverless で、主な版だけを major_engine_version に書く
got=$(jq -c '.targets[] | select(.name == "Valkey(本番)") | .support' "$REAL_TARGETS" 2>/dev/null)
check_eq '{"type":"endoflife","product":"valkey","cycle_pattern":"^(?<cycle>[0-9]+)","newest_in_cycle":true}' "$got" \
    "Valkey(本番) は主な版から、その主な版の最も新しい系列の期限を引く"
got=$(jq -r '[.targets[] | select(.support.newest_in_cycle == true) | .name] | join(",")' "$REAL_TARGETS" 2>/dev/null)
check_eq "Valkey(本番)" "$got" "newest_in_cycle を使う対象は Valkey(本番) だけ"
VALKEY_PROD_PATTERN=$(jq -r '.targets[] | select(.name == "Valkey(本番)") | .declarations[0].pattern' "$REAL_TARGETS")
mkdir -p "$ROOT/tf/elasticache"
cat >"$ROOT/tf/elasticache/main.tf" <<'TXT'
resource "aws_elasticache_user" "app" {
  engine        = "valkey"
}

resource "aws_elasticache_serverless_cache" "main" {
  engine               = "valkey"
  major_engine_version = "8"
}
TXT
got=$(inv_read_target "$ROOT" "$(jq -n -c --arg p "$VALKEY_PROD_PATTERN" \
    '{name: "v", declarations: [{files: ["tf/elasticache/main.tf"], pattern: $p}], latest: {type: "endoflife", product: "valkey"}, support: null}')" \
    | jq -c '.used')
check_eq '[{"file":"tf/elasticache/main.tf","line":7,"version":"8"}]' "$got" \
    "Valkey(本番) の宣言の正規表現は major_engine_version の主な版を読む"

inv_validate_targets "$WORK/targets.json" >/dev/null 2>&1
check_rc 0 $? "仮の設定ファイルは形が正しい"
jq '.targets[0].support.newest_in_cycle = true' "$WORK/targets.json" >"$WORK/ok.json"
inv_validate_targets "$WORK/ok.json" >/dev/null 2>&1
check_rc 0 $? "support の newest_in_cycle は真偽値なら形が正しい"

# 使い方: check_invalid <jq の変換> <説明>
# 仮の設定ファイルを変換したものが、形の違反として見分けられること
check_invalid() {
    jq "$1" "$WORK/targets.json" >"$WORK/bad.json"
    inv_validate_targets "$WORK/bad.json" >/dev/null 2>&1
    check_rc 1 $? "形の違反: $2"
}
check_invalid '.targets = {}' "targets が配列でない"
check_invalid '.targets = []' "targets が空"
check_invalid 'del(.targets[0].name)' "name が無い"
check_invalid '.targets[0].declarations = []' "declarations が空"
check_invalid '.targets[0].declarations[0].files = []' "files が空"
check_invalid 'del(.targets[0].declarations[0].pattern)' "pattern が無い"
check_invalid 'del(.targets[0].latest)' "latest が無い"
check_invalid '.targets[0].latest = {"type": "cargo", "package": "x"}' "latest の種類が不明"
check_invalid '.targets[0].latest = {"type": "npm"}' "npm に package が無い"
check_invalid '.targets[0].latest = {"type": "npm", "package": ""}' "npm の package が空"
check_invalid 'del(.targets[2].latest.repo)' "github-release に repo が無い"
check_invalid 'del(.targets[4].latest.package)' "pypi に package が無い"
check_invalid 'del(.targets[6].latest.tag_pattern)' "dockerhub-tags に tag_pattern が無い"
check_invalid 'del(.targets[0].latest.product)' "endoflife に product が無い"
check_invalid 'del(.targets[2].support)' "support が無い(null と区別する)"
check_invalid 'del(.targets[0].support.cycle_pattern)' "support に cycle_pattern が無い"
check_invalid '.targets[0].support.type = "other"' "support の種類が不明"
check_invalid '.targets[0].support.newest_in_cycle = "true"' "support の newest_in_cycle が真偽値でない"
printf '{"targets": [' >"$WORK/broken.json"
inv_validate_targets "$WORK/broken.json" >/dev/null 2>&1
check_rc 1 $? "形の違反: JSON として読めない"
inv_validate_targets "$WORK/none.json" >/dev/null 2>&1
check_rc 1 $? "形の違反: ファイルが無い"

echo "--- 宣言の読み取り ---"

got=$(inv_read_target "$ROOT" "$(target_of "Node.js")" | jq -c '.used')
check_eq '[{"file":"docker/frontend/Dockerfile","line":1,"version":"24.21.0"},{"file":"wf/a.yaml","line":3,"version":"24.16.0"},{"file":"wf/a.yaml","line":7,"version":"24.16.0"},{"file":"wf/b.yaml","line":2,"version":"24.16.0"},{"file":"wf/c.yaml","line":5,"version":"22.1.0"}]' \
    "$got" "複数の宣言の全ての場所と版を、宣言とファイルの順に読む(要件1-2)"

got=$(inv_read_target "$ROOT" "$(target_of "ルールセット")" | jq -c '.used')
check_eq '[{"file":"tf/.tflint.hcl","line":8,"version":"0.44.0"}]' \
    "$got" "複数行にまたがる正規表現でも、版の行番号を出す(前の行に日本語があっても)"

got=$(inv_read_target "$ROOT" "$(target_of "tflint")" | jq -c '.used')
check_eq '[{"file":"missing/Dockerfile","line":null,"version":null},{"file":"wf/nomatch.txt","line":null,"version":null},{"file":"wf/a.yaml","line":null,"version":null}]' \
    "$got" "ファイルが無い・一致しない場所を、読めなかった場所として残す(要件2-6)"

got=$(inv_read_target "$ROOT" "$(target_of "正規表現の誤り")" 2>/dev/null | jq -c '.used')
check_eq '[{"file":"wf/a.yaml","line":null,"version":null}]' \
    "$got" "正規表現の誤りは止まらずに読めなかった場所になる"

got=$(inv_read_target "$ROOT" "$(target_of "名前付きグループなし")" | jq -c '.used')
check_eq '[{"file":"wf/a.yaml","line":null,"version":null}]' \
    "$got" "名前付きグループ version が無い正規表現は読めなかった場所になる"

got=$(inv_read_target "$ROOT" "$(target_of "Node.js")" | jq -r '.name')
check_eq "Node.js" "$got" "読み取りの結果に対象の名前を持つ"

# 1行目の先頭の版(文字の位置が0)も1行目として数える
got=$(inv_read_target "$ROOT" '{"name": "先頭", "declarations": [{"files": ["wf/c.yaml"], "pattern": "(?<version>a)"}], "support": null}' | jq -c '.used')
check_eq '[{"file":"wf/c.yaml","line":1,"version":"a"}]' "$got" "ファイルの先頭の版を1行目として数える"

echo "--- 表の行 ---"

got=$(inv_table_header)
check_eq "$(printf '%s\n%s' '| 対象 | 使っている版(書いてある場所) | 最新のリリース | 使っている系列のサポート期限 | 期限切れ | 最新の系列 |' '|---|---|---|---|---|---|')" \
    "$got" "表の見出しは設計の6列(要件2-1)"

got=$(row_of "Node.js" '["26.1.0"]' '{"deadline": ["24: 2028-04-30", "22: 2027-04-30"], "eol": ["24: いいえ", "22: いいえ"], "latest_cycle": ["26(LTS ではない)"]}')
check_eq '| Node.js | 24.21.0(docker/frontend/Dockerfile:1)<br>24.16.0(wf/a.yaml:3 ほか2か所)<br>22.1.0(wf/c.yaml:5) | 26.1.0 | 24: 2028-04-30<br>22: 2027-04-30 | 24: いいえ<br>22: いいえ | 26(LTS ではない) |' \
    "$got" "Node.js の複数の宣言を1行にまとめ、同じ版の場所を「ほかNか所」にする(要件1-2・2-1)"

got=$(row_of "Terraform" '"1.16.4"' '{"deadline": "1.16: 未定", "eol": "1.16: いいえ", "latest_cycle": "1.16"}')
check_eq '| Terraform | 1.16.4(docker/terraform/Dockerfile:3)<br>1.9.0(wf/plan.yaml:2 ほか1か所) | 1.16.4 | 1.16: 未定 | 1.16: いいえ | 1.16 |' \
    "$got" "Terraform の複数の宣言を1行にまとめる(要件1-2・2-1)"

got=$(row_of "tflint" '["v0.64.0"]' 'null')
check_eq '| tflint | 読み取れず(missing/Dockerfile)<br>読み取れず(wf/nomatch.txt)<br>読み取れず(wf/a.yaml) | v0.64.0 | 公表なし | 公表なし | 公表なし |' \
    "$got" "読めない場所は「読み取れず」と場所を出し、公表の無い3列は「公表なし」(要件1-5・2-6)"

mixed=$(jq -c '.targets[0] | .declarations += [{"files": ["missing/a.yaml"], "pattern": "x(?<version>y)"}]' "$WORK/targets.json")
record=$(inv_read_target "$ROOT" "$mixed" | jq -c '. + {latest: "26.1.0", support: {deadline: "24: 2028-04-30", eol: "24: いいえ", latest_cycle: "26"}}')
got=$(inv_table_row "$record")
check_eq '| Node.js | 24.21.0(docker/frontend/Dockerfile:1)<br>24.16.0(wf/a.yaml:3 ほか2か所)<br>22.1.0(wf/c.yaml:5)<br>読み取れず(missing/a.yaml) | 26.1.0 | 24: 2028-04-30 | 24: いいえ | 26 |' \
    "$got" "読める場所の版に続けて、読めない場所を「読み取れず」で出す(要件2-6)"

got=$(inv_read_target "$ROOT" "$(target_of "tflint")" | jq -c '.support_published')
check_eq "false" "$got" "support が null の対象は、公表が無いものとして読む"
got=$(inv_read_target "$ROOT" "$(target_of "Node.js")" | jq -c '.support_published')
check_eq "true" "$got" "support がある対象は、公表があるものとして読む"
got=$(row_of "tflint" '"v0.64.0"' '{"deadline": "x", "eol": "y", "latest_cycle": "z"}')
check_eq '| tflint | 読み取れず(missing/Dockerfile)<br>読み取れず(wf/nomatch.txt)<br>読み取れず(wf/a.yaml) | v0.64.0 | 公表なし | 公表なし | 公表なし |' \
    "$got" "support が null の対象は、渡された値があっても3列を「公表なし」にする(要件1-5)"
record=$(inv_read_target "$ROOT" "$(target_of "Node.js")" | jq -c '. + {latest: "26.1.0", support: null}')
inv_table_row "$record" >/dev/null 2>&1
check_rc 1 $? "公表がある対象で3列の値が無い記録は、「公表なし」にせず失敗にする"
record=$(inv_read_target "$ROOT" "$(target_of "Node.js")" | jq -c '. + {latest: "26.1.0", support: {deadline: "a", eol: "b"}}')
inv_table_row "$record" >/dev/null 2>&1
check_rc 1 $? "公表がある対象で3列のどれかが欠けた記録は失敗にする"

got=$(row_of "区切り|を含む" '"v1|2\r\nx"' '{"deadline": ["a|b"], "eol": "は\nい", "latest_cycle": "|"}')
check_eq '| 区切りを含む | 1.0evil(wf/pipe.txt:1) | v12x | ab | はい |  |' \
    "$got" "表に入れる値から | と改行を取り除く(表の崩れを防ぐ)"
lines=$(printf '%s\n' "$got" | wc -l | tr -d ' ')
check_eq "1" "$lines" "値に改行があっても表の行は1行"
pipes=$(printf '%s' "$got" | tr -cd '|' | wc -c | tr -d ' ')
check_eq "7" "$pipes" "値に | があっても列は6つのまま"

# 最新のリリースの欄が無い記録は組み立てない(空欄で届けない)。
# support の3列はそろえ、latest だけが無い形にする(別の理由で失敗しないように)
record=$(inv_read_target "$ROOT" "$(target_of "Terraform")" | jq -c '. + {support: {deadline: "a", eol: "b", latest_cycle: "c"}}')
inv_table_row "$record" >/dev/null 2>&1
check_rc 1 $? "最新のリリースの欄が無い記録は失敗にする(公表がある対象)"
record=$(inv_read_target "$ROOT" "$(target_of "tflint")")
inv_table_row "$record" >/dev/null 2>&1
check_rc 1 $? "最新のリリースの欄が無い記録は失敗にする(公表が無い対象)"

# 食い違いのある Node.js の行と「読み取れず」の行で確かめる
rows="$(row_of "Node.js" '"26.1.0"' '{"deadline": "24: 2028-04-30", "eol": "24: はい", "latest_cycle": "26"}')
$(row_of "tflint" '"v0.64.0"' 'null')"
if grep -qE '⚠|❌|✅|✔|✖|:warning:|:x:|:white_check_mark:|要対応|古い|OK|NG' <<<"$rows"; then
    fail "良し悪しの記号や判定の言葉を付けない(要件1-7)"
else
    pass "良し悪しの記号や判定の言葉を付けない(要件1-7)"
fi

echo "--- 版から系列を取り出す ---"

# 使い方: check_cycle <cycle_pattern> <版> <期待する系列>
check_cycle() {
    local got
    got=$(inv_cycle_of "$1" "$2")
    check_eq "$3" "$got" "系列: $2 → $3"
}
check_cycle '^(?<cycle>[0-9]+)' '24.21.0' '24'
check_cycle '^(?<cycle>[0-9]+)' '24-bookworm-slim' '24'
check_cycle '^(?<cycle>[0-9]+)' '27-dind' '27'
check_cycle '^(?<cycle>[0-9]+)' '17.4' '17'
check_cycle '^(?<cycle>[0-9]+\.[0-9]+)' '1.16.4' '1.16'
check_cycle '^(?<cycle>[0-9]+\.[0-9]+)' '8.0' '8.0'
check_cycle '^(?<cycle>[0-9]+\.[0-9]+)' '7.4.11' '7.4'
inv_cycle_of '^(?<cycle>[0-9]+\.[0-9]+)' '24-bookworm-slim' >/dev/null 2>&1
check_rc 1 $? "系列を取り出せない版は失敗にする"
inv_cycle_of '(?<cycle>[0-9]' '21' >/dev/null 2>&1
check_rc 1 $? "系列の正規表現の誤りは失敗にする"

echo "--- 外部の取得元(偽の curl と gh) ---"

# 偽の curl と gh を PATH の先頭に置く。応答は $STUB_RESP の下のファイルで決める。
#   名前: URL のホストより後ろのパス(? より前)の / を _ にしたもの
#     例 https://eol.invalid/products/nodejs/releases/24 → products_nodejs_releases_24
#     gh api repos/o/r/releases/latest → gh_repos_o_r_releases_latest
#   <名前>.code が状態コード、<名前>.body が本文。ファイルが無いときは 404 を返す
#   (curl は HTML の本文、gh は JSON の本文と標準エラーの「(HTTP 404)」)。
#   状態コード 000 は応答が無い場合で、curl はタイムアウトの終了コード 28 で終わる。
# curl は -w の書式の %{http_code} を状態コードに置き換えて本文の後ろに出す。
# 呼び出しの引数は1回1行で $STUB_CALLS に残す(認証ヘッダが無いことを確かめる)。
mkdir -p "$WORK/bin" "$WORK/resp"
cat >"$WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >>"${STUB_CALLS:?}"
url=""
fmt=""
want=""
for a in "$@"; do
    if [ "$want" = "w" ]; then
        fmt="$a"
        want=""
        continue
    fi
    case "$a" in
    -w) want="w" ;;
    http*) url="$a" ;;
    esac
done
path="${url#*://}"
path="${path#*/}"
path="${path%%\?*}"
key=$(printf '%s' "$path" | tr '/' '_')
code=404
body='<!DOCTYPE html><html><head><title>Page not Found</title></head><body><h1>404</h1></body></html>'
if [ -f "${STUB_RESP:?}/${key}.code" ]; then
    code=$(cat "${STUB_RESP}/${key}.code")
    body=$(cat "${STUB_RESP}/${key}.body")
fi
if [ "$code" = "000" ]; then
    echo "curl: (28) Operation timed out after 20000 milliseconds" >&2
    exit 28
fi
printf '%s' "$body"
if [ -n "$fmt" ]; then
    pat='%{http_code}'
    printf '%b' "${fmt//"$pat"/$code}"
fi
STUB
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >>"${STUB_CALLS:?}"
if [ "${1:-}" != "api" ]; then
    echo "stub: 想定していない呼び出し: $*" >&2
    exit 1
fi
key="gh_$(printf '%s' "${2:-}" | tr '/' '_')"
code=404
body='{"message":"Not Found","status":"404"}'
if [ -f "${STUB_RESP:?}/${key}.code" ]; then
    code=$(cat "${STUB_RESP}/${key}.code")
    body=$(cat "${STUB_RESP}/${key}.body")
fi
printf '%s\n' "$body"
if [ "$code" != "200" ]; then
    echo "gh: Not Found (HTTP ${code})" >&2
    exit 1
fi
STUB
chmod +x "$WORK/bin/curl" "$WORK/bin/gh"

PATH="$WORK/bin:$PATH"
export STUB_CALLS="$WORK/calls.log" STUB_RESP="$WORK/resp"
export ENDOFLIFE_BASE="https://eol.invalid"
export PYPI_BASE="https://pypi.invalid/pypi"
export NPM_BASE="https://npm.invalid"
export DOCKERHUB_BASE="https://hub.invalid/v2"
# curl に渡らないことを確かめるための値
export GH_TOKEN="stub-token-must-not-be-sent"

# 使い方: resp <名前> <状態コード> <本文>
resp() {
    printf '%s' "$2" >"$WORK/resp/$1.code"
    printf '%s' "$3" >"$WORK/resp/$1.body"
}
# 応答と呼び出しの記録を空にする
reset_stub() {
    rm -f "$WORK/resp/"*
    : >"$WORK/calls.log"
}
# 使い方: calls_of <URL の一部>  その文字列を含む curl の呼び出しの回数
calls_of() {
    grep -cF -- "$1" "$WORK/calls.log"
}
# 使い方: collected <対象の JSON>  宣言を読み、外部の取得元に問い合わせた記録を出す
collected() {
    local record
    record=$(inv_read_target "$ROOT" "$1") || return 1
    inv_collect_external "$record" "$1"
}
# 使い方: collected_row <対象の JSON>  上の記録から表の行を出す
collected_row() {
    local record
    record=$(collected "$1") || return 1
    inv_table_row "$record"
}
# 使い方: eol <系列> <isEol> <eolFrom(JSON)> <isLts> <最新の版>  endoflife.date の応答
eol() {
    printf '{"schema_version":"1.2.1","generated_at":"2026-09-29T00:00:00+00:00","result":{"name":"%s","codename":null,"label":"%s","isLts":%s,"isEol":%s,"eolFrom":%s,"isMaintained":true,"latest":{"name":"%s","date":"2026-09-01"},"custom":null}}' \
        "$1" "$1" "$4" "$2" "$3" "$5"
}

printf 'checkov==3.2.0\n' >"$ROOT/wf/requirements.txt"
printf 'FROM localstack/localstack:2026.8.3@sha256:2222\n' >"$ROOT/wf/localstack"
printf 'v: 24-bookworm-slim\nv: abc\n' >"$ROOT/wf/node.txt"
T_CHECKOV='{"name": "checkov", "declarations": [{"files": ["wf/requirements.txt"], "pattern": "(?m)^checkov==(?<version>[0-9][0-9A-Za-z.]*)"}], "latest": {"type": "pypi", "package": "checkov"}, "support": null}'
LS_PATTERN=$(jq -r '.targets[] | select(.name == "LocalStack") | .latest.tag_pattern' "$REAL_TARGETS")
T_LOCALSTACK=$(jq -n -c --arg p "$LS_PATTERN" \
    '{name: "LocalStack", declarations: [{files: ["wf/localstack"], pattern: "localstack:(?<version>[0-9][^@]*)"}], latest: {type: "dockerhub-tags", repository: "localstack/localstack", tag_pattern: $p}, support: null}')
T_NODE_SUFFIX='{"name": "Node.js", "declarations": [{"files": ["wf/node.txt"], "pattern": "(?m)^v: (?<version>[^\\n]+)"}], "latest": {"type": "endoflife", "product": "nodejs"}, "support": {"type": "endoflife", "product": "nodejs", "cycle_pattern": "^(?<cycle>[0-9]+)"}}'
T_NOVERSION='{"name": "版なし", "declarations": [{"files": ["missing/Dockerfile"], "pattern": "(?<version>x)"}], "latest": {"type": "endoflife", "product": "nodejs"}, "support": {"type": "endoflife", "product": "nodejs", "cycle_pattern": "^(?<cycle>[0-9]+)"}}'
printf 'jobs:\n  review:\n    with:\n      tool-version: '"'"'0.147.0'"'"'\n' >"$ROOT/wf/tool.yml"
TOOL_PATTERN='(?m)^[ \t]*tool-version:[ \t]*['"'"'"]?(?<version>[0-9][0-9.]*)'
T_TOOL=$(jq -n -c --arg p "$TOOL_PATTERN" \
    '{name: "Example Tool", declarations: [{files: ["wf/tool.yml"], pattern: $p}], latest: {type: "npm", package: "@example/tool"}, support: null}')
NODE_ROW_USED='24.21.0(docker/frontend/Dockerfile:1)<br>24.16.0(wf/a.yaml:3 ほか2か所)<br>22.1.0(wf/c.yaml:5)'

reset_stub
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 true '"2027-04-30"' true 22.22.0)"
resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' false 26.10.0)"
record=$(collected "$(target_of "Node.js")")
got=$(inv_table_row "$record")
check_eq "| Node.js | ${NODE_ROW_USED} | 26.10.0 | 24: 2028-04-30<br>22: 2027-04-30 | 24: いいえ<br>22: はい | 26(LTS ではない) |" \
    "$got" "endoflife.date: 使っている系列ごとの期限と期限切れ、最新の系列の latest.name を最新のリリースにする(要件1-3・1-4)"
check_eq "[]" "$(jq -c '.failures' <<<"$record")" "全て取得できたときは、取得できなかった理由が無い"
check_eq "1" "$(calls_of "/products/nodejs/releases/24")" "同じ系列の版が複数あっても、系列ごとに1回だけ問い合わせる"
check_eq "1" "$(calls_of "/products/nodejs/releases/latest")" "最新の系列と最新のリリースは、1回の問い合わせから取る"
check_eq "https://eol.invalid/products/nodejs/releases/latest" \
    "$(grep -oE 'https://eol\.invalid/[^ ]*latest' "$WORK/calls.log")" "接続先を ENDOFLIFE_BASE で差し替えられる"

reset_stub
resp products_terraform_releases_1.16 200 "$(eol 1.16 false null false 1.16.4)"
resp products_terraform_releases_1.9 200 "$(eol 1.9 true '"2025-02-27"' false 1.9.8)"
resp products_terraform_releases_latest 200 "$(eol 1.16 false null false 1.16.4)"
got=$(collected_row "$(target_of "Terraform")")
check_eq '| Terraform | 1.16.4(docker/terraform/Dockerfile:3)<br>1.9.0(wf/plan.yaml:2 ほか1か所) | 1.16.4 | 1.16: 未定<br>1.9: 2025-02-27 | 1.16: いいえ<br>1.9: はい | 1.16(LTS ではない) |' \
    "$got" "系列が複数できたときは系列ごとに問い合わせ、eolFrom が null の期限は「未定」にする(要件1-4)"
check_eq "1" "$(calls_of "/products/terraform/releases/1.9")" "2つ目の系列(1.9)も問い合わせる"

reset_stub
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
resp products_nodejs_releases_latest 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
got=$(collected "$(target_of "Node.js")" | jq -r '.support.latest_cycle | if type == "array" then join(",") else . end')
check_eq "24" "$got" "LTS の最新の系列には「(LTS ではない)」を付けない"

# newest_in_cycle: 主な版 8 から、8 で始まる系列のうち最も新しいもの(8.10)を選ぶ。
# 8 と同じ名前の系列、80 で始まる系列、ほかの主な版の系列は、選び方を確かめるために混ぜる
T_VALKEY_PROD='{"name": "Valkey(本番)", "declarations": [{"files": ["tf/elasticache/main.tf"], "pattern": "(?m)^[ \\t]*major_engine_version[ \\t]*=[ \\t]*\"(?<version>[0-9][^\"]*)\""}], "latest": {"type": "endoflife", "product": "valkey"}, "support": {"type": "endoflife", "product": "valkey", "cycle_pattern": "^(?<cycle>[0-9]+)", "newest_in_cycle": true}}'
VALKEY_LIST='{"schema_version":"1.2.1","result":{"name":"valkey","releases":[{"name":"9.1"},{"name":"80.1"},{"name":"8.2"},{"name":"8.10"},{"name":"8"},{"name":"8.1"},{"name":"7.2"}]}}'
reset_stub
resp products_valkey 200 "$VALKEY_LIST"
resp products_valkey_releases_8.10 200 "$(eol 8.10 false '"2030-03-31"' false 8.10.2)"
resp products_valkey_releases_latest 200 "$(eol 9.1 false '"2031-05-19"' false 9.1.3)"
record=$(collected "$T_VALKEY_PROD")
got=$(inv_table_row "$record")
check_eq '| Valkey(本番) | 8(tf/elasticache/main.tf:7) | 9.1.3 | 8.10: 2030-03-31 | 8.10: いいえ | 9.1(LTS ではない) |' \
    "$got" "newest_in_cycle: 主な版で始まる系列のうち最も新しい系列の期限と期限切れを出す"
check_eq "[]" "$(jq -c '.failures' <<<"$record")" "newest_in_cycle: 全て取得できたときは理由が無い"
check_eq "1" "$(grep -c 'https://eol\.invalid/products/valkey$' "$WORK/calls.log")" "newest_in_cycle: 系列の一覧を1回だけ問い合わせる"
check_eq "1" "$(calls_of "/products/valkey/releases/8.10")" "newest_in_cycle: 選んだ系列の期限を問い合わせる"
check_eq "0" "$(grep -c '/products/valkey/releases/8$' "$WORK/calls.log")" "newest_in_cycle: 主な版のままでは問い合わせない"

reset_stub
resp products_terraform_releases_1.16 200 "$(eol 1.16 false null false 1.16.4)"
resp products_terraform_releases_1.9 200 "$(eol 1.9 true '"2025-02-27"' false 1.9.8)"
resp products_terraform_releases_latest 200 "$(eol 1.16 false null false 1.16.4)"
collected "$(target_of "Terraform")" >/dev/null
check_eq "0" "$(grep -c 'https://eol\.invalid/products/terraform$' "$WORK/calls.log")" "newest_in_cycle が無い対象は系列の一覧を問い合わせない"

reset_stub
resp products_valkey 500 '{"error":"x"}'
resp products_valkey_releases_latest 200 "$(eol 9.1 false '"2031-05-19"' false 9.1.3)"
record=$(collected "$T_VALKEY_PROD")
got=$(inv_table_row "$record")
check_eq '| Valkey(本番) | 8(tf/elasticache/main.tf:7) | 9.1.3 | 8: 取得できず | 8: 取得できず | 9.1(LTS ではない) |' \
    "$got" "newest_in_cycle: 系列の一覧が 500 なら、期限と期限切れを「取得できず」にする"
check_eq '["Valkey(本番) の 8 系列のサポート期限と期限切れ: 系列の一覧: HTTP 500"]' "$(jq -c '.failures' <<<"$record")" \
    "newest_in_cycle: 系列の一覧が 500: 理由を書く"

reset_stub
resp products_valkey 200 '{"result":{"releases":[{"name":"9.1"},{"name":"80.1"}]}}'
resp products_valkey_releases_latest 200 "$(eol 9.1 false '"2031-05-19"' false 9.1.3)"
record=$(collected "$T_VALKEY_PROD")
check_eq '["Valkey(本番) の 8 系列のサポート期限と期限切れ: 系列の一覧: 系列の一覧に 8 で始まる系列が無い"]' \
    "$(jq -c '.failures' <<<"$record")" "newest_in_cycle: 当てはまる系列が無ければ理由を書く"

reset_stub
resp products_valkey 200 '{"result":{"name":"valkey"}}'
resp products_valkey_releases_latest 200 "$(eol 9.1 false '"2031-05-19"' false 9.1.3)"
record=$(collected "$T_VALKEY_PROD")
check_eq '["Valkey(本番) の 8 系列のサポート期限と期限切れ: 系列の一覧: 形式が想定と違う(.result.releases が無い)"]' \
    "$(jq -c '.failures' <<<"$record")" "newest_in_cycle: 一覧に releases が無ければ理由を書く"

reset_stub
resp gh_repos_terraform-linters_tflint_releases_latest 200 '{"tag_name":"v0.64.0","name":"v0.64.0","published_at":"2026-09-01T00:00:00Z"}'
got=$(collected_row "$(target_of "tflint")")
check_eq '| tflint | 読み取れず(missing/Dockerfile)<br>読み取れず(wf/nomatch.txt)<br>読み取れず(wf/a.yaml) | v0.64.0 | 公表なし | 公表なし | 公表なし |' \
    "$got" "GitHub のリリース: gh api の releases/latest の tag_name を最新のリリースにする(要件1-3)"
check_eq "1" "$(grep -cxF 'gh api repos/terraform-linters/tflint/releases/latest' "$WORK/calls.log")" "GitHub のリリースは gh api で問い合わせる"
check_eq "0" "$(grep -c '^curl' "$WORK/calls.log")" "サポート期限の公表が無い対象では endoflife.date に問い合わせない"

reset_stub
resp pypi_checkov_json 200 '{"info":{"name":"checkov","version":"3.3.20"},"releases":{}}'
got=$(collected_row "$T_CHECKOV")
check_eq '| checkov | 3.2.0(wf/requirements.txt:1) | 3.3.20 | 公表なし | 公表なし | 公表なし |' \
    "$got" "PyPI: info.version を最新のリリースにする(要件1-3)"
check_eq "1" "$(calls_of "https://pypi.invalid/pypi/checkov/json")" "接続先を PYPI_BASE で差し替えられる"

reset_stub
resp @example%2ftool_latest 200 '{"name":"@example/tool","version":"0.166.0","dist":{"tarball":"x"}}'
got=$(collected_row "$T_TOOL")
check_eq '| Example Tool | 0.147.0(wf/tool.yml:4) | 0.166.0 | 公表なし | 公表なし | 公表なし |' \
    "$got" "取り方 npm が registry の latest の version を最新の版にする(要件7-1)"
check_eq "1" "$(calls_of "https://npm.invalid/@example%2ftool/latest")" \
    "スコープ付きのパッケージの名前の / を %2f にして URL に入れる(接続先は NPM_BASE で差し替えられる)"
reset_stub
(unset NPM_BASE; collected "$T_TOOL" >/dev/null 2>&1)
check_eq "1" "$(calls_of "https://registry.npmjs.org/@example%2ftool/latest")" "npm の既定の接続先は registry.npmjs.org"
reset_stub
resp @example%2ftool_latest 404 '{"error":"Not found"}'
record=$(collected "$T_TOOL")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "npm の 404: 最新のリリースを「取得できず」にする"
check_eq '["Example Tool の最新のリリース: HTTP 404"]' "$(jq -c '.failures' <<<"$record")" "npm の 404: 理由に状態コードを書く"
reset_stub
resp @example%2ftool_latest 200 '{"name":"@example/tool"}'
record=$(collected "$T_TOOL")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "キーが無い(npm の version): 「取得できず」にする"
check_has "形式が想定と違う" "$(jq -r '.failures[0]' <<<"$record")" "キーが無い(npm の version): 理由を「形式が想定と違う」にする"

cp "$ROOT/wf/tool.yml" "$WORK/tool.yml.orig"
sed 's/0\.147\.0/0.166.0/' "$WORK/tool.yml.orig" >"$ROOT/wf/tool.yml"
got=$(inv_read_target "$ROOT" "$T_TOOL" | jq -r '[.used[].version] | join(",")')
check_eq "0.166.0" "$got" "宣言のファイルの版を書き換えると、使っている版が書き換えた版になる(要件7-2)"
cp "$WORK/tool.yml.orig" "$ROOT/wf/tool.yml"

reset_stub
resp v2_namespaces_localstack_repositories_localstack_tags 200 \
    '{"count":12,"next":null,"previous":null,"results":[{"name":"latest"},{"name":"2026.11.0-arm64"},{"name":"2026.11.0-amd64"},{"name":"2026.11"},{"name":"2026.10.0"},{"name":"2026.10"},{"name":"2026.9.1"},{"name":"2026.9.1-arm64"},{"name":"2026.09.1"},{"name":"stable"},{"name":"2026.8.10"},{"name":"2026.11.0-bigdata"}]}'
got=$(collected_row "$T_LOCALSTACK")
check_eq '| LocalStack | 2026.8.3(wf/localstack:1) | 2026.10.0 | 公表なし | 公表なし | 公表なし |' \
    "$got" "Docker Hub: tag_pattern に一致するタグの最大の版を最新にする(-arm64 などと別名を除き、版として比べる)"
check_eq "1" "$(calls_of "https://hub.invalid/v2/namespaces/localstack/repositories/localstack/tags?page_size=100&ordering=last_updated")" \
    "Docker Hub のタグは DOCKERHUB_BASE の namespaces/.../tags に page_size=100 と ordering=last_updated で問い合わせる"
reset_stub
resp v2_namespaces_localstack_repositories_localstack_tags 200 \
    '{"results":[{"name":"2026.08.4"},{"name":"2026.08.4-arm64"},{"name":"2026.8.3"},{"name":"2026.8.3-arm64"},{"name":"latest"}]}'
got=$(collected "$T_LOCALSTACK" | jq -r '.latest')
check_eq "2026.8.3" "$got" "Docker Hub: 月の先頭が0の別名(2026.08.4)は選ばない"

reset_stub
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
resp products_nodejs_releases_22 500 '{"error":"internal"}'
resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' false 26.10.0)"
record=$(collected "$(target_of "Node.js")")
got=$(inv_table_row "$record")
check_eq "| Node.js | ${NODE_ROW_USED} | 26.10.0 | 24: 2028-04-30<br>22: 取得できず | 24: いいえ<br>22: 取得できず | 26(LTS ではない) |" \
    "$got" "500: 失敗した系列の欄だけを「取得できず」にする(要件2-5)"
check_eq '["Node.js の 22 系列のサポート期限と期限切れ: HTTP 500"]' "$(jq -c '.failures' <<<"$record")" \
    "500: 理由に対象・欄・状態コードを書く"

reset_stub
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
record=$(collected "$(target_of "Node.js")")
got=$(inv_table_row "$record")
check_eq "| Node.js | ${NODE_ROW_USED} | 取得できず | 24: 2028-04-30<br>22: 2027-04-30 | 24: いいえ<br>22: いいえ | 取得できず |" \
    "$got" "404(HTML の本文): 最新のリリースと最新の系列だけを「取得できず」にする"
check_eq '["Node.js の最新のリリース: HTTP 404","Node.js の最新の系列: HTTP 404"]' "$(jq -c '.failures' <<<"$record")" \
    "404: 最新のリリースと最新の系列の理由を1つずつ書く"

reset_stub
resp pypi_checkov_json 429 '{"message":"Too Many Requests"}'
record=$(collected "$T_CHECKOV")
check_eq '| checkov | 3.2.0(wf/requirements.txt:1) | 取得できず | 公表なし | 公表なし | 公表なし |' \
    "$(inv_table_row "$record")" "429: 最新のリリースを「取得できず」にする"
check_eq '["checkov の最新のリリース: HTTP 429"]' "$(jq -c '.failures' <<<"$record")" "429: 理由に状態コードを書く"

reset_stub
resp pypi_checkov_json 000 ''
record=$(collected "$T_CHECKOV")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "タイムアウト: 最新のリリースを「取得できず」にする"
check_has "curl の終了コード 28" "$(jq -r '.failures[0]' <<<"$record")" "タイムアウト: 理由に curl の終了コードを書く"

reset_stub
resp pypi_checkov_json 200 '{"info": {"version": '
record=$(collected "$T_CHECKOV")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "不正な JSON: 最新のリリースを「取得できず」にする"
check_eq '["checkov の最新のリリース: 形式が想定と違う(JSON として読めない)"]' "$(jq -c '.failures' <<<"$record")" \
    "不正な JSON: 理由を「形式が想定と違う」にする"

reset_stub
resp products_nodejs_releases_24 200 '<!DOCTYPE html><html><body>maintenance</body></html>'
resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' false 26.10.0)"
record=$(collected "$(target_of "Node.js")")
check_eq "24: 取得できず,22: 2027-04-30" "$(jq -r '.support.deadline | join(",")' <<<"$record")" \
    "200 で HTML の本文: その系列だけを「取得できず」にする"
check_has "JSON として読めない" "$(jq -r '.failures[0]' <<<"$record")" "200 で HTML の本文: 理由を書く"

reset_stub
resp pypi_checkov_json 200 '{"info":{"name":"checkov"}}'
record=$(collected "$T_CHECKOV")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "キーが無い(PyPI の info.version): 「取得できず」にする"
check_has "形式が想定と違う" "$(jq -r '.failures[0]' <<<"$record")" "キーが無い: 理由を「形式が想定と違う」にする"

reset_stub
resp products_nodejs_releases_24 200 '{"result":{"name":"24","isLts":true,"eolFrom":"2028-04-30","latest":{"name":"24.21.0"}}}'
resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
resp products_nodejs_releases_latest 200 '{"result":{"name":"26","isLts":false,"isEol":false,"eolFrom":null}}'
record=$(collected "$(target_of "Node.js")")
got=$(inv_table_row "$record")
check_eq "| Node.js | ${NODE_ROW_USED} | 取得できず | 24: 取得できず<br>22: 2027-04-30 | 24: 取得できず<br>22: いいえ | 26(LTS ではない) |" \
    "$got" "キーが無い(endoflife.date の isEol と latest.name): その欄だけを「取得できず」にする"
check_eq "2" "$(jq '.failures | length' <<<"$record")" "キーが無い: 欠けた欄ごとに理由を書く"

reset_stub
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
resp products_nodejs_releases_latest 200 '{"result":{"name":"26","latest":{"name":"26.10.0"}}}'
record=$(collected "$(target_of "Node.js")")
check_eq "26.10.0" "$(jq -r '.latest' <<<"$record")" "最新の系列の isLts が無くても、最新のリリースは出す"
check_eq "取得できず" "$(jq -r '.support.latest_cycle | if type == "array" then join(",") else . end' <<<"$record")" \
    "キーが無い(endoflife.date の isLts): 最新の系列を「取得できず」にする"

reset_stub
record=$(collected "$(target_of "tflint")")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "GitHub のリリースが 404: 「取得できず」にする"
check_eq '["tflint の最新のリリース: HTTP 404"]' "$(jq -c '.failures' <<<"$record")" "GitHub のリリースが 404: 理由に状態コードを書く"
reset_stub
resp gh_repos_terraform-linters_tflint_releases_latest 200 '{"name":"v0.64.0"}'
record=$(collected "$(target_of "tflint")")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "GitHub のリリースに tag_name が無い: 「取得できず」にする"
check_has "形式が想定と違う" "$(jq -r '.failures[0]' <<<"$record")" "GitHub のリリースに tag_name が無い: 理由を書く"

reset_stub
resp v2_namespaces_localstack_repositories_localstack_tags 200 '{"results":[{"name":"latest"},{"name":"2026.08.4"},{"name":"2026.8.3-arm64"}]}'
record=$(collected "$T_LOCALSTACK")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "Docker Hub で一致するタグが無い: 「取得できず」にする"
check_has "tag_pattern に一致するタグが無い" "$(jq -r '.failures[0]' <<<"$record")" "Docker Hub で一致するタグが無い: 理由を書く"
reset_stub
resp v2_namespaces_localstack_repositories_localstack_tags 200 '{"message":"ok"}'
record=$(collected "$T_LOCALSTACK")
check_eq "取得できず" "$(jq -r '.latest' <<<"$record")" "Docker Hub の応答に results が無い: 「取得できず」にする"
check_has "形式が想定と違う" "$(jq -r '.failures[0]' <<<"$record")" "Docker Hub の応答に results が無い: 理由を書く"

reset_stub
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.11.0)"
resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' true 26.1.0)"
record=$(collected "$T_NODE_SUFFIX")
got=$(inv_table_row "$record")
check_eq '| Node.js | 24-bookworm-slim(wf/node.txt:1)<br>abc(wf/node.txt:2) | 26.1.0 | 24: 2028-04-30<br>abc: 取得できず | 24: いいえ<br>abc: 取得できず | 26 |' \
    "$got" "系列を取り出せない版は、その版の欄だけを「取得できず」にする"
check_eq '["Node.js のサポート期限と期限切れ: 版 abc から系列を取り出せない"]' "$(jq -c '.failures' <<<"$record")" \
    "系列を取り出せない版: 理由を書く"
reset_stub
resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' false 26.10.0)"
record=$(collected "$T_NOVERSION")
got=$(inv_table_row "$record")
check_eq '| 版なし | 読み取れず(missing/Dockerfile) | 26.10.0 | 取得できず | 取得できず | 26(LTS ではない) |' \
    "$got" "使っている版が1つも読めないときは、期限と期限切れを「取得できず」にする"
check_eq "1" "$(jq '.failures | length' <<<"$record")" "使っている版が1つも読めない: 理由を書く"

reset_stub
resp pypi_checkov_json 200 '{"info":{"version":"3.3|<b>x</b>\ny"}}'
got=$(collected_row "$T_CHECKOV")
check_eq '| checkov | 3.2.0(wf/requirements.txt:1) | 3.3<b>x</b>y | 公表なし | 公表なし | 公表なし |' \
    "$got" "外部の値から | と改行を取り除いて表に入れる"

# Node.js は取得でき、他の対象は取得の失敗(500・429・不正な JSON・404)を含む
reset_stub
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' false 26.10.0)"
resp products_terraform_releases_1.16 500 'error'
resp products_terraform_releases_latest 429 'slow down'
resp gh_repos_terraform-linters_tflint-ruleset-aws_releases_latest 200 '{"tag_name":"v0.49.0"}'
resp pypi_x_json 200 'not json'
resp v2_namespaces_a_repositories_b_tags 200 '{"results":[{"name":"1"},{"name":"10"},{"name":"9"},{"name":"x"}]}'
report=$(inv_build_table "$ROOT" "$WORK/targets.json")
check_rc 0 $? "取得の失敗があっても表を最後まで作る(要件2-5・5-3)"
check_eq "9" "$(printf '%s\n' "$report" | grep -c '^|')" "表は見出しの2行と、対象ごとの1行(7行)"
check_eq "$(inv_table_header)" "$(printf '%s\n' "$report" | head -2)" "表は見出しから始まる"
check_eq "| Node.js | ${NODE_ROW_USED} | 26.10.0 | 24: 2028-04-30<br>22: 2027-04-30 | 24: いいえ<br>22: いいえ | 26(LTS ではない) |" \
    "$(printf '%s\n' "$report" | grep -F '| Node.js |')" "他の対象の失敗があっても、取得できた対象の行は欠けない"
check_eq '| ルールセット | 0.44.0(tf/.tflint.hcl:8) | v0.49.0 | 公表なし | 公表なし | 公表なし |' \
    "$(printf '%s\n' "$report" | grep -F '| ルールセット |')" "失敗した対象の後の対象も取得する"
check_eq '| 区切りを含む | 1.0evil(wf/pipe.txt:1) | 10 | 1: 取得できず | 1: 取得できず | 取得できず |' \
    "$(printf '%s\n' "$report" | grep -F '| 区切りを含む |')" "取得できなかった欄は「取得できず」"
check_eq "$(printf '\n取得できなかった欄の理由:')" "$(printf '%s\n' "$report" | sed -n '10,11p')" \
    "表の下に空行を置き、取得できなかった欄の理由の見出しを置く"
check_has "- Terraform の 1.16 系列のサポート期限と期限切れ: HTTP 500" "$report" "表の下の理由: 500"
check_has "- Terraform の最新の系列: HTTP 429" "$report" "表の下の理由: 429"
check_has "- tflint の最新のリリース: HTTP 404" "$report" "表の下の理由: GitHub の 404"
check_has "- 正規表現の誤り の最新のリリース: 形式が想定と違う(JSON として読めない)" "$report" "表の下の理由: 不正な JSON"
check_has "- 区切りを含む の 1 系列のサポート期限と期限切れ: HTTP 404" "$report" "表の下の理由から | を取り除く"
bad=$(printf '%s\n' "$report" | sed -n '/^取得できなかった欄の理由:$/,$p' | tail -n +2 | grep -cv '^- ')
check_eq "0" "$bad" "理由は1件1行の箇条書き"

reset_stub
resp gh_repos_terraform-linters_tflint_releases_latest 200 '{"tag_name":"v0.64.0"}'
jq '{targets: [.targets[] | select(.name == "tflint")]}' "$WORK/targets.json" >"$WORK/one.json"
report=$(inv_build_table "$ROOT" "$WORK/one.json")
check_eq "3" "$(printf '%s\n' "$report" | grep -c .)" "全て取得できたときは表だけを出す"

# ここまでの全ての curl の呼び出しを記録し直して確かめる(上の表の組み立てで全種類を通る)
reset_stub
inv_build_table "$ROOT" "$WORK/targets.json" >/dev/null 2>&1
inv_collect_external "$(inv_read_target "$ROOT" "$T_CHECKOV")" "$T_CHECKOV" >/dev/null 2>&1
inv_collect_external "$(inv_read_target "$ROOT" "$T_LOCALSTACK")" "$T_LOCALSTACK" >/dev/null 2>&1
inv_collect_external "$(inv_read_target "$ROOT" "$T_TOOL")" "$T_TOOL" >/dev/null 2>&1
curl_calls=$(grep '^curl ' "$WORK/calls.log")
for host in eol pypi npm hub; do
    # パイプにしない(grep -q が先に終わると printf が SIGPIPE になり、pipefail で失敗になる)
    if grep -qF " https://${host}.invalid/" <<<"$curl_calls"; then
        pass "curl の呼び出しが記録されている(${host}.invalid)"
    else
        fail "curl の呼び出しが記録されている(${host}.invalid)"
    fi
done
if grep -qiE 'authorization|(^| )(-H|--header|-u|--user|--oauth2-bearer|-b|--cookie)( |$)|stub-token' <<<"$curl_calls"; then
    fail "curl の呼び出しに認証ヘッダや認証情報を付けない(要件6-1)"
    printf '%s\n' "$curl_calls" | sed 's/^/     /'
else
    pass "curl の呼び出しに認証ヘッダや認証情報を付けない(要件6-1)"
fi
check_eq "0" "$(printf '%s\n' "$curl_calls" | awk '!/ -sS / || !/ --max-time 20 /' | grep -c .)" "curl は全て -sS --max-time 20 で呼ぶ"
check_eq "0" "$(printf '%s\n' "$curl_calls" | grep -cvE ' https://(eol|pypi|npm|hub)\.invalid/')" "curl の接続先は差し替えた取得元だけ"

echo "--- 実行の全体(台帳への書き込みと終了コード) ---"

# スクリプトとライブラリを仮のリポジトリの .github/scripts に写し、別のディレクトリ
# から実行する(スクリプトは自分の置き場所の2つ上をリポジトリのルートとして読む)。
LIB="$(dirname "$SCRIPT")/lib-ledger-issue.sh"
if [ ! -f "$LIB" ]; then
    echo "FAIL: ${LIB} がありません"
    exit 1
fi
mkdir -p "$ROOT/.github/scripts" "$WORK/mainbin" "$WORK/posted"
cp "$SCRIPT" "$LIB" "$ROOT/.github/scripts/" || exit 1
MAIN_SCRIPT="$ROOT/.github/scripts/collect-inventory.sh"
LEDGER_TITLE="棚卸し台帳: 版とサポート期限"
RUN_URL="https://github.example/owner/repo/actions/runs/12345"
# 上の表の確かめでは、tflint は版を読めない場所だけを持つ。ここでは読める場所に差し替える
printf 'FROM ghcr.io/terraform-linters/tflint:v0.63.0\n' >"$ROOT/wf/tflint"
jq '{targets: [.targets[] | select(.name == "Node.js" or .name == "tflint")]}
    | (.targets[] | select(.name == "tflint") | .declarations[0].files) = ["wf/tflint"]' \
    "$WORK/targets.json" >"$WORK/main-targets.json"

# 実行の全体で使う偽の gh。上の偽の gh と同じ応答のファイルを使い、次を足す。
#   api のパスは、オプションとその値を飛ばした最初の引数。名前は / ? & = を _ にしたもの
#     例 gh api --paginate "repos/o/r/issues?state=all&per_page=100"
#        → gh_repos_o_r_issues_state_all_per_page_100
#   issue create / issue edit / issue comment / label create は成功し、--body-file の本文を
#   $STUB_POSTED の下に create.txt / edit.txt / comment.txt として写す。issue create は
#   作ったIssueのURL(番号 100)を出す。$STUB_FAIL_ON に create / edit / comment / label を
#   入れると、その操作だけ失敗させる。
cat >"$WORK/mainbin/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >>"${STUB_CALLS:?}"
kind=""
case "${1:-} ${2:-}" in
"issue create") kind=create ;;
"issue comment") kind=comment ;;
"issue edit") kind=edit ;;
"label create") kind=label ;;
esac
if [ -n "$kind" ]; then
    body_file=""
    prev=""
    for a in "$@"; do
        [ "$prev" = "--body-file" ] && body_file="$a"
        prev="$a"
    done
    if [ -n "$body_file" ]; then
        cp "$body_file" "${STUB_POSTED:?}/${kind}.txt" || exit 1
    fi
    if [ "${STUB_FAIL_ON:-}" = "$kind" ]; then
        echo "gh: 失敗をシミュレート" >&2
        exit 1
    fi
    if [ "$kind" = "create" ]; then
        echo "https://github.com/owner/repo/issues/100"
    fi
    exit 0
fi
if [ "${1:-}" != "api" ]; then
    echo "stub: 想定していない呼び出し: $*" >&2
    exit 1
fi
shift
path=""
skip=""
for a in "$@"; do
    if [ -n "$skip" ]; then
        skip=""
        continue
    fi
    case "$a" in
    -X | -f | -F | -H | --jq) skip=1 ;;
    -*) ;;
    *) [ -n "$path" ] || path="$a" ;;
    esac
done
key="gh_$(printf '%s' "$path" | tr '/?&=' '____')"
code=404
body='{"message":"Not Found","status":"404"}'
if [ -f "${STUB_RESP:?}/${key}.code" ]; then
    code=$(cat "${STUB_RESP}/${key}.code")
    body=$(cat "${STUB_RESP}/${key}.body")
fi
printf '%s\n' "$body"
if [ "$code" != "200" ]; then
    echo "gh: Not Found (HTTP ${code})" >&2
    exit 1
fi
STUB
chmod +x "$WORK/mainbin/gh"

R_LEDGER_LIST="gh_repos_owner_repo_issues_state_all_per_page_100"

# 2026-01-10T00:00:00Z
MAIN_NOW=1768003200
R_LEDGER="gh_repos_owner_repo_issues_7"
R_COMMENTS="gh_repos_owner_repo_issues_7_comments_per_page_100"

# 呼び出しの記録と写した本文を空にし、台帳のIssue(#7)がある状態にする。
# 外部の取得元の応答は置かない(置かなければ 404)
reset_main() {
    reset_stub
    rm -f "$WORK/posted/"*
    unset STUB_FAIL_ON
    MAIN_UNSET=""
    resp "$R_LEDGER_LIST" 200 "[{\"number\": 3, \"title\": \"別のIssue\"}, {\"number\": 7, \"title\": \"${LEDGER_TITLE}\"}]"
    resp "$R_LEDGER" 200 '{"number":7,"created_at":"2025-12-01T00:00:00Z","body":"初めの本文"}'
    resp "$R_COMMENTS" 200 '[]'
    resp gh_repos_owner_repo_issues_100 200 '{"number":100,"created_at":"2026-01-10T00:00:00Z","body":"初めの本文"}'
    resp gh_repos_owner_repo_issues_100_comments_per_page_100 200 '[]'
    resp gh_repos_owner_repo_issues_7_assignees 200 '{"number":7,"assignees":[{"login":"owner"}]}'
    resp gh_repos_owner_repo_issues_100_assignees 200 '{"number":100,"assignees":[{"login":"owner"}]}'
}
ok_externals() {
    resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
    resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
    resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' false 26.10.0)"
    resp gh_repos_terraform-linters_tflint_releases_latest 200 '{"tag_name":"v0.64.0"}'
}

# 使い方: run_main <引数...>
# 写したスクリプトを、必須の環境変数をそろえて実行する。MAIN_UNSET に名前を
# 入れると、その環境変数だけを渡さない(CI の実行環境の値も消してから渡す)。
MAIN_EXIT=0
MAIN_UNSET=""
run_main() {
    local v
    local -a envs=()
    for v in "GH_TOKEN=${GH_TOKEN}" "GITHUB_REPOSITORY=owner/repo" "GITHUB_REPOSITORY_OWNER=owner" \
        "GITHUB_SERVER_URL=https://github.example" "GITHUB_RUN_ID=12345" "NOW_EPOCH=${MAIN_NOW}"; do
        [ "${v%%=*}" = "$MAIN_UNSET" ] || envs+=("$v")
    done
    (cd "$WORK" && env -u GH_TOKEN -u GITHUB_REPOSITORY -u GITHUB_REPOSITORY_OWNER \
        -u GITHUB_SERVER_URL -u GITHUB_RUN_ID "${envs[@]}" \
        PATH="$WORK/mainbin:$PATH" STUB_POSTED="$WORK/posted" \
        bash "$MAIN_SCRIPT" "$@") >"$WORK/main.out" 2>"$WORK/main.err"
    MAIN_EXIT=$?
}
# 使い方: gh_calls <正規表現>  その正規表現に一致する gh の呼び出しの回数
gh_calls() {
    grep -cE -- "$1" "$WORK/calls.log"
}
# 使い方: line_of <探す文字列> <ファイル>  最初に一致した行の番号(無ければ 0)
line_of() {
    local n
    n=$(grep -nF -- "$1" "$2" | head -n 1 | cut -d: -f1)
    printf '%s' "${n:-0}"
}
# 使い方: line_before <行の番号> <ファイル>  その前の行(前の行が無ければ「(前の行が無い)」)
line_before() {
    if [ "$1" -le 1 ]; then
        printf '(前の行が無い)'
        return
    fi
    sed -n "$(($1 - 1))p" "$2"
}
# 台帳の操作と読み取り以外の gh の呼び出しの回数
other_gh_calls() {
    grep '^gh ' "$WORK/calls.log" |
        grep -cvE '^gh (api (repos/[^ ]+/releases/latest|--paginate repos/owner/repo/issues\?[^ ]+|--paginate repos/owner/repo/issues/[0-9]+/comments\?per_page=100$|repos/owner/repo/issues/[0-9]+$|-X POST repos/owner/repo/issues/[0-9]+/assignees -f assignees\[\]=owner)|issue create --repo owner/repo |issue (comment|edit) [0-9]+ --repo owner/repo )'
}

BODY="$WORK/posted/edit.txt"
COMMENT="$WORK/posted/comment.txt"
# 使い方: check_quiet <場合の説明>
# 台帳の本文だけを書き換え、コメントも担当者の割り当てもしなかったことを確かめる
check_quiet() {
    check_rc 0 "$MAIN_EXIT" "$1: 終了コード 0"
    check_eq "1" "$(gh_calls '^gh issue edit 7 ')" "$1: 台帳の本文を書き換える"
    check_eq "0" "$(gh_calls '^gh issue comment |/assignees ')" "$1: 所有者に知らせない"
    check_has "することはありません。" "$(cat "$BODY" 2>/dev/null)" "$1: 本文に、することが無いと書く"
}
# 使い方: check_notice <場合の説明> <することの行...>
# コメントの箇条書きが、渡した行と順番も数も同じであることを確かめる
check_notice() {
    local label="$1"
    shift
    check_rc 0 "$MAIN_EXIT" "$label: 終了コード 0"
    check_eq "1" "$(gh_calls '^gh issue comment 7 ')" "$label: 台帳に1回コメントする"
    check_eq "$(printf -- '- %s\n' "$@")" "$(grep '^- ' "$COMMENT" 2>/dev/null)" "$label: することの行"
}
# 使い方: ledger_body <本文>  台帳のIssue(#7)の今の本文を決める
ledger_body() {
    resp "$R_LEDGER" 200 "$(jq -n --arg b "$1" '{number: 7, created_at: "2025-12-01T00:00:00Z", body: $b}')"
}

reset_main
ok_externals
run_main "$WORK/main-targets.json"
check_quiet "することが無い回"
check_eq "0" "$(gh_calls '^gh (issue create|label create)')" "台帳があるときは作らない"
check_eq "0" "$(grep -c '@' "$BODY" 2>/dev/null)" "本文にメンションを書かない(本文の書き換えで知らせない)"
check_has "人が編集しない" "$(sed -n 1p "$BODY" 2>/dev/null)" "本文の先頭に、人が編集しないことを書く"
check_has "## 2026-01-10 の判定" "$(cat "$BODY" 2>/dev/null)" "本文に、判定した日を書く"
head_at=$(line_of "$(inv_table_header | head -n 1)" "$BODY")
check_eq "$(inv_table_header)" "$(sed -n "${head_at},$((head_at + 1))p" "$BODY" 2>/dev/null)" "本文に表の見出しを置く"
check_eq "" "$(line_before "$head_at" "$BODY")" "表の前は空行"
check_eq "| Node.js | ${NODE_ROW_USED} | 26.10.0 | 24: 2028-04-30<br>22: 2027-04-30 | 24: いいえ<br>22: いいえ | 26(LTS ではない) |" \
    "$(sed -n "$((head_at + 2))p" "$BODY" 2>/dev/null)" "表の行は設定ファイルの対象の順"
check_eq "4" "$(grep -c '^|' "$BODY" 2>/dev/null)" "表は見出しの2行と対象ごとの1行"
check_eq "0" "$(grep -c '^取得できなかった欄の理由:' "$BODY" 2>/dev/null)" "全て取得できたときは理由の見出しを出さない"
link_at=$(line_of "$RUN_URL" "$BODY")
check_eq "$((head_at + 5))" "$link_at" "表の下に1行だけ空けて、実行へのリンクを置く"
check_eq "" "$(line_before "$link_at" "$BODY")" "表と実行へのリンクの間に空行を置く"
check_eq "<!-- 取得できなかった欄: [] -->" "$(tail -n 1 "$BODY" 2>/dev/null)" "全て取得できたときは、取得できなかった欄を空で残す"
check_eq "0" "$(other_gh_calls)" "gh の呼び出しは読み取りと台帳の操作だけ(要件6-3)"
check_eq "0" "$(grep '^curl ' "$WORK/calls.log" | grep -c 'stub-token')" "実行の全体でも curl に認証情報を渡さない(要件6-1)"

# 期限の境は 2026-01-10 の3か月あと(2026-04-10)
reset_main
ok_externals
resp products_nodejs_releases_24 200 "$(eol 24 false '"2026-04-10"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 true '"2026-01-09"' true 22.22.0)"
run_main "$WORK/main-targets.json"
check_notice "期限が近い系列と、終わった系列" \
    "Node.js: 24 系列のサポートが 2026-04-10 に終わります" \
    "Node.js: 22 系列のサポートは終わっています(期限 2026-01-09)"
check_eq "1" "$(gh_calls '^gh api -X POST repos/owner/repo/issues/7/assignees ')" "所有者を台帳の担当者に割り当てる(要件2-3)"
first=$(sed -n 1p "$COMMENT" 2>/dev/null)
case "$first" in
"@owner 棚卸しで"*) pass "コメントの先頭行で所有者にメンションし、説明を書く(要件2-3)" ;;
*) fail "コメントの先頭行で所有者にメンションし、説明を書く(要件2-3) 実際: ${first}" ;;
esac
check_eq "/audit 棚卸し台帳の知らせを片付けて" "$(awk '/^```text$/ { p = 1; next } /^```$/ { p = 0 } p' "$COMMENT" 2>/dev/null)" \
    "コメントに、Claude に送る文をコードの囲みで書く"
check_has "$RUN_URL" "$(cat "$COMMENT" 2>/dev/null)" "コメントに実行へのリンクを載せる"
check_has "- Node.js: 24 系列のサポートが 2026-04-10 に終わります" "$(cat "$BODY" 2>/dev/null)" "本文にも、することを書く"
edit_at=$(grep -n '^gh issue edit ' "$WORK/calls.log" | cut -d: -f1)
comment_at=$(grep -n '^gh issue comment ' "$WORK/calls.log" | cut -d: -f1)
if [ "${edit_at:-0}" -gt 0 ] && [ "${comment_at:-0}" -gt "${edit_at:-0}" ]; then
    pass "本文を書き換えてからコメントする(知らせを開いたときに最新の表がある)"
else
    fail "本文を書き換えてからコメントする(編集 ${edit_at:-なし} / コメント ${comment_at:-なし})"
fi
check_eq "0" "$(other_gh_calls)" "コメントするときも、gh の呼び出しは読み取りと台帳の操作だけ(要件6-3)"

reset_main
ok_externals
resp products_nodejs_releases_24 200 "$(eol 24 false '"2026-04-11"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 false null true 22.22.0)"
run_main "$WORK/main-targets.json"
check_quiet "期限が3か月より先の系列と、期限が決まっていない系列"

reset_main
ok_externals
resp products_nodejs_releases_24 200 "$(eol 24 true null true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 false '"2026-01-09"' true 22.22.0)"
run_main "$WORK/main-targets.json"
check_notice "期限の日付と期限切れの欄の片方だけが、終わったことを示す系列" \
    "Node.js: 24 系列のサポートは終わっています(期限 未定)" \
    "Node.js: 22 系列のサポートは終わっています(期限 2026-01-09)"

reset_main
ok_externals
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028/04/30"' true 24.21.0)"
run_main "$WORK/main-targets.json"
check_has "24: 取得できず" "$(cat "$BODY" 2>/dev/null)" "日付の形でない期限は、判定せずに「取得できず」にする"

# 取得できない回が続いたときだけ知らせる
reset_main
run_main "$WORK/main-targets.json"
check_quiet "外部の取得元が全て失敗した1回目"
check_has "| Node.js | ${NODE_ROW_USED} | 取得できず | 24: 取得できず<br>22: 取得できず | 24: 取得できず<br>22: 取得できず | 取得できず |" \
    "$(cat "$BODY" 2>/dev/null)" "取得できなかった欄は「取得できず」で届ける(要件2-5)"
reasons_at=$(line_of "取得できなかった欄の理由:" "$BODY")
link_at=$(line_of "$RUN_URL" "$BODY")
if [ "$reasons_at" -gt 4 ] && [ "$link_at" -gt "$reasons_at" ]; then
    pass "表の下に、取得できなかった欄の理由、実行へのリンクの順に置く"
else
    fail "表の下に、取得できなかった欄の理由、実行へのリンクの順に置く(理由 ${reasons_at} / リンク ${link_at})"
fi
check_eq "" "$(line_before "$link_at" "$BODY")" "理由の箇条書きと実行へのリンクの間に空行を置く(箇条書きに続けない)"
check_has "- tflint の最新のリリース: HTTP 404" "$(cat "$BODY" 2>/dev/null)" "取得できなかった理由を本文に載せる"
failed_body=$(cat "$BODY" 2>/dev/null)

reset_main
resp products_nodejs_releases_24 200 "$(eol 24 false '"2028-04-30"' true 24.21.0)"
resp products_nodejs_releases_22 200 "$(eol 22 false '"2027-04-30"' true 22.22.0)"
resp products_nodejs_releases_latest 200 "$(eol 26 false '"2029-04-30"' false 26.10.0)"
# 画面で編集された本文の CRLF も読む
ledger_body "${failed_body//$'\n'/$'\r\n'}"
run_main "$WORK/main-targets.json"
check_notice "前の回から続けて取得できない欄(直った欄は知らせない)" \
    "前の回から続けて取得できません。tflint の最新のリリース: HTTP 404"

reset_main
ok_externals
ledger_body "$failed_body"
run_main "$WORK/main-targets.json"
check_quiet "前の回に取得できなかった欄が、すべて直った回"

for state in '<!-- 取得できなかった欄: 壊れた値 -->' '<!-- 取得できなかった欄: {"a":1} -->' '<!-- 取得できなかった欄: [1] -->'; do
    reset_main
    ledger_body "$state"
    run_main "$WORK/main-targets.json"
    check_quiet "前の回の記録が読めない本文(${state})"
done

reset_main
ok_externals
jq '(.targets[] | select(.name == "tflint") | .declarations[0].files) += ["wf/nomatch.txt"]' "$WORK/main-targets.json" >"$WORK/main-unreadable.json"
run_main "$WORK/main-unreadable.json"
check_notice "リポジトリのファイルから版を読めない場所(1回目で知らせる)" "tflint: wf/nomatch.txt から版を読めませんでした"

# 半年ごとの見直し。2026-01-10 の6か月前は 2025-07-10
review() {
    printf '{"author_association":"%s","created_at":"%s","body":"%s"}' "$1" "$2" "$3"
}
reset_main
ok_externals
resp "$R_LEDGER" 200 '{"number":7,"created_at":"2025-07-10T23:00:00Z","body":""}'
run_main "$WORK/main-targets.json"
check_notice "台帳を作ってから6か月たち、見直しの記録が無い" "半年ごとの見直しの時期です(前の見直しは 2025-07-10)"
reset_main
ok_externals
resp "$R_LEDGER" 200 '{"number":7,"created_at":"2025-07-11T00:00:00Z","body":""}'
run_main "$WORK/main-targets.json"
check_quiet "台帳を作ってから6か月に1日足りない"
reset_main
ok_externals
resp "$R_LEDGER" 200 '{"number":7,"created_at":"2024-01-01T00:00:00Z","body":""}'
resp "$R_COMMENTS" 200 "[$(review COLLABORATOR 2025-08-01T00:00:00Z '半年ごとの見直しを終えました。PR #1'),$(review OWNER 2025-02-01T00:00:00Z '半年ごとの見直しを終えました')]"
run_main "$WORK/main-targets.json"
check_quiet "書き込める人が6か月以内に見直しを終えた"
reset_main
ok_externals
resp "$R_LEDGER" 200 '{"number":7,"created_at":"2024-01-01T00:00:00Z","body":""}'
resp "$R_COMMENTS" 200 "[$(review OWNER 2025-06-01T00:00:00Z '半年ごとの見直しを終えました'),$(review NONE 2026-01-01T00:00:00Z '半年ごとの見直しを終えました'),$(review OWNER 2026-01-02T00:00:00Z 'まだ、半年ごとの見直しを終えました とは言えない')]"
run_main "$WORK/main-targets.json"
check_notice "書き込めない人のコメントと、途中に同じ文があるコメントは、見直しの記録にしない" \
    "半年ごとの見直しの時期です(前の見直しは 2025-06-01)"

check_eq "2027-01-31" "$(inv_add_months 2026-10-31 3)" "月を足すと、年をまたぐ"
check_eq "2026-12-01" "$(inv_add_months 2026-09-01 3)" "月を足して12月になる"
check_eq "2026-03-08" "$(inv_add_months 2025-09-08 6)" "先頭に0の付く月と日を8進数として読まない"

reset_main
ok_externals
resp "$R_LEDGER_LIST" 200 "[{\"number\": 3, \"title\": \"別のIssue\"}, {\"number\": 4, \"title\": \"${LEDGER_TITLE}(旧)\"}, {\"number\": 5, \"title\": \"${LEDGER_TITLE}\", \"pull_request\": {}}]"
run_main "$WORK/main-targets.json"
check_rc 0 "$MAIN_EXIT" "台帳を作って本文を書けたら終了コード 0"
check_eq "1" "$(gh_calls "^gh issue create --repo owner/repo --title ${LEDGER_TITLE} --label audit --body-file ")" \
    "台帳が無いときは決まったタイトルとラベル audit で作る(要件2-4)"
check_eq "0" "$(gh_calls '^gh label create ')" "台帳を作るときもラベルは作らない(ラベルは sync-labels.yaml が作る)"
check_has "人が編集しない" "$(cat "$WORK/posted/create.txt" 2>/dev/null)" "台帳の本文に、人が編集しないことを書く"
check_eq "1" "$(gh_calls '^gh issue edit 100 ')" "作った台帳のIssue(#100)の本文を書き換える"
check_eq "0" "$(gh_calls '^gh issue (comment|edit) (3|4|5) ')" "タイトルが違うIssueと PR には書かない(要件6-4)"
check_eq "0" "$(other_gh_calls)" "台帳を作るときも、gh の呼び出しは読み取りと台帳の操作だけ(要件6-3)"

reset_main
ok_externals
resp products_nodejs_releases_22 200 "$(eol 22 true '"2026-01-09"' true 22.22.0)"
export STUB_FAIL_ON=comment
run_main "$WORK/main-targets.json"
check_rc 2 "$MAIN_EXIT" "コメントに失敗したら終了コード 2(要件2-7)"
reset_main
ok_externals
export STUB_FAIL_ON=edit
run_main "$WORK/main-targets.json"
check_rc 2 "$MAIN_EXIT" "本文の書き換えに失敗したら終了コード 2"
for key in "$R_LEDGER" "$R_COMMENTS"; do
    reset_main
    ok_externals
    resp "$key" 500 '{"message":"Server Error"}'
    run_main "$WORK/main-targets.json"
    check_rc 2 "$MAIN_EXIT" "台帳を読めなければ終了コード 2(${key})"
    check_eq "0" "$(gh_calls '^gh issue (edit|comment) ')" "台帳を読めなければ、書き換えもコメントもしない(${key})"
done
reset_main
ok_externals
resp "$R_LEDGER_LIST" 200 '[]'
export STUB_FAIL_ON=create
run_main "$WORK/main-targets.json"
check_rc 2 "$MAIN_EXIT" "台帳の作成に失敗したら終了コード 2(要件2-7)"
check_eq "0" "$(gh_calls '^gh issue (edit|comment) ')" "台帳を作れなかったときは書かない"
reset_main
ok_externals
resp "$R_LEDGER_LIST" 500 '{"message":"Server Error"}'
run_main "$WORK/main-targets.json"
check_rc 2 "$MAIN_EXIT" "台帳を探せなかったら終了コード 2(要件2-7)"
check_eq "0" "$(gh_calls '^gh (issue (create|edit|comment)|label create) ')" "台帳を探せなかったときは作らず、書かない"

for v in GH_TOKEN GITHUB_REPOSITORY GITHUB_REPOSITORY_OWNER GITHUB_SERVER_URL GITHUB_RUN_ID; do
    reset_main
    ok_externals
    MAIN_UNSET="$v"
    run_main "$WORK/main-targets.json"
    check_rc 2 "$MAIN_EXIT" "環境変数 ${v} が無いと終了コード 2"
    check_eq "0" "$(grep -cE '^(gh|curl) ' "$WORK/calls.log")" "環境変数 ${v} が無いときは gh も curl も呼ばない"
done

reset_main
run_main
check_rc 2 "$MAIN_EXIT" "引数が無いと終了コード 2"
reset_main
run_main "$WORK/main-targets.json" extra
check_rc 2 "$MAIN_EXIT" "引数が2つ以上だと終了コード 2"
reset_main
run_main "$WORK/none.json"
check_rc 2 "$MAIN_EXIT" "設定ファイルが無いと終了コード 2"
reset_main
jq '.targets[0].latest = {"type": "cargo", "package": "x"}' "$WORK/main-targets.json" >"$WORK/main-bad.json"
run_main "$WORK/main-bad.json"
check_rc 2 "$MAIN_EXIT" "設定ファイルの形が違うと終了コード 2"
check_eq "0" "$(grep -cE '^(gh|curl) ' "$WORK/calls.log")" "設定ファイルの形が違うときは gh も curl も呼ばない"

if [ "${INVENTORY_CHECK_REPO:-}" = "1" ]; then
    echo "--- 今のリポジトリの宣言(INVENTORY_CHECK_REPO=1) ---"
    while IFS= read -r target; do
        name=$(jq -r '.name' <<<"$target")
        record=$(inv_read_target "$REPO_ROOT" "$target")
        readable=$(jq '[.used[] | select(.version != null)] | length' <<<"$record")
        if [ "${readable:-0}" -ge 1 ]; then
            pass "${name}: 宣言から版が1件以上読める(要件1-2)"
        else
            fail "${name}: 宣言から版が1件も読めない"
        fi
        unreadable=$(jq -r '[.used[] | select(.version == null) | .file] | join(", ")' <<<"$record")
        check_eq "" "$unreadable" "${name}: 読めない宣言の場所が無い"
        cycle_pattern=$(jq -r '.support.cycle_pattern // empty' <<<"$target")
        if [ -n "$cycle_pattern" ]; then
            while IFS= read -r version; do
                if inv_cycle_of "$cycle_pattern" "$version" >/dev/null 2>&1; then
                    pass "${name}: ${version} から系列を取り出せる"
                else
                    fail "${name}: ${version} から系列を取り出せない"
                fi
            done < <(jq -r '.used[] | select(.version != null) | .version' <<<"$record" | sort -u)
        fi
        # 読めた版を目で確かめるための表示(外部の欄は取得しないため「-」を入れる)
        echo "     $(inv_table_row "$(jq -c '. + {latest: "-", support: {deadline: "-", eol: "-", latest_cycle: "-"}}' <<<"$record")")"
    done < <(jq -c '.targets[]' "$REAL_TARGETS")
else
    echo "--- 今のリポジトリの宣言: INVENTORY_CHECK_REPO=1 のときだけ確かめる(今回は飛ばす) ---"
fi

echo ""
finish_tests
