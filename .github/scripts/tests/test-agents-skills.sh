#!/usr/bin/env bash
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/agents-skills.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

REPO="$WORK/repo"
GUIDES="$REPO/.agents/skills"

# 使い方: skill <名前> <前書きの行>...
skill() {
    local dir="$REPO/.claude/skills/$1"
    shift
    mkdir -p "$dir"
    { echo '---' && printf '%s\n' "$@" && printf '%s\n' '---' '' '# 手順' '' '手順の本文'; } >"$dir/SKILL.md"
}

# スキルを2つと、その案内を置く
seed() {
    rm -rf "$REPO"
    skill alpha 'name: alpha' 'description: 手順 A を行う。' 'allowed-tools: Read'
    skill beta 'description: 手順 B を行う。' 'disable-model-invocation: true'
    run --write
}

run() {
    OUT=$(cd "$REPO" && bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}

# 食い違いがあると失敗し、作り直すと成功することを確認する
# 使い方: expect_fixed <名前> <食い違うパス>
expect_fixed() {
    run
    expect_rc "$1と失敗する" 1
    expect_has "$1ときに、食い違うパスを出力する" "$OUT" "$2 が、"
    run --write
    expect_rc "$1ときに、作り直せる" 0
    run
    expect_rc "$1ときに、作り直すと成功する" 0
}

seed
expect_rc "案内を作れる" 0
run
expect_rc "作った直後の検査は成功する" 0
expect_has "スキルの数を出力する" "$OUT" "2件すべて"
expect_file_has "案内に、読む手順のパスを書く" "$GUIDES/alpha/SKILL.md" '.claude/skills/alpha/SKILL.md'
expect_file_has -x "前書きに name が無いスキルは、フォルダの名前を使う" "$GUIDES/beta/SKILL.md" 'name: beta'
expect_file_has -x "人が依頼したときだけ実行する指定を写す" "$GUIDES/beta/SKILL.md" 'disable-model-invocation: true'
expect_file_lacks "指定が無いスキルには書かない" "$GUIDES/alpha/SKILL.md" 'disable-model-invocation'
expect_file_lacks "手順の本文を写さない" "$GUIDES/alpha/SKILL.md" '手順の本文'

seed
skill gamma 'description: 手順 C を行う。'
expect_fixed "スキルを追加して案内を作らない" ".agents/skills/gamma/SKILL.md"

seed
rm -r "$REPO/.claude/skills/beta"
expect_fixed "スキルを削除して案内を残す" ".agents/skills/beta"

seed
skill alpha 'name: alpha' 'description: 手順 A2 を行う。'
expect_fixed "スキルの説明だけを変更する" ".agents/skills/alpha/SKILL.md"

seed
echo '別の手順' >>"$GUIDES/alpha/SKILL.md"
expect_fixed "案内を手動で書き換える" ".agents/skills/alpha/SKILL.md"

seed
echo '別の手順' >"$GUIDES/alpha/extra.md"
expect_fixed "案内のフォルダにほかのファイルを置く" ".agents/skills/alpha/extra.md"

seed
rm -r "$REPO/.agents"
expect_fixed "案内が1つも無い" ".agents/skills/alpha/SKILL.md"

seed
sed -i.bak 's/$/\r/' "$GUIDES/alpha/SKILL.md" && rm "$GUIDES/alpha/SKILL.md.bak"
run
expect_rc "改行が CRLF で取り出されても成功する" 0

seed
skill alpha "description: 'PR #1 の「a: b」と ''c'' と \"d\" と \\e'"
run --write
expect_file_has -x "引用符の中の記号を、読み取れる形で写す" "$GUIDES/alpha/SKILL.md" \
    "description: \"PR #1 の「a: b」と 'c' と \\\"d\\\" と \\\\e\""

seed
skill alpha 'name: alpha'
run
expect_rc "説明の無いスキルは、判定できないものとして失敗する" 2
skill alpha 'description: >-' '  折り返した説明'
run
expect_rc "複数行の説明は、判定できないものとして失敗する" 2

seed
rm -r "$REPO/.claude"
run
expect_rc "スキルが1つも無いときは、判定できないものとして失敗する" 2
run --unknown
expect_rc "知らない引数は失敗する" 2

finish_tests
