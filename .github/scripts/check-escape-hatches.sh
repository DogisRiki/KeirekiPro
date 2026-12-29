#!/usr/bin/env bash
# =====================================================================
# 逃げ道封鎖チェック(guardrails CI から実行)
#
# 「見かけの合格」を作る変更を機械的に拒否する。
#   2. frontend のテストを飛ばす書き方(skip only skipIf runIf todo fails fixme など)の追加と、
#      Go のテストの t.Skip / t.SkipNow / t.Skipf 追加
#   3. @ts-ignore / @ts-expect-error / @ts-nocheck の追加
#   4. lint の検査を外す注釈(oxlint-disable と eslint-disable)の追加と、frontend のカバレッジの
#      集計から外す注釈(v8 ignore など)の追加と、Go の //nolint と // coverage-ignore の追加
#   5. 既存テストのアサーション変更・削除(PR本文に Test-Change-Justification: が無ければ赤。
#      frontend のユニットテスト .test. とE2E .spec. と、backend の Go のテスト _test.go が対象)
#   6. ゲート隣接ファイルの変更(リポジトリ所有者のApproveが無ければ赤。
#      CODEOWNERSの必須レビューと二重の防御。品質チェックが何を調べるかを決めるファイルと、
#      Go 版のコード生成の設定を含む。frontend/package.json と docker/terraform/Dockerfile と
#      backend/go.mod は、依存の版のほかの欄や行が変わったときだけ赤にする。この3つは CODEOWNERS の
#      承認の対象にしない。
#      ワークフロー、スキル、フックと、それらが呼び出すスクリプトは、一部だけを赤にする。
#      外部のアクションは、今は使っていない配布元かコミットを足したときに赤にする)
#   7. 検査から一部を外す注釈の追加と、依存を別の部品に差し替える書き方への変更
#      (リポジトリ所有者のApproveが無ければ赤)
#      - checkov と tflint の注釈(terraform/ の下)、gitleaks の注釈(すべてのファイル)、
#        書式の検査を外す注釈(oxfmt-ignore と prettier-ignore。frontend/src/ の下)。
#        道具が読まないファイルの注釈は何も外さないので見ない
#      - frontend/package.json の依存の版の欄を、npm の公開の場所にある同じ名前の部品の版の
#        ほかを指す書き方(npm: で別の名前を指す書き方、github: や file: などの指定、URL)に変える変更
#      - backend/go.mod の、部品を別の部品か手元のフォルダに差し替える replace を足すか、差し替え先を変える変更
#
# 差分の読み方について:
#   ファイル名は `git diff -z --name-only` でNUL区切りの生のパスとして取得し、
#   行の抽出はファイルごとに `git diff` を回して行う。
#
#   `diff --git a/X b/X` のヘッダ行を空白で分割してファイル名を取り出す方式は使わない。
#   その方式では、空白を含むパスでフィールドがずれ、非ASCIIを含むパスでは
#   Gitの既定(core.quotepath=true)によりパスが引用符と8進エスケープに変換されるため、
#   どちらもパスの正規表現に一致せず「検知0件」のまま緑になる。エラーは出ない。
#   検査が静かに素通りする形になるため、ファイル名を解析しない形にしてある。
#
#   -z はこの引用そのものを無効にする。開発機に core.quotepath=false が設定されていると
#   手元では正しく動いて見えるため、この違いはCIでのみ現れる。
#
#   リネームの扱い: --no-renames で、名前を変えたファイルを、元のファイルの削除と新しい
#   ファイルの追加として扱う。元のパスと新しいパスの両方を調べ、元の全行が削除行として、
#   新しい全行が追加行として現れる。つまり、内容を変えていなくても、次の変更は赤になる。
#     - 既にハッチを含むファイルを動かす変更。ハッチが残ったままのファイルを動かすときに
#       精算を求めるのは、この検査の趣旨に沿う
#     - アサーションを含むテストを動かす変更。PR本文に理由があれば通る
#     - ゲート隣接ファイルを動かす変更。所有者のApproveがあれば通る
#   どれにも当たらないファイルのリネームは通る。
#
#   行の抽出には --text を付け、.gitattributes で差分を出さない指定があるファイルも調べる。
#
# 環境変数:
#   PR_BODY        : PR本文(5の理由記載チェックに使用)
#   OWNER_APPROVED : "true" なら所有者Approve済み(6の判定に使用)
#
# テスト: .github/scripts/tests/test-check-escape-hatches.sh
# 使い方: check-escape-hatches.sh <base_sha> <head_sha>
# =====================================================================
set -euo pipefail

BASE_SHA="${1:?base sha required}"
HEAD_SHA="${2:?head sha required}"
PR_BODY="${PR_BODY:-}"
OWNER_APPROVED="${OWNER_APPROVED:-false}"

MERGE_BASE=$(git merge-base "$BASE_SHA" "$HEAD_SHA")

# 変更ファイルの一覧。NUL区切りで受けるため、空白も非ASCIIもそのまま扱える。
#
# プロセス置換の中のコマンドの失敗は set -e に拾われず、mapfile は空配列のまま
# 正常終了する。そのままだと「変更ファイル0件 = 検知0件 = 緑」になり、
# この検査が塞ごうとしている fail-open そのものを作ってしまう。
# 末尾に番兵を付けて、git diff が最後まで成功したことをこの場で確認する。
CHANGED_FILES=()
mapfile -d '' -t CHANGED_FILES < <(
    git diff -z --name-only --no-renames "$MERGE_BASE" "$HEAD_SHA" && printf '__GIT_DIFF_OK__\0'
)
if [ "${#CHANGED_FILES[@]}" -eq 0 ] || [ "${CHANGED_FILES[-1]}" != "__GIT_DIFF_OK__" ]; then
    echo "::error::git diff --name-only が失敗しました。検査が素通りするのを防ぐため停止します。"
    exit 1
fi
unset 'CHANGED_FILES[-1]'

violations=0

report() {
    violations=$((violations + 1))
    echo "::error::[$1] $2"
    {
        echo "### :no_entry: $1"
        echo ""
        echo '```'
        echo "$2"
        echo '```'
    } >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
}

# 指定した符号の行を「ファイル名: 行」形式で抽出する。
# sign が + なら追加行、- なら削除行。
#
# ヘッダ行(--- a/x, +++ b/x)は最初のハンク(@@)より必ず前に出るため、
# @@ 以降だけを走査すれば除外できる。符号の重なりで判定すると、
# 中身が -- や ++ で始まる行(例: 削除された `--i;`)を取りこぼす。
#
# pathspec に :(literal) を付けるのは、ファイル名に * や [ が含まれる場合に
# Gitがグロブとして解釈するのを防ぐため。
diff_lines_for() {
    local sign="$1" pat="$2" f
    for f in ${CHANGED_FILES[@]+"${CHANGED_FILES[@]}"}; do
        [[ "$f" =~ $pat ]] || continue
        git diff --text --no-ext-diff --no-textconv --no-renames --unified=0 \
            "$MERGE_BASE" "$HEAD_SHA" -- ":(literal)$f" |
            SIGN="$sign" FNAME="$f" awk '
                BEGIN { sign = ENVIRON["SIGN"]; name = ENVIRON["FNAME"] }
                /^@@/ { inhunk = 1; next }
                /^diff --git / { inhunk = 0; next }
                inhunk && substr($0, 1, 1) == sign {
                    print name ": " substr($0, 2)
                }
            '
    done
}

added_lines_for() {
    diff_lines_for '+' "$1"
}

removed_lines_for() {
    diff_lines_for '-' "$1"
}

changed_files=$(printf '%s\n' ${CHANGED_FILES[@]+"${CHANGED_FILES[@]}"})

# 拡張子は、tsc、oxlint、Vitest、Playwright がコードとして読めるものをすべて並べる
frontend_code_pattern='^frontend/.*\.[cm]?[jt]sx?$'
frontend_code=()
for f in ${CHANGED_FILES[@]+"${CHANGED_FILES[@]}"}; do
    [[ "$f" =~ $frontend_code_pattern ]] || continue
    frontend_code+=("$f")
done
if ! found=$(perl "$(dirname "$0")/find-skipped-frontend-tests.pl" "$MERGE_BASE" "$HEAD_SHA" \
    ${frontend_code[@]+"${frontend_code[@]}"}); then
    echo "::error::find-skipped-frontend-tests.pl が失敗しました。検査が素通りするのを防ぐため停止します。"
    exit 1
fi
if [ -n "$found" ]; then
    report "テストの skip/only 追加" "$found"
fi

# t.Skip / t.SkipNow / t.Skipf を見つける。受け手の名前は t に限らない(tb や b、
# テストの外の助けの関数から呼ぶ形もある)ため、.Skip の呼び出しの形で見る。
# _test.go に限らないのは、Docker が無いときに飛ばす助けの関数を、テストの外の
# .go のファイルに置けるためである
found=$(added_lines_for '^backend/.*\.go$' | grep -E '\.Skip(Now|f)?[[:space:]]*\(' || true)
if [ -n "$found" ]; then
    report "Go のテストの飛ばしの追加" "$found"
fi

# tsc は @ts-nocheck の大文字と小文字を区別しない
found=$(added_lines_for "$frontend_code_pattern" | grep -iE '@ts-ignore|@ts-expect-error|@ts-nocheck' || true)
if [ -n "$found" ]; then
    report "TypeScript 型チェック抑止の追加" "$found"
fi

# oxlint は、自分の名前の oxlint-disable の注釈と、ESLint と同じ名前の eslint-disable の注釈の
# 両方を読み、その箇所の検査を外す。-line と -next-line の形も、同じ文字で見つかる
found=$(added_lines_for '^frontend/src/.*\.[cm]?[jt]sx?$' | grep -E '(oxlint|eslint)-disable' || true)
if [ -n "$found" ]; then
    report "lint の検査を外す注釈の追加" "$found
例外が必要な場合はコードの注釈ではなく frontend/.oxlintrc.json(所有者承認必須)へ理由付きで定義してください。"
fi

# カバレッジの集計に使う ast-v8-to-istanbul は、istanbul v8 c8 node:coverage のどれかと ignore の間に、
# 空白をいくつ書いても、全角の空白や改行を書いても、その箇所を集計から外す。
# 行ごとの検索では、改行をはさんだ注釈を見落とすので、ファイルの全体を読む。
# 使い方: added_coverage_ignores <ファイル>...
# 足した行にかかる注釈を「ファイル名: 行」の形で出す。git が失敗したら0以外で終わる
added_coverage_ignores() {
    MERGE_BASE="$MERGE_BASE" HEAD_SHA="$HEAD_SHA" perl -e '
        use strict;
        use warnings;
        use Encode ();

        sub git {
            open my $pipe, "-|", "git", @_ or die "git $_[0]: $!\n";
            binmode $pipe;
            my $output = do { local $/; <$pipe> };
            close $pipe or die "git $_[0] が失敗しました\n";
            return defined $output ? $output : "";
        }

        for my $file (@ARGV) {
            my $diff = git("diff", "--text", "--no-ext-diff", "--no-textconv", "--no-renames", "--no-color",
                "--unified=0", $ENV{MERGE_BASE}, $ENV{HEAD_SHA}, "--", ":(literal)$file");
            my (%added, %joined);
            while ($diff =~ /^@@ -\S+ \+(\d+)(?:,(\d+))? @@/mg) {
                my ($start, $count) = ($1, defined $2 ? $2 : 1);
                $added{$_} = 1 for $start .. $start + $count - 1;
                # 行を消しただけの箇所では、消した行の前と後ろの行がつながって注釈になることがある
                $joined{$start} = 1 if $count == 0;
            }
            next unless %added || %joined;
            # 消したファイルを git show に渡すと、失敗して検査の全体が止まる
            next if git("ls-tree", $ENV{HEAD_SHA}, "--", ":(literal)$file") eq "";

            my $source = git("show", "$ENV{HEAD_SHA}:$file");
            my @lines = split /\n/, $source, -1;
            my $text = Encode::decode("UTF-8", $source);
            my %found;
            while ($text =~ /(?:istanbul|[cv]8|node:coverage)[\s\x{FEFF}]+ignore/g) {
                my ($from, $to) = ($-[0], $+[0]);
                my $first = 1 + (substr($text, 0, $from) =~ tr/\n//);
                my $last = 1 + (substr($text, 0, $to) =~ tr/\n//);
                next unless grep({ $added{$_} } $first .. $last) || grep({ $joined{$_} } $first .. $last - 1);
                $found{$_} = 1 for $first .. $last;
            }
            print "$file: $lines[$_ - 1]\n" for sort { $a <=> $b } keys %found;
        }
    ' "$@"
}
if ! found=$(added_coverage_ignores ${frontend_code[@]+"${frontend_code[@]}"}); then
    echo "::error::カバレッジの集計から外す注釈を調べられませんでした。検査が素通りするのを防ぐため停止します。"
    exit 1
fi
if [ -n "$found" ]; then
    report "カバレッジの集計から外す注釈の追加" "$found
例外が必要な場合はコードの注釈ではなく frontend/vite.config.ts(所有者承認必須)の coverage.exclude へ理由付きで定義してください。"
fi

# //nolint は golangci-lint の検査を外す。// coverage-ignore は go-test-coverage の
# カバレッジの計算からその関数やブロックを外す。どちらも、コメントの後ろの空白の有無を問わずに見る
found=$(added_lines_for '^backend/.*\.go$' | grep -E '//[[:space:]]*(nolint|coverage-ignore)' || true)
if [ -n "$found" ]; then
    report "Go の検査の外しの追加" "$found
例外が必要な場合はコードのコメントではなく backend/.golangci.yml か backend/.testcoverage.yml(所有者承認必須)へ理由付きで定義してください。"
fi

ts_asserts=$(removed_lines_for '^frontend/.*\.(test|spec)\.[cm]?[jt]sx?$' | grep -E '\bexpect\s*\(' || true)
# backend の Go のテストは、期待する値との比べを if の条件に書き、合わないときに t.Errorf などで
# 失敗させる。そのため、次の3つの行を見る。
#   - テストを失敗させる行(t.Error t.Errorf t.Fatal t.Fatalf t.Fail t.FailNow)。
#     受け手の名前は t に限らない(tb や b もある)ため、呼び出しの形で見る
#   - if の条件の行
#   - 確かめをまとめた関数(assertBody や wantRows など)を呼ぶ行と、assert. require. の行
# ファイルの名前にこれらの文字があっても当たらないように、「ファイル名: 」のあとの中身だけを見る。
# LC_ALL=C は、UTF-8 として読めない文字のある行でも .* を当てるために付ける
go_assert='\.(Error|Errorf|Fatal|Fatalf|Fail|FailNow)[[:space:]]*\('
go_assert+='|\bif[[:space:]]'
go_assert+='|\b(assert|check|expect|require|verify|want)[A-Z0-9][A-Za-z0-9_]*[[:space:]]*\('
go_assert+='|\b(assert|require)\.'
go_asserts=$(removed_lines_for '^backend/.*_test\.go$' | LC_ALL=C grep -E "_test\.go: .*(${go_assert})" || true)
asserts="$ts_asserts${ts_asserts:+${go_asserts:+$'\n'}}$go_asserts"
if [ -n "$asserts" ]; then
    if ! grep -q 'Test-Change-Justification:' <<<"$PR_BODY"; then
        report "既存テストのアサーション変更・削除" "アサーションを含む行の変更・削除が検出されました。意図的な変更であれば PR 本文に「Test-Change-Justification: <理由>」を記載してください。
${asserts}"
    else
        echo "アサーション変更を検出しましたが、PR本文に Test-Change-Justification: の記載があるため通過します。" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
    fi
fi

# 品質チェックが何を調べるかを決めるファイルを、ここに漏れなく並べる。
# .github/CODEOWNERS とルートの CLAUDE.md の「人間の承認が必要な変更」にも、同じファイルを並べてある。
#
# 設定のファイルは、今は無い別の名前でも置ける。道具は、決まった名前の順に探して最初に
# 見つけたファイルを読むか、調べるファイルに近い場所のファイルを読むため、別の名前や
# 下のフォルダに新しく置いた設定が、今の設定より先に読まれることがある。
# そのため、今あるファイルの名前だけでなく、道具が読む名前を広く並べる。
#   - vitest は vitest.config.* を vite.config.* より先に読み、vite は vite.config.js を
#     vite.config.ts より先に読む
#   - oxlint は、調べるファイルに近いフォルダの .oxlintrc.json などを読む。
#     型の情報を使う oxlint の検査は、調べるファイルに近いフォルダの tsconfig.json を読む
#   - make は、GNUmakefile と makefile を Makefile より先に読む
#   - go は、今のフォルダか上のフォルダの go.work と、go.mod の隣の vendor があると、
#     go.mod に書いた版の代わりに、そこに書いた場所のコードを使う。
#     下のフォルダに go.mod があると、./... の対象からそのフォルダを外す
# Go 版の品質チェックとコード生成の設定は、ファイルの名前で完全に一致させる($ で終える)。
# .testcoverage.yml に除外を足す変更も、ここで所有者の承認を求める
gate_patterns=(
    '\.github/'
    '\.claude/'
    # 秘密の情報の検査(gitleaks)から外す一覧と、検査の規則
    '\.gitleaks(ignore|\.toml)$'
    # frontend の lint(oxlint)の設定と、lint の対象から外すファイルの一覧
    'frontend/(.*/)?\.oxlintrc\.jsonc?$'
    'frontend/(.*/)?oxlint\.config\.m?ts$'
    'frontend/\.eslintignore$'
    # frontend の単体テストとカバレッジ・E2E の設定
    'frontend/(vite|vitest)\.config\.[^/]+$'
    'frontend/vitest\.workspace\.[^/]+$'
    'frontend/playwright\.config\.[^/]+$'
    # frontend の型チェックと書式チェック(oxfmt)の設定と、書式の対象から外すファイルの一覧
    'frontend/(.*/)?tsconfig[^/]*\.json$'
    'frontend/(.*/)?\.oxfmtrc\.jsonc?$'
    'frontend/(.*/)?oxfmt\.config\.m?ts$'
    'frontend/\.prettierignore$'
    '(frontend/(.*/)?)?\.editorconfig$'
    # frontend の変異テスト(stryker)の設定
    'frontend/\.?stryker\.conf[^/]*$'
    # frontend の API の型と関数を作る道具(orval)の設定。作り直しの検査が、作ったファイルを比べる
    'frontend/orval\.config\.[^/]+$'
    # backend の Go 版の品質チェックとコード生成の設定
    'backend/(GNUmakefile|[Mm]akefile|\.golangci\.yml|\.testcoverage\.yml|\.gremlins\.yaml|api/oapi-codegen\.yaml|sqlc\.yaml)$'
    '(backend/)?go\.work(\.sum)?$'
    # シンボリックリンクの vendor は、下のファイルではなく vendor の名前だけが一覧に出る
    'backend/vendor(/|$)'
    'backend/.+/go\.mod$'
    # terraform の静的検査(checkov と tflint)の設定と、checkov の既知の指摘の一覧
    'terraform/(.*/)?\.checkov\.ya?ml$'
    'terraform/(.*/)?\.tflint\.hcl$'
    'terraform/\.checkov\.baseline$'
)
gate_pattern="^($(
    IFS='|'
    echo "${gate_patterns[*]}"
))"
# ワークフロー、スキル、フックと、それらが呼び出すスクリプトは、gate-weakening が、検査を弱める変更だけを
# 所有者の承認まで止める。owned_pattern のファイルは、その中でも、いつも承認を求める。
# CODEOWNERS と同じ範囲にする。食い違いは test-check-escape-hatches.sh が見つける
unowned_pattern='^(\.claude/(skills|hooks|scripts)|\.github/(workflows|scripts|actions))/'
owned_patterns=(
    # 書き換えの見張りのプログラム
    '\.claude/scripts/gate-guard/'
    # 本番に出すワークフロー
    '\.github/workflows/(release|backend-deploy|frontend-deploy|frontend-rollback|terraform-apply)\.yaml$'
    # 承認の代わりに合否を決めるものと、どの PR に承認が要るかを決めるもの
    '\.github/workflows/(gate-guard|gate-canary|checks-ran-status|pre-merge-check|dependency-gate)\.yaml$'
    '\.github/scripts/(gate-weakening\.pl|check-gate-weakening\.sh|check-checks-ran\.sh|checks-ran-status\.sh|rerun-approval-gated\.sh|check-owner-approval\.sh|gate-canary(-create)?\.sh|status-check-runs\.sh)$'
    '\.github/scripts/check-(escape-hatches|screen-files|dependency-additions)\.sh$'
    '\.github/scripts/(lib-ci-tool-versions\.sh|find-skipped-frontend-tests\.pl)$'
)
owned_pattern="^($(
    IFS='|'
    echo "${owned_patterns[*]}"
))"
gate_files=$(
    {
        grep -E "$gate_pattern" <<<"$changed_files" | grep -vE "$unowned_pattern"
        grep -E "$owned_pattern" <<<"$changed_files"
    } || true
)

# 一部の欄や行だけが品質チェックを決めるファイル。
# 依存の版を上げる変更(Dependabot の PR など)は、ルートの CLAUDE.md の決まりで
# 所有者の承認の対象外にしてあるので、版の欄や行のほかが変わったときだけ承認を求める。
# base と head のどちらかで中身を読めないとき(ファイルの追加・削除、JSON として読めない)は、
# 変わったものとして承認を求める(読めないことを理由に素通りさせない)。
show_at() {
    git show "$1:$2"
}

# frontend/package.json: CI は scripts の欄のコマンド(pnpm run format / lint / coverage / build)で
# 品質チェックを動かす。
# 依存の版の欄(dependencies など)と packageManager を除いた残りを比べる
package_json_settings() {
    show_at "$1" frontend/package.json |
        jq -S 'del(.dependencies, .devDependencies, .optionalDependencies, .peerDependencies, .packageManager)'
}

# docker/terraform/Dockerfile: CI の terraform の静的検査は、このファイルで作ったイメージの
# tflint と checkov を動かす。FROM の行のイメージのタグと digest を除いた残りを比べる。
# イメージの名前を変える変更は、承認を求める
# awk のプログラムの中の $1 と $i は awk の変数であり、シェルに展開させない。
# shellcheck disable=SC2016
dockerfile_without_versions() {
    show_at "$1" docker/terraform/Dockerfile |
        awk '
            toupper($1) == "FROM" {
                for (i = 2; i <= NF; i++) {
                    if (substr($i, 1, 2) == "--") continue
                    sub(/@sha256:[0-9a-f]+$/, "", $i)
                    sub(/:[^:\/]*$/, "", $i)
                    break
                }
            }
            { print }
        '
}

# backend/go.mod の行を、語に分けた JSON の配列にして、1行に1つずつ出す。
# ( ) で囲んだ形の行は、( の前の語を先頭に付け、1行で書いた形とそろえる。コメントと空の行は出さない。
# 字句の分け方は Go の golang.org/x/mod/modfile に合わせてある。
# シンボリックリンクを読めないものとして扱うのは、git show が中身でなくリンク先のパスを返すためである。
go_mod_rows() {
    [[ "$(git ls-tree "$1" -- backend/go.mod)" == 100* ]] || return 1
    show_at "$1" backend/go.mod | jq -Rrs '
        def tokens:
            [match("//.*|\"(\\\\.|[^\"\\\\])*\"|`[^`]*`|[(),\\[\\]{}]|((?!//)[^ \t\r(),\\[\\]{}])+"; "g").string
             | select(startswith("//") | not)];
        reduce (split("\n")[] | tokens | select(length > 0)) as $t ({block: null, rows: []};
            if .block != null then
                if $t[0] == ")" then .block = null
                else .rows += [.block + $t] end
            elif $t[-1] == "(" then .block = $t[:-1]
            else .rows += [$t] end)
        | .rows[]
        | @json
    '
}

# backend/go.mod: tool の行は make check が動かす道具を、ignore の行は ./... の対象から外すフォルダを決める。
# 依存と Go の版の行を除いた残りを比べる。
# replace の行は、下の go_mod_substitutes が、版だけを上げる変更を分けて調べるので、ここでは除く
go_mod_settings() {
    go_mod_rows "$1" | jq -r '
        select(
            (length == 2 and .[0] == "go" and (.[1] | test("^[0-9]")))
            or (length == 2 and .[0] == "toolchain" and (.[1] | test("^go[0-9][0-9a-z.]*$")))
            or (length == 3 and (.[0] == "require" or .[0] == "exclude") and (.[2] | test("^v[0-9]")))
            or .[0] == "replace"
            | not)
        | @json
    '
}

# ワークフローと共通の手順が使う、外部のアクションの一覧(<配布元>@<コミット>)。
# アクションは、ワークフローに渡した鍵と権限で動き、公開から72時間待つ検査の対象でもないので、
# 今は使っていない配布元かコミットを足すときは承認を求める。
# 同じリポジトリの中を指す $/ の書き方は外す。git grep の終了コード1は、1つも無いことを表す
external_actions() {
    local uses lock
    uses=$(git grep -hoE "uses[\"']?[[:space:]]*:[[:space:]]*[^[:space:]#,}]*" "$1" -- \
        '.github/workflows/*.yml' '.github/workflows/*.yaml' '.github/actions/') || [ $? -eq 1 ] || return 2
    lock=$(git grep -hoE '[A-Za-z0-9._-]+/[A-Za-z0-9._/-]+@[0-9a-f]{40}' "$1" -- \
        .github/workflows/actions.lock) || [ $? -eq 1 ] || return 2
    printf '%s\n%s\n' "$uses" "$lock" |
        sed -E "s/^uses[\"']?[[:space:]]*:[[:space:]]*\$/(次の行に書いた名前)/; s/^uses[\"']?[[:space:]]*:[[:space:]]*//; s/[\"']//g" |
        { grep -vE '^(\$/|$)' || true; } | LC_ALL=C sort -u
}

# 使い方: partial_changed <中身を取り出す関数>
# base と head で取り出した中身が違うか、どちらかを取り出せなければ 0(承認が要る)を返す
partial_changed() {
    local before after
    before=$("$1" "$MERGE_BASE" 2>/dev/null) || return 0
    after=$("$1" "$HEAD_SHA" 2>/dev/null) || return 0
    [ "$before" != "$after" ]
}

if grep -qxF 'frontend/package.json' <<<"$changed_files" &&
    partial_changed package_json_settings; then
    gate_files="${gate_files:+$gate_files
}frontend/package.json(依存の版の欄と packageManager のほかの欄)"
fi
if grep -qxF 'docker/terraform/Dockerfile' <<<"$changed_files" &&
    partial_changed dockerfile_without_versions; then
    gate_files="${gate_files:+$gate_files
}docker/terraform/Dockerfile(FROM の行のイメージの版のほかの行)"
fi
if grep -qxF 'backend/go.mod' <<<"$changed_files" &&
    partial_changed go_mod_settings; then
    gate_files="${gate_files:+$gate_files
}backend/go.mod(依存と Go の版のほかの行)"
fi

if grep -qE '^\.github/(workflows|actions)/' <<<"$changed_files"; then
    if actions_before=$(external_actions "$MERGE_BASE") && actions_after=$(external_actions "$HEAD_SHA"); then
        new_actions=$(LC_ALL=C comm -13 <(printf '%s\n' "$actions_before") <(printf '%s\n' "$actions_after") | grep . || true)
    else
        new_actions="(読めませんでした)"
    fi
    if [ -n "$new_actions" ]; then
        gate_files="${gate_files:+$gate_files
}今は使っていない外部のアクション: ${new_actions//$'\n'/, }"
    fi
fi

if [ -n "$gate_files" ]; then
    if [ "$OWNER_APPROVED" != "true" ]; then
        report "ゲート設定ファイルの変更(所有者未承認)" "以下のゲート設定ファイルが変更されています。リポジトリ所有者のApproveレビュー後にこのチェックは緑になります。
$gate_files"
    else
        echo "ゲート設定ファイルの変更は所有者Approve済みのため通過します。" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
    fi
fi

# 検査から一部を外す注釈と、依存を別の部品に差し替える書き方は、
# どちらも、品質チェックの設定のファイルを変えずに、検査の対象を変えられる書き方である。
# 注釈は足した行だけを見る。注釈を消す変更は検査を厳しくするので、承認を求めない
approval_items=""
add_approval_item() { # <見出し> <見つけた行>
    [ -n "$2" ] || return 0
    approval_items+="[$1]"$'\n'"$2"$'\n'
}

# checkov は checkov:skip= の注釈(古い名前の bridgecrew:skip= も読む)で、tflint は
# tflint-ignore と tflint-ignore-file の注釈で、その箇所の検査を外す。どちらも terraform/ を調べる
add_approval_item "checkov の検査を外す注釈" \
    "$(added_lines_for '^terraform/' | grep -iE '(checkov|bridgecrew):skip' || true)"
add_approval_item "tflint の検査を外す注釈" \
    "$(added_lines_for '^terraform/' | grep -iE 'tflint-ignore' || true)"
# gitleaks は、gitleaks:allow を書いた行を、秘密の情報の検査から外す。
# gitleaks はリポジトリのすべてのファイルを調べるので、すべてのファイルで見る
add_approval_item "gitleaks の検査を外す注釈" \
    "$(added_lines_for '' | grep -iE 'gitleaks:allow' || true)"
# oxfmt は、自分の名前の oxfmt-ignore の注釈と、Prettier と同じ名前の prettier-ignore の注釈の
# 両方を読み、書いた次の箇所を書式の検査から外す。-start の形と、Markdown の
# <!-- oxfmt-ignore --> も同じ文字で見つかる。CI の oxfmt は frontend/src/ を調べる
add_approval_item "書式の検査を外す注釈" \
    "$(added_lines_for '^frontend/src/' | grep -iE '(oxfmt|prettier)-ignore' || true)"

# frontend/package.json の依存の版の欄のうち、npm の公開の場所にある同じ名前の部品の版を
# 指さない書き方を、欄と依存の名前と指す先の組にして、1行に1つずつ出す。
# 指す先は、npm: で名前を指す書き方で版が普通の書き方なら、その名前にする。
# 指す名前を変えずに版だけを上げる変更を、承認なしで通すためである。
# ほかの書き方(github: file: link: workspace: catalog:、git の指定、URL、ファイルの名前、
# 利用者/リポジトリの形)は、書いた文字をそのまま指す先にし、少しでも変われば承認を求める
package_json_substitutes() {
    show_at "$1" frontend/package.json | jq -r '
        # 普通の版の書き方: 版の範囲(^1.2.3、>=1 <2、1.x || 2 など)と、latest などの名札。
        # . で始まる書き方と、.tgz と .tar と .tar.gz で終わる書き方は、ファイルを指すので除く
        def plain:
            type == "string"
            and test("^[0-9A-Za-z.^~<>=|*+ -]*$")
            and (test("^[.]") | not)
            and (test("[.](tgz|tar|tar[.]gz)$"; "i") | not);
        def target($name):
            if type != "string" then tojson
            elif plain then $name
            elif test("^npm:(@[^@/]+/)?[^@/]+(@.*)?$") then
                capture("^npm:(?<n>(@[^@/]+/)?[^@/]+)(@(?<v>.*))?$") as $m
                | if (($m.v // "") | plain) then $m.n else . end
            else . end;
        ["dependencies", "devDependencies", "optionalDependencies", "peerDependencies"][] as $field
        | (.[$field] // {}) | to_entries[]
        | .key as $name
        | (.value | target($name)) as $to
        | select($to != $name)
        | [$field, $name, $to] | @json
    '
}

# backend/go.mod の replace のうち、部品を別の部品か手元のフォルダに差し替えるものを、1行に1つずつ出す。
# 差し替え先の版を出さないのは、差し替え先を変えずに版だけを上げる変更を、承認なしで通すためである。
# 差し替え先が同じ名前の部品のときは、版を選ぶだけなので出さない。
# 差し替える部品の版を出すのは、版を変えると、差し替えの効いていなかった版が差し替わるためである。
# 決まった形に当たらない replace の行も、見落とさないように、そのまま出す。
go_mod_substitutes() {
    go_mod_rows "$1" | jq -r '
        def unquote: if test("^\"[^\"\\\\]*\"$") then .[1:-1] else . end;
        select(.[0] == "replace") | .[1:]
        | . as $row
        | (if .[1] == "=>" then 1 else 2 end) as $arrow
        | (length - $arrow) as $rest
        | if .[$arrow] == "=>" and ($rest == 2 or $rest == 3) then
            (.[0] | unquote) as $from
            | (.[$arrow + 1] | unquote) as $to
            | select($rest == 2 or $from != $to)
            | [$from, (if $arrow == 2 then .[1] | unquote else "" end), $to]
          else $row end
        | @json
    '
}

# 使い方: add_new_substitutes <ファイル> <差し替えを取り出す関数>
# base に無く head にある差し替えを、承認を求める変更に足す
add_new_substitutes() {
    local file="$1" extract="$2" heading="$1 の依存を別の部品に差し替える書き方" before after
    grep -qxF "$file" <<<"$changed_files" || return 0
    # head で読めないときは、読めないことを理由に素通りさせず、承認を求める。
    # base で読めないとき(ファイルを足す PR など)は、head の差し替えをすべて新しいものとして扱う
    if ! after=$("$extract" "$HEAD_SHA" 2>/dev/null); then
        add_approval_item "$heading" "$file の依存の書き方を読めませんでした"
        return 0
    fi
    before=$("$extract" "$MERGE_BASE" 2>/dev/null) || before=""
    add_approval_item "$heading" "$(LC_ALL=C comm -13 \
        <(printf '%s\n' "$before" | LC_ALL=C sort -u) \
        <(printf '%s\n' "$after" | LC_ALL=C sort -u) | grep . || true)"
}

add_new_substitutes frontend/package.json package_json_substitutes
add_new_substitutes backend/go.mod go_mod_substitutes

if [ -n "$approval_items" ]; then
    if [ "$OWNER_APPROVED" != "true" ]; then
        report "検査から外す注釈と依存の差し替え(所有者未承認)" "以下の行は、品質チェックの対象から一部を外すか、依存を別の部品に差し替えます。リポジトリ所有者のApproveレビュー後にこのチェックは緑になります。
$approval_items"
    else
        echo "検査から外す注釈と依存の差し替えは所有者Approve済みのため通過します。" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
    fi
fi

if [ "$violations" -gt 0 ]; then
    echo ""
    echo "逃げ道封鎖チェック: ${violations} 件の違反を検出しました。"
    exit 1
fi

echo "逃げ道封鎖チェック: 違反なし"
