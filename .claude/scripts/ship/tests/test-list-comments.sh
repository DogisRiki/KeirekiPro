#!/usr/bin/env bash
# =====================================================================
# list-comments.sh と list-comments.pl のテスト
#
# 実行: bash .claude/scripts/ship/tests/test-list-comments.sh
# 前提: bash・git・perl(JSON::PP)
# =====================================================================
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(cd "$HERE/.." && pwd)/list-comments.sh"
TMP_RAW=$(mktemp -d)
trap 'rm -rf "$TMP_RAW"' EXIT
# Windows の git には C:/... の形のパスを渡す。ほかの OS ではそのまま使う
TMP_ROOT=$(cd "$TMP_RAW" && { pwd -W 2>/dev/null || pwd -P; })

pass=0
failn=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
ng() { failn=$((failn + 1)); printf 'NG   %s\n' "$1"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1 (want [$3] got [$2])"; fi; }
has() { if printf '%s' "$2" | grep -qF -- "$3"; then ok "$1"; else ng "$1 (出力に [$3] が無い)"; fi; }
hasnt() { if printf '%s' "$2" | grep -qF -- "$3"; then ng "$1 (出力に [$3] がある)"; else ok "$1"; fi; }

newcase() {
    R="$TMP_ROOT/repo-$1"
    OUT="$TMP_ROOT/out-$1"
    git init -q -b main "$R"
    git -C "$R" config user.email t@example.com
    git -C "$R" config user.name t
    git -C "$R" config core.autocrlf false
    cat >"$R/CLAUDE.md" <<'EOF'
# 見本

- ほかの決まりなので写さない
- コードのコメント(テストも含む)は、次の決まりで書く
  - 書くもの: そう作った理由
  - 書かないもの: 処理の言い換え
- 次の箇条なので写さない
EOF
    printf 'package a\n\n// 前からある説明\nfunc A() {}\n\n// 2つ目の説明\nfunc B() {}\n' >"$R/a.go"
    printf '// 動かす前の説明\nexport const a = 1;\nexport const b = 2;\nexport const c = 3;\nexport const d = 4;\n' >"$R/old.ts"
    git -C "$R" add -A
    git -C "$R" commit -q -m base
    git -C "$R" update-ref refs/remotes/origin/main HEAD
    git -C "$R" switch -q -c work
}
run() { (cd "$R" && bash "$SCRIPT" "$@" 2>&1); }
# 一覧に出たコメントを「パス:行」で、空白区切りの1行にする
found() { printf '%s\n' "$1" | sed -n 's/^  [0-9]*\. //p' | tr '\n' ' ' | sed 's/ $//'; }
material() { cat "$1"/comments-*.md; }

newcase none
printf 'export const x = 1;\n' >"$R/new.ts"
out=$(run --out "$OUT"); rc=$?
check "コメントが無ければ0件で終わる: 終了コード" "$rc" 0
has "コメントが無ければ0件で終わる: 件数" "$out" "審査するコメント: 0件"
check "コメントが無ければ材料のファイルを作らない" "$(find "$OUT" -name 'comments-*.md' | wc -l | tr -d ' ')" 0

newcase states
printf 'export const x = 1; // commit したもの\n' >"$R/committed.ts"
git -C "$R" add -A
git -C "$R" commit -q -m work
printf 'export const y = 1; // add しただけのもの\n' >"$R/staged.ts"
git -C "$R" add staged.ts
printf 'export const z = 1; // git に無いもの\n' >"$R/untracked.ts"
printf 'package a\n\n// 前からある説明\nfunc A() {}\n\n// 書き換えた説明\nfunc B() {}\n' >"$R/a.go"
mkdir -p "$R/日本語 の場所"
printf '#!/bin/sh\n# 空白のあるパス\n' >"$R/日本語 の場所/x.sh"
printf 'import { x } from "./committed";\n\n// テストの前提\nit("x", () => {});\n' >"$R/committed.test.ts"
out=$(run --out "$OUT")
check "commit の前後と、git に無いファイルと、テストのファイルのコメントが出る" "$(found "$out")" \
    "a.go:6 committed.test.ts:3 committed.ts:1 staged.ts:1 untracked.ts:1 日本語 の場所/x.sh:2"
has "件数が出る" "$out" "審査するコメント: 6件"

newcase move
git -C "$R" mv old.ts new.ts
printf 'package a\n\n// 2つ目の説明\nfunc B() {}\n\nfunc W() {\n\t// 前からある説明\n\tA()\n}\n' >"$R/a.go"
out=$(run --out "$OUT")
check "ファイルの改名と、場所と字下げだけの変更は出ない" "$(found "$out")" ""
printf 'package a\n\n// 前からある説明\nfunc A() {}\n\n// 2つ目の説明\nfunc B() {}\n\n// 2つ目の説明\nfunc C() {}\n' >"$R/a.go"
out=$(run --out "$OUT")
check "前からあるのと同じ文のコメントを足すと、足したほうが出る" "$(found "$out")" "a.go:9"

newcase shrink
printf 'package a\n\n// 1行目\n// 2行目\nfunc A() {}\n' >"$R/a.go"
git -C "$R" commit -q -am two
git -C "$R" update-ref refs/remotes/origin/main HEAD
printf 'package a\n\n// 1行目\nfunc A() {}\n' >"$R/a.go"
out=$(run --out "$OUT")
check "コメントの行を消しただけの変更も出る" "$(found "$out")" "a.go:3"
printf 'package a\n\nfunc A() {}\n' >"$R/a.go"
out=$(run --out "$OUT")
check "コメントをすべて消した変更は出ない" "$(found "$out")" ""

newcase base
printf 'export const x = 1; // 1つ目\n' >"$R/x.ts"
git -C "$R" add -A
git -C "$R" commit -q -m one
printf 'export const x = 1; // 1つ目\nexport const y = 1; // 2つ目\n' >"$R/x.ts"
out=$(run --out "$OUT" --base HEAD)
check "--base のコミットから変わったコメントだけが出る" "$(found "$out")" "x.ts:2"

newcase lang
cat >"$R/x.tsx" <<'EOF'
const url = "https://example.com/a"; // 1 末尾
const re = /[/]\/\/ x/g;
/* 3 囲み */
const t = `${ /* 4 式の中 */ 1 } // 文字列`;
export const V = () => (
    <div>
        {/* 7 JSX */}
        https://example.com/b
    </div>
);
EOF
cat >"$R/x.go" <<'EOF'
package x

//go:build linux
var s = "// 文字列" // 4 末尾
var r = '/' /* 5 囲み */
EOF
cat >"$R/x.sh" <<'EOF'
#!/usr/bin/env bash
echo "${#x} a#b $#" # 2 末尾
cat <<'IN'
# 4 ヒアドキュメント
IN
echo "a
# 7 引用符の中
"
EOF
printf 'a: 1 # 1 末尾\nb: "x#y"\nc: |\n  # 4 スクリプト\n  echo\n' >"$R/x.yaml"
printf 'resource "a" "b" {\n  x = "#no" # 2 末尾\n  // 3 行\n}\n' >"$R/x.tf"
printf 'SELECT 1; -- 1 末尾\n/* 2 囲み */\n' >"$R/x.sql"
printf 'FROM scratch\n# 2 行\nRUN true\n' >"$R/Dockerfile.x"
printf '<p>a</p>\n<!-- 2 囲み -->\n' >"$R/x.html"
printf 'a { color: #fff; } /* 1 末尾 */\n' >"$R/x.css"
printf '{\n  // 2 行\n  "a": "https://example.com"\n}\n' >"$R/x.jsonc"
cat >"$R/x.pl" <<'EOF'
my $x = $y // 1; # 1 末尾

=pod

説明

=cut
EOF
printf 'x\n# 2 種類の分からないファイル\n' >"$R/unknown.abc"
printf '# 見出し\n\n<!-- 文書のコメント -->\n' >"$R/doc.md"
printf 'a\0// b\n' >"$R/x.bin"
out=$(run --out "$OUT")
check "言語ごとに、コメントだけが出る" "$(found "$out")" \
    "Dockerfile.x:2 unknown.abc:2 x.css:1 x.go:3 x.go:4 x.go:5 x.html:2 x.jsonc:2 x.pl:1 x.pl:3 x.sh:2 x.sh:4 x.sh:7 x.sql:1 x.sql:2 x.tf:2 x.tf:3 x.tsx:1 x.tsx:3 x.tsx:4 x.tsx:7 x.yaml:1 x.yaml:4"
has "文字列の中の行には印が付く" "$(grep -A2 -F 'x.sh:4`' "$OUT/comments-1.md")" "文字列かヒアドキュメントの中にある"

newcase quotes
cat >"$R/x.tsx" <<'EOF'
const a = <p>it's</p>; // 1 JSX の文の '
switch (x) { case 1:// 2 コロンのすぐあと
}
const b = <p>a ` b</p>; // 4 JSX の文の `
const c = 1; // 5 その次の行
EOF
printf "a: don't # it's 1\nb: 'x # y'\nc: x's y # user's 3\n" >"$R/x.yaml"
printf "s/'//; # it's 1\ns/\"/x/; # say \"2\"\n" >"$R/x.pl"
printf "x = it's # user's 1\n" >"$R/Makefile"
printf '<script>\n  foo(); // 2 行の途中\n</script>\n' >"$R/x.html"
out=$(run --out "$OUT")
check "引用符の対を読み違えやすい行のコメントも出る" "$(found "$out")" \
    "Makefile:1 x.html:2 x.pl:1 x.pl:2 x.tsx:1 x.tsx:2 x.tsx:4 x.tsx:5 x.yaml:1 x.yaml:3"

newcase tight
cat >"$R/x.tsx" <<'EOF'
const a = <p>it's</p>; //1 空白の無い行末
switch (x) { case 1://2 コロンのすぐあと
}
const b = <p>it's</p>;/*4 囲み*/
const c = <a href='x'>https://example.com/c</a>;
EOF
cat >"$R/x.pl" <<'EOF'
if ($x) { f() }# 1
$x = "a"#2
my $n = $#a;
my $m = $#{$b};
EOF
printf 'a = 1#1\nb = [1]#2\n' >"$R/x.toml"
cat >"$R/x.sh" <<'EOF'
(# 1
true) &# 2
echo $# ${#a}
EOF
printf '<script>\n  foo();//2\n</script>\n<img src="//example.com/b">\n' >"$R/x.html"
printf 'a { b: url(//example.com/c) } // 1\n@d: 1;//2\n' >"$R/x.scss"
out=$(run --out "$OUT")
check "記号とくっついたコメントも出る" "$(found "$out")" \
    "x.html:2 x.pl:1 x.pl:2 x.scss:1 x.scss:2 x.sh:1 x.sh:2 x.toml:1 x.toml:2 x.tsx:1 x.tsx:2 x.tsx:4"

newcase crlf
printf 'const a = 1; // 前から\r\nconst b = 1;\r\n' >"$R/crlf.ts"
git -C "$R" add -A
git -C "$R" commit -q -m crlf
git -C "$R" update-ref refs/remotes/origin/main HEAD
printf 'const a = 1; // 前から\nconst b = 1; // 足した\n' >"$R/crlf.ts"
out=$(run --out "$OUT")
check "改行の種類だけの変更は出ない" "$(found "$out")" "crlf.ts:2"

newcase material
{
    for i in $(seq 1 30); do printf 'export const a%s = 1;\n' "$i"; done
    printf '// 続いた説明の1行目\n// 続いた説明の2行目\n'
    for i in $(seq 1 60); do printf 'export const b%s = 1;\n' "$i"; done
} >"$R/x.ts"
printf 'package a\n\n// 前からある説明\nfunc A() {}\n\n// 書き換えた説明\nfunc B() {}\n' >"$R/a.go"
printf '// Code generated by sqlc. DO NOT EDIT.\n\npackage gen\n\n// 生成された説明\nfunc GeneratedNeighbor() {}\n' >"$R/gen.go"
run --out "$OUT" >/dev/null
m=$(material "$OUT")
has "コメントの決まりが入る" "$m" "  - 書かないもの: 処理の言い換え"
hasnt "ほかの決まりは入らない: 前" "$m" "ほかの決まりなので写さない"
hasnt "ほかの決まりは入らない: 後" "$m" "次の箇条なので写さない"
has "続いた行のコメントは1件にまとまる" "$m" "x.ts:31-32"
has "前のコードが10行入る" "$m" "a21 = 1"
hasnt "前のコードは10行まで" "$m" "a20 = 1"
has "後のコードが25行入る" "$m" "b25 = 1"
hasnt "後のコードは25行まで" "$m" "b26 = 1"
has "コメントの行と足した行の印が付く" "$m" ">+    6| // 書き換えた説明"
has "変えていない行には印が付かない" "$m" "      7| func B() {}"
has "生成されたファイルであることが入る" "$m" "このファイルは、道具が生成した。"
hasnt "生成されたファイルでは前後のコードを入れない" "$m" "GeneratedNeighbor"
check "材料の見出しは、コメントと決まりだけである" "$(printf '%s\n' "$m" | grep -E '^#{1,2} ' | tr '\n' '|')" \
    "# 審査するコメント|## コメントの決まり|## コメント|"

newcase many
for i in $(seq 1 95); do printf 'export const a%s = 1; // 説明%s\n' "$i" "$i"; done >"$R/x.ts"
out=$(run --out "$OUT")
has "件数が多くても、すべて数える" "$out" "審査するコメント: 95件"
check "件数が多ければ、材料のファイルを分ける" "$([ "$(find "$OUT" -name 'comments-*.md' | wc -l)" -ge 3 ] && echo yes)" yes
check "分けたファイルに、すべての番号が1回ずつ入る" "$(material "$OUT" | sed -n 's/^### \([0-9]*\)\. .*/\1/p' | sort -n | tr '\n' ' ')" "$(seq 1 95 | tr '\n' ' ')"
check "どのファイルにも決まりが入る" "$(grep -lF '書かないもの: 処理の言い換え' "$OUT"/comments-*.md | wc -l)" "$(find "$OUT" -name 'comments-*.md' | wc -l)"
printf 'export const a = 1; // 説明\n' >"$R/x.ts"
run --out "$OUT" >/dev/null
check "同じフォルダに作り直すと、前の材料のファイルが残らない" "$(find "$OUT" -name 'comments-*.md' | wc -l | tr -d ' ')" 1

newcase after
printf 'export const a = 1; // 残す\nexport const b = 1; // 消す\nexport const c = 1; // 書き直す\n' >"$R/x.ts"
run --out "$OUT" >/dev/null
out=$(run --out "$OUT-2" --after "$OUT" --fixed 2,3); rc=$?
check "「消す」のコメントが残っていれば止まる: 終了コード" "$rc" 1
check "「消す」のコメントが残っていれば止まる: 一覧" "$(found "$out")" "x.ts:2 x.ts:3"
printf '\nexport const a = 1; // 残す\nexport const b = 1;\nexport const c = 1; // 書き直す\n' >"$R/x.ts"
out=$(run --out "$OUT-2" --after "$OUT" --fixed 2,3); rc=$?
check "1つでも残っていれば止まる" "$rc $(found "$out")" "1 x.ts:4"
printf '\nexport const a = 1; // 残す\nexport const b = 1;\nexport const c = 1; // 書き直した理由\n' >"$R/x.ts"
out=$(run --out "$OUT-2" --after "$OUT" --fixed 2,3); rc=$?
check "直したら、書き直したコメントだけが出る" "$rc $(found "$out")" "0 x.ts:4"
has "番号は前の回の続きになる" "$out" "  4. x.ts:4"
printf 'export const a = 1; // 残す\nexport const b = 1;\nexport const c = 1; // 消す\n' >"$R/x.ts"
out=$(run --out "$OUT-3" --after "$OUT-2" --fixed 4); rc=$?
check "前の回に「消す」と判定された文が戻れば止まる" "$rc $(found "$out")" "1 x.ts:3"
printf 'export const a = 1; // 残す\nexport const b = 1;\nexport const c = 1;\n' >"$R/x.ts"
out=$(run --out "$OUT-3" --after "$OUT-2" --fixed 4); rc=$?
check "すべて直したら0件で終わる" "$rc $(found "$out")" "0 "

newcase bad
run >/dev/null; check "--out が無ければ終了コード3" "$?" 3
run --out "$OUT" --fixed 1 >/dev/null; check "--after の無い --fixed は終了コード3" "$?" 3
run --out "$OUT" --unknown 1 >/dev/null; check "知らない引数は終了コード3" "$?" 3
run --out "$OUT" --base no-such >/dev/null; check "無いコミットは終了コード3" "$?" 3
run --out "$OUT" --after "$OUT-none" >/dev/null; check "前の一覧が無ければ終了コード3" "$?" 3
run --out "$OUT" >/dev/null
run --out "$OUT-2" --after "$OUT" --fixed 9 >/dev/null; check "前の一覧に無い番号は終了コード3" "$?" 3
printf '# 見本\n' >"$R/CLAUDE.md"
out=$(run --out "$OUT"); check "コメントの決まりを読めなければ終了コード3" "$?" 3
has "読めなかったものが出る" "$out" "コードのコメント"
git -C "$R" update-ref -d refs/remotes/origin/main
run --out "$OUT" >/dev/null; check "origin/main が無ければ終了コード3" "$?" 3

printf '\n%d ok / %d NG\n' "$pass" "$failn"
[ "$failn" -eq 0 ]
