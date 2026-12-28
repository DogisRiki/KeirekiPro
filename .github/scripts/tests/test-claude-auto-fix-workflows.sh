#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix の2つのワークフローの組み立てを確かめる自動テスト
#
# 対象ごとのワークフロー claude-auto-fix-target.yaml と、振り分けのワークフロー claude-auto-fix.yaml と、
# 対象ごとのワークフローが呼ぶ起点の作り直しの共通の手順(.github/actions/claude-auto-fix-base/action.yml)を
# yq で JSON に直して読み、ジョブごとの権限、秘密の値を渡すジョブと手順、ジョブの順番と if、
# 手順の順番と if、環境変数の渡し方、きっかけを、このファイルに書いた期待と比べる。
# このテストは振り分けのワークフローの dispatch ジョブでも流れ、0以外で終われば対象ごとの実行を起動しない。
#
# 環境変数:
#   CAF_TARGET_WORKFLOW_FILE    対象ごとのワークフロー(既定は .github/workflows/claude-auto-fix-target.yaml)
#   CAF_DISPATCH_WORKFLOW_FILE  振り分けのワークフロー(既定は .github/workflows/claude-auto-fix.yaml)
#   CAF_BASE_ACTION_FILE        起点の作り直しの共通の手順(既定は .github/actions/claude-auto-fix-base/action.yml)
#   CAF_CODEQL_WORKFLOW_FILE    CodeQL のワークフロー(既定は .github/workflows/codeql.yaml)。init と analyze の版を比べる
#   CAF_WORKFLOWS_DIR           ワークフローのフォルダ(既定は .github/workflows)。lib-claude-auto-fix.sh の定数と突き合わせる値を作り直す
#   CAF_REQUIRED_CHECKS_FILE    期待一覧(既定は .github/audit/required-checks.json)。同じく定数と突き合わせる値を作り直す
#   KP_TEST_CASE                場合の名前を入れると、その場合だけを流す
#
# ワークフローの手順は id で見分ける。2つのワークフローは、次の id を使う。
#   prepare ジョブ: prepare(claude-auto-fix-prepare.sh を呼ぶ)、upload_trivy(成果物 trivy-results を上げる)
#   edit ジョブ: download_trivy、base(起点のコードを作り直す共通の手順を呼ぶ)、materials、run_claude
#   verify ジョブ: base、rebuild_tools_<名前>(作り直しの道具)、claude_patch、empty_claude_patch、apply、upload_final
#   verify-check ジョブ: base(final.patch も当てる)、area_tools_<名前>(変わった領域の道具)、check
#   verify-confirm ジョブ: alert(最初の手順)、base(final.patch も当てる)、confirm_tools_go、
#     codeql_<名前>(codeql_init codeql_build codeql_analyze など)、confirm
#   verify-image ジョブ: base(final.patch も当てる)、scan_check
#     イメージは docker buildx build で、作業のフォルダの最上位から見た -f のパスと -t の名前で組み立て、
#     trivy image でその名前を調べて -o のファイルに結果を書く。scan_check は、2つの結果のファイルごとに
#     check-container-scan.sh を report で呼ぶ。このテストは、scan_check を、check-container-scan.sh を
#     差し替えたフォルダで実際に動かして確かめる
#   cooldown-push ジョブ: base(final.patch も当てる)、push。出力 sha に一時のブランチのコミットの SHA を出す。push は、環境変数 GH_TOKEN で
#     GitHub App の鍵を受け取り、gh auth setup-git で git に資格情報を渡してから push する
#   cooldown-graph ジョブ: make_list
#   cooldown-judge ジョブ: submit_list、judge_npm、judge_go、judge_ci_tool、
#     judge_ci_signature、judge、delete_branch
#     judge_npm judge_go judge_ci_tool は、スクリプトの終わり方を出力 rc に書く。judge は3つの rc と
#     judge_ci_signature の outcome を環境変数で受け取る。このテストは、この4つの手順を、
#     スクリプトを差し替えたフォルダで実際に動かして確かめる
#   ship ジョブ: base、app_token(GitHub App の期限の短い鍵を作る。cooldown-push ジョブにもある)、ship
#   report ジョブ: record、upload_outcome、notify
#   cleanup ジョブ: cleanup(この実行の成果物のうち outcome のほかを消す。このテストは差し替えた gh で動かして確かめる)
#   振り分けのワークフローの dispatch ジョブ: dispatch(きっかけに合う形で claude-auto-fix-dispatch.sh を呼ぶ)
#   振り分けのワークフローの sweep ジョブ: sweep(claude-auto-fix-sweep.sh を呼ぶ)
#   このテストは、dispatch と sweep を、スクリプトを差し替えたフォルダで実際に動かして確かめる
#   対象ごとのワークフローの ref-check ジョブ: ref_check(::error:: の行を出して失敗する。ジョブの手順はこの1つだけ。
#     このテストは、この手順を実際に動かして確かめる)
#   振り分けのワークフローの run-branch ジョブの手順は、id ではなく、run の中身で見分ける。tests/test- を含む手順が
#   テストを流す手順で、claude-auto-fix-run-branch.sh を tests/ の外から呼ぶ手順がスクリプトを呼ぶ手順である
#   base は、起点の作り直しの共通の手順を呼ぶ。共通の手順の中の手順は、rebuild(RUNNER_TEMP の下の base.patch を当てる)と
#   final(final.patch を当てる)の id を使う。このテストは、ジョブごとの base の手順が渡す入力で rebuild と final を動かし、
#   judge の4つの手順と scan_check と cleanup と、ほかのいくつかの手順も、使うコマンドを差し替えたフォルダで実際に動かす。
#   手順の中の ${{ 式 }} は、テストが決めた値で置き換え、== != && || ! と括弧を評価する。差し替えたコマンドは、
#   自分の名前と引数と環境変数を記録するので、呼ぶスクリプトの取り違えも見つかる
#
# 場合の名前:
#   対象ごとのワークフロー: target_on target_permissions target_secrets target_order target_skip_to_report
#     target_base target_base_action target_tests_first target_prepare_trivy target_edit target_verify_order target_verify_outputs
#     target_verify_codeql target_verify_checkout target_verify_image target_report_steps target_job_results
#     target_cleanup target_timeouts target_cooldown_push_if target_cooldown_graph target_cooldown_pnpm
#     target_cooldown_judge target_cooldown_signature target_cooldown_signature_fail target_ref_branch target_cache
#   振り分けのワークフロー: dispatch_on dispatch_permissions dispatch_secrets dispatch_conditions dispatch_steps
#     dispatch_run_branch
#   lib-claude-auto-fix.sh の定数: const_check_workflows const_rerun_with_gated const_rerun_needs
#   cooldown のジョブ(cooldown-push と cooldown-graph と cooldown-judge)がそろってから通る場合: target_order target_base target_job_results
#     target_cooldown_push_if target_cooldown_graph target_cooldown_pnpm target_cooldown_judge
#     target_cooldown_signature target_cooldown_signature_fail
# =====================================================================
set -uo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TARGET="${CAF_TARGET_WORKFLOW_FILE:-$ROOT/.github/workflows/claude-auto-fix-target.yaml}"
DISPATCH="${CAF_DISPATCH_WORKFLOW_FILE:-$ROOT/.github/workflows/claude-auto-fix.yaml}"
CODEQL="${CAF_CODEQL_WORKFLOW_FILE:-$ROOT/.github/workflows/codeql.yaml}"
WF_DIR="${CAF_WORKFLOWS_DIR:-$ROOT/.github/workflows}"
REQ="${CAF_REQUIRED_CHECKS_FILE:-$ROOT/.github/audit/required-checks.json}"

command -v yq >/dev/null 2>&1 || { echo "yq がありません" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq がありません" >&2; exit 1; }

# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

check() { if [ "$2" = true ]; then ok "$1"; else ng "$1"; fi; }
CASE_HOOK=show_case

# YAML を JSON に直す。読めないファイルは空のオブジェクトにし、場合ごとに失敗させる
TJ="$WORK/target.json"
DJ="$WORK/dispatch.json"
CJ="$WORK/codeql.json"
to_json() {
    if [ -f "$1" ] && yq -o=json '.' "$1" >"$2" 2>/dev/null && jq -e 'type == "object"' "$2" >/dev/null 2>&1; then
        return 0
    fi
    echo '{}' >"$2"
    echo "  読めないワークフロー: $1" >&2
    return 1
}
to_json "$TARGET" "$TJ"
to_json "$DISPATCH" "$DJ"
to_json "$CODEQL" "$CJ"

# 起点の作り直しの共通の手順(composite action)。run_step と patch_paths で動かせるよう、手順を jobs.action.steps に置いた JSON にする
BASE_ACTION="${CAF_BASE_ACTION_FILE:-$ROOT/.github/actions/claude-auto-fix-base/action.yml}"
BAJ="$WORK/base-action-raw.json"
BJ="$WORK/base-action.json"
to_json "$BASE_ACTION" "$BAJ"
jq '{inputs: (.inputs // {}), outputs: (.outputs // {}), jobs: {action: {steps: (.runs.steps // [])}}}' "$BAJ" >"$BJ"

# 式の正規化: 前後の ${{ }} と、すべての空白を除く
# 無い値は空にする。false は "false" のまま残す(jq の // は false も無い値とみなすため使わない)
JQ_NORM='def norm: (if . == null then "" else tostring end) |gsub("^\\s*\\$\\{\\{"; "") | gsub("\\}\\}\\s*$"; "") | gsub("\\s+"; "");'

# ジョブの値を JSON の文字列で出す(無ければ空)
job_text() { jq -c --arg j "$2" '.jobs[$j] // empty' "$1"; }
# 手順の値を JSON の文字列で出す(無ければ空)
step_text() { jq -c --arg j "$2" --arg s "$3" 'first(.jobs[$j].steps[]? | select(.id == $s)) // empty' "$1"; }
# 手順の番号(無ければ -1)
step_idx() { jq -r --arg j "$2" --arg s "$3" '[.jobs[$j].steps[]?.id] | index($s) // -1' "$1"; }
step_if() { jq -r --arg j "$2" --arg s "$3" "$JQ_NORM"' first(.jobs[$j].steps[]? | select(.id == $s)) // {} | .if | norm' "$1"; }
job_if() { jq -r --arg j "$2" "$JQ_NORM"' .jobs[$j].if | norm' "$1"; }
step_env() { jq -r --arg j "$2" --arg s "$3" --arg e "$4" "$JQ_NORM"' first(.jobs[$j].steps[]? | select(.id == $s)) // {} | .env[$e] | norm' "$1"; }
step_with() { jq -r --arg j "$2" --arg s "$3" --arg w "$4" "$JQ_NORM"' first(.jobs[$j].steps[]? | select(.id == $s)) // {} | .with[$w] | norm' "$1"; }
# ジョブの needs が、引数の名前をすべて含むか
needs_has() {
    local f=$1 j=$2
    shift 2
    jq -e --arg j "$j" --args '(.jobs[$j].needs // []) | (if type == "string" then [.] else . end) as $n
        | all($ARGS.positional[]; . as $x | $n | index($x) != null)' "$@" <"$f" >/dev/null 2>&1
}
perm_is() { jq -e --arg j "$2" --argjson p "$3" '.jobs[$j].permissions == $p' "$1" >/dev/null 2>&1; }
# 使い方: app_token_is <手順の JSON> <権限の JSON>
# 手順が GitHub App の鍵を作る手順で、渡す入力が、このリポジトリの App の2つの値と、この権限だけのとき 0 で終わる
app_token_is() {
    jq -e --argjson p "$2" "$JQ_NORM"'
        ((.uses // "") | startswith("actions/create-github-app-token@"))
        and ((.with // {}) | map_values(norm)) == ({"client-id": "secrets.CI_APP_CLIENT_ID", "private-key": "secrets.CI_APP_PRIVATE_KEY"}
            + ($p | with_entries(.key |= "permission-" + .)))' >/dev/null 2>&1 <<<"$1"
}
# 文字列の中の、正規表現に一致するすべての部分を1行ずつ出す。grep -o は実装によって1行の中の2つ目からの一致を出さないため perl で数える
all_of() { perl -e 'print "$&\n" while $ARGV[0] =~ /$ARGV[1]/g' "$1" "$2"; }
count_of() { perl -e '$c = () = $ARGV[0] =~ /\Q$ARGV[1]\E/g; print $c' "$1" "$2"; }
# 括弧の中を除いた式に、|| が無いか
no_top_or() { perl -e '$_ = $ARGV[0]; 1 while s/\([^()]*\)//g; exit(/\|\|/ ? 1 : 0)' "$1"; }
has() { grep -qF -- "$2" <<<"$1"; }
one_line() { [ -n "$1" ] && [ "$(printf '%s\n' "$1" | wc -l)" -eq 1 ]; }
yes_if() { if "$@"; then echo true; else echo false; fi; }

# lib-claude-auto-fix.sh を読み込んで、定数の値を出す(無ければ空)
lib_const() { bash -c '. "$1" >/dev/null 2>&1 </dev/null; printf "%s" "${!2:-}"' _ "$HERE/lib-claude-auto-fix.sh" "$1"; }

# GITHUB_TOKEN を渡す書き方の数
token_count() { all_of "$1" 'github\s*(\.\s*token|\[\s*\x27token\x27\s*\])|secrets\s*(\.\s*GITHUB_TOKEN|\[\s*\x27GITHUB_TOKEN\x27\s*\])|toJSON\(\s*github\s*\)' | wc -l | tr -d ' '; }

# 正規化した式の、括弧の外の && で区切った項を、そのままの形で1行ずつ出す(括弧の中の && では区切らない)
top_conj() {
    perl -e 'my @ch = split //, $ARGV[0]; my ($d, $c, @o) = (0, "");
        for (my $i = 0; $i < @ch; $i++) {
            my $x = $ch[$i]; $d++ if $x eq "("; $d-- if $x eq ")";
            if ($d == 0 && $x eq "&" && ($ch[$i + 1] // "") eq "&") { push @o, $c; $c = ""; $i++; next }
            $c .= $x;
        }
        push @o, $c; print "$_\n" for @o' "$1"
}
# 正規化した式が、2つ目の文字列を、括弧の外の && の項として持つか
conj_has() { grep -qxF -- "$2" < <(top_conj "$1"); }
# 正規化した式の、括弧の外の && の項が、2つ目から先の引数とちょうど同じか(順は問わない)
conj_is() {
    local e=$1
    shift
    [ "$(top_conj "$e" | sort)" = "$(printf '%s\n' "$@" | sort)" ]
}
# 正規化した式が、「(2つ目 || 3つ目)」を、どちらの順でも、括弧の外の && の項として持つか
conj_has_or() { conj_has "$1" "($2||$3)" || conj_has "$1" "($3||$2)"; }
# ジョブの if が、前のジョブの結果を読む形か。always() と failure() を使わず、括弧の外に || が無く、
# cancelled() を、括弧の外の && の項の !cancelled() としてだけ使う
job_if_ok() {
    perl -e '$_ = $ARGV[0]; exit 1 if /always\(\)|failure\(\)/; my $c = () = /cancelled\(\)/g;
        1 while s/\([^()]*\)/\x01/g; exit 1 if /\|\|/;
        my $n = grep { $_ eq "!cancelled\x01" } split /&&/; exit($c == $n ? 0 : 1)' "$1"
}

# ジョブの run の中の docker buildx build ごとに、「Dockerfile、イメージの名前、組み立ての文脈」をタブで区切って1行ずつ出す。
# Dockerfile は -f と --file と --file= の値、イメージの名前は -t と --tag と --tag= の値か、--output の dest= の値。
# 引用符と先頭の ./ を除く
build_lines() {
    jq -r --arg j "$1" '.jobs[$j].steps[]?.run // empty' "$TJ" | perl -e '
        local $/; $_ = <STDIN>; s/\\\n/ /g; s/\$\{\{\s*(.*?)\s*\}\}/\${{$1}}/g;
        sub cl { my $v = shift; $v =~ s/["\x27]//g; $v =~ s/^\.\///; return $v }
        for (split /\n/) {
            next unless /docker\s+buildx\s+build\s/;
            my @t = split " "; my ($f, $tag, $pf) = ("", "", "");
            for my $i (0 .. $#t) {
                my $n = $i < $#t ? $t[$i + 1] : "";
                $pf = $n if $t[$i] eq "--platform";
                $pf = $1 if $t[$i] =~ /^--platform=(.*)/;
                $f = $n if $t[$i] eq "-f" || $t[$i] eq "--file";
                $f = $1 if $t[$i] =~ /^--file=(.*)/;
                $tag = $n if $t[$i] eq "-t" || $t[$i] eq "--tag";
                $tag = $1 if $t[$i] =~ /^--tag=(.*)/;
                my $o = $t[$i] eq "--output" || $t[$i] eq "-o" ? $n : ($t[$i] =~ /^--output=(.*)/ ? $1 : "");
                $tag = $1 if $o =~ /(?:^|,)dest=([^,]*)/;
            }
            print join("\t", cl($f), cl($tag), cl($t[-1]), cl($pf)), "\n";
        }'
}
# ジョブの docker buildx build のうち、2つ目の引数の Dockerfile を使うものの、組み立ての文脈を出す
build_ctx() { build_lines "$1" | awk -F'\t' -v f="$2" '$1 == f { print $3 }'; }
# ジョブの docker buildx build のうち、2つ目の引数の Dockerfile を使うものの、イメージの名前を出す
build_tag() { build_lines "$1" | awk -F'\t' -v f="$2" '$1 == f { print $2 }'; }
# ジョブの docker buildx build のうち、2つ目から先の引数のそれぞれの Dockerfile を使うものが、1つずつだけあり、
# どれも --platform linux/arm64 か
arm_builds() {
    local j=$1 f
    shift
    for f in "$@"; do
        [ "$(build_lines "$j" | awk -F'\t' -v f="$f" '$1 == f { print $4 }')" = linux/arm64 ] || return 1
    done
}
# ジョブの、2つ目の引数の Dockerfile から作ったイメージを Trivy で調べた結果のファイルを、canon_path でそろえて出す
trivy_out_of() {
    local t
    t=$(build_tag "$1" "$2")
    one_line "$t" || return 0
    trivy_lines "$1" | awk -F'\t' -v t="$t" '$2 == t { print $1 }' | while IFS= read -r p; do canon_path "$p"; echo; done
}

# パスの書き方をそろえる。${{ runner.temp }} と $RUNNER_TEMP と ${RUNNER_TEMP} を RUNNER_TEMP にし、引用符を除く
canon_path() { perl -e '$_ = $ARGV[0]; s/\$\{\{\s*runner\.temp\s*\}\}|\$\{RUNNER_TEMP\}|\$RUNNER_TEMP/RUNNER_TEMP/g; s/["\x27]//g; s/\/+$//; print' "$1"; }

# ジョブの run の中の trivy の行ごとに、「結果を書くファイル、調べるイメージ」をタブで区切って1行ずつ出す。
# 結果を書くファイルは -o と --output と --output= の値。調べるイメージは --input と --input= の値か、行の最後の語
trivy_lines() {
    jq -r --arg j "$1" '.jobs[$j].steps[]?.run // empty' "$TJ" | perl -e '
        local $/; $_ = <STDIN>; s/\\\n/ /g; s/\$\{\{\s*(.*?)\s*\}\}/\${{$1}}/g;
        sub cl { my $v = shift; $v =~ s/["\x27]//g; $v =~ s/^\.\///; return $v }
        for (split /\n/) {
            next unless /(?:^|[\s;&|(])trivy\s/;
            my @t = split " "; my ($o, $in) = ("", $t[-1]);
            for my $i (0 .. $#t) {
                my $n = $i < $#t ? $t[$i + 1] : "";
                $o = $n if $t[$i] eq "-o" || $t[$i] eq "--output";
                $o = $1 if $t[$i] =~ /^--output=(.*)/;
                $in = $n if $t[$i] eq "--input";
                $in = $1 if $t[$i] =~ /^--input=(.*)/;
            }
            print cl($o), "\t", cl($in), "\n";
        }'
}
trivy_outputs() { trivy_lines "$1" | cut -f1; }

# 文字列の中の ${{ 式 }} を、引数の「式=値」の対応で置き換えて出す。式は空白を除いて比べる。
# 対応の無い式があれば 1 で終わる
subst_expr() {
    perl -e 'my ($s, @m) = @ARGV; my %m = map { split /=/, $_, 2 } @m; my $bad = 0; our (@T, $i);
        sub tru { my $v = shift; ref $v ? $$v : (defined $v && $v ne "") }
        sub str { my $v = shift; ref $v ? ($$v ? "true" : "false") : ($v // "") }
        sub pk { $T[$i] // "" }
        sub orx { my $v = andx(); while (pk() eq "||") { $i++; my $r = andx(); $v = tru($v) ? $v : $r } $v }
        sub andx { my $v = cmpx(); while (pk() eq "&&") { $i++; my $r = cmpx(); $v = tru($v) ? $r : $v } $v }
        sub cmpx { my $v = un(); if (pk() eq "==" || pk() eq "!=") { my $op = $T[$i++]; my $r = un();
                my $eq = lc(str($v)) eq lc(str($r)); $v = \(($op eq "==") == $eq ? 1 : 0) } $v }
        sub un { my $t = $T[$i++] // ""; if ($t eq "!") { return \(tru(un()) ? 0 : 1) }
            if ($t eq "(") { my $v = orx(); $bad = 1 unless ($T[$i++] // "") eq ")"; return $v }
            if ($t =~ /^\x27(.*)\x27$/s) { (my $x = $1) =~ s/\x27\x27/\x27/g; return $x }
            return \1 if $t eq "true"; return \0 if $t eq "false"; return undef if $t eq "null";
            if ($t =~ /^[A-Za-z_][A-Za-z0-9_.-]*$/ && exists $m{$t}) { return $m{$t} }
            $bad = 1; return "" }
        sub r { my $e = shift; (my $k = $e) =~ s{\s+}{}g; return $m{$k} if exists $m{$k};
            @T = (); $i = 0; pos($e) = 0;
            push @T, $1 while $e =~ /\G\s*(\x27(?:[^\x27]|\x27\x27)*\x27|==|!=|&&|\|\||!|\(|\)|[A-Za-z_][A-Za-z0-9_.-]*)/gc;
            unless ($e =~ /\G\s*$/gc) { $bad = 1; return "" }
            my $v = orx(); $bad = 1 if $i != @T; return str($v) }
        $s =~ s/\$\{\{(.*?)\}\}/r($1)/ges; print $s; exit $bad' "$@"
}

# 使い方: run_step <ジョブ> <手順の id> <作業のフォルダ> <式=値>...
# 手順は変数 SF のファイルから読む(無ければ対象ごとのワークフロー)。共通の手順の手順は SF=$BJ とジョブ action で読む。
# 手順の env と run の中の式を置き換え、作業のフォルダの中の手順の working-directory で、
# Actions の run と同じ bash の形で動かす。GITHUB_WORKSPACE は作業のフォルダ、RUNNER_TEMP はその中の rt、
# GITHUB_OUTPUT はその中の out、GITHUB_REPOSITORY は o/r、GITHUB_RUN_ID は RUN0 にする。終わり方は手順の終わり方で、手順が無ければ 98、対応の無い式があれば 99 で終わる
run_step() {
    local job=$1 sid=$2 dir=$3 st wd run k v
    shift 3
    st=$(step_text "${SF:-$TJ}" "$job" "$sid")
    [ -n "$st" ] || return 98
    wd=$(jq -r '."working-directory" // "."' <<<"$st")
    local vars=()
    while IFS=$'\t' read -r k v; do
        [ -n "$k" ] || continue
        v=$(subst_expr "$v" "$@") || return 99
        vars+=("$k=$v")
    done < <(jq -r '.env // {} | to_entries[] | "\(.key)\t\(.value | tostring)"' <<<"$st")
    run=$(subst_expr "$(jq -r '.run // ""' <<<"$st")" "$@") || return 99
    (cd "$dir/$wd" && env "${vars[@]}" GITHUB_WORKSPACE="$dir" RUNNER_TEMP="$dir/rt" GITHUB_OUTPUT="$dir/out" \
        GITHUB_PATH="$dir/github_path" GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=RUN0 PATH="$dir/bin:$PATH" \
        bash --noprofile --norc -eo pipefail -c "$run")
}

# 使い方: stub_tree <名前> <偽のコマンドのパス>...
# $WORK/<名前> に、rt と bin と、偽のコマンドを置いたフォルダを作り、パスを出す。偽のコマンドは、
# 自分の名前と引数と、いくつかの環境変数をタブで区切って stub_log に1行足し、stub_rc_<名前> に書いた数(無ければ0)で終わる
stub_tree() {
    local d="$WORK/$1" s
    shift
    rm -rf "$d" && mkdir -p "$d/rt" "$d/bin" "$d/target" "$d/.github/scripts" || return 1
    for s in "$@"; do
        mkdir -p "$d/$(dirname "$s")"
        cat >"$d/$s" <<'EOF'
#!/usr/bin/env bash
n=$(basename "$0")
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$PWD" "$*" "${COOLDOWN_MODE:-}" "${PNPM_WORKSPACE_FILE:-}" "${GH_TOKEN:-}" \
    "${CI_TOOL_CHANGED_FILE:-}" "${GITHUB_PATH:-}" "${TRIVY_RESULTS_DIR:-}" "${EDIT_OUTCOME:-}|${JOB_RESULTS:-}" >>"$GITHUB_WORKSPACE/stub_log"
if [ "$n" = gh ]; then
    q=""; p=""
    for a in "$@"; do case "$p" in --jq | -q) q=$a ;; esac; case "$a" in --jq=*) q=${a#--jq=} ;; esac; p=$a; done
    j=$(cat "$GITHUB_WORKSPACE/gh_json" 2>/dev/null || echo '{}')
    if [ -n "$q" ]; then jq -r "$q" <<<"$j"; else printf '%s\n' "$j"; fi
fi
exit "$(cat "$GITHUB_WORKSPACE/stub_rc_$n" 2>/dev/null || echo 0)"
EOF
        chmod +x "$d/$s"
    done
    echo "$d"
}

# 使い方: patch_paths <ジョブ> <手順の id> <ファイルの名前>
# run_step と同じく、手順は変数 SF のファイルから読む。手順の中で、RUNNER_TEMP の下の、ファイルの名前で終わるパスを、canon_path でそろえて1行ずつ出す。
# 正規表現の \x24 は $ の文字(perl が読む)
patch_paths() {
    all_of "$(step_text "${SF:-$TJ}" "$1" "$2")" '(\x24\{\{\s*runner\.temp\s*\}\}|\x24\{RUNNER_TEMP\}|\x24RUNNER_TEMP)/[A-Za-z0-9_./-]*'"$3" |
        while IFS= read -r p; do canon_path "$p"; echo; done | sort -u
}

# 使い方: patch_run <ジョブ> <手順の id> <ファイルの名前> <中身> <式=値>...
# 偽の git と gh を置いたフォルダで、手順の中のパスに中身を書いたファイルを置いて手順を動かし、手順の終わり方で終わる。
# git と gh の呼び方は、フォルダの stub_log に1行ずつ残る。steps.app_token.outputs.token は BOT0 に置き換える
# (どのジョブのどの手順に現れてよいかは、target_secrets が数で確かめる)
patch_run() {
    local j=$1 s=$2 f=$3 body=$4 pd p
    shift 4
    pd=$(stub_tree patch bin/git bin/gh) || return 97
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        p=$(scan_path "$pd" "$p")
        mkdir -p "$(dirname "$p")" && printf '%s' "$body" >"$p"
    done < <(patch_paths "$j" "$s" "$f")
    : >"$pd/stub_log"
    run_step "$j" "$s" "$pd" "runner.temp=$pd/rt" "github.workspace=$pd" steps.app_token.outputs.token=BOT0 "$@" >/dev/null 2>&1
}
# patch_run の git と gh の引数を1行ずつ出す
git_calls() { cut -f3 "$WORK/patch/stub_log"; }
# base_inputs と base_act に渡す、ワークフローの入力 reason と、prepare と verify の出力の値
BASE_MAP=(inputs.reason=trigger needs.prepare.outputs.base_sha=BASE0 needs.prepare.outputs.main_sha=MAIN0
    needs.prepare.outputs.base_sha256=SHA0 needs.verify.outputs.final_sha256=FINAL0)
# 使い方: base_inputs <ジョブ> <式=値>...
# ジョブの base の手順(共通の手順を呼ぶ手順)の with の値の式を、引数の対応で置き換え、共通の手順の入力を
# 「inputs.<名前>=<値>」の形で1行ずつ出す。with に無い入力は、共通の手順の既定の値にする。対応の無い式があれば 1 で終わる
base_inputs() {
    local j=$1 w k v
    shift
    w=$(step_text "$TJ" "$j" base)
    [ -n "$w" ] || return 1
    while IFS=$'\t' read -r k v; do
        [ -n "$k" ] || continue
        v=$(subst_expr "$v" "$@") || return 1
        printf 'inputs.%s=%s\n' "$k" "$v"
    done < <(jq -r --argjson w "$w" '.inputs | to_entries[] | .key as $k
        | "\($k)\t\(if ($w.with // {} | has($k)) then $w.with[$k] | tostring else .value.default // "" | tostring end)"' "$BJ")
}
# 使い方: base_act <ジョブ> <共通の手順の手順の id> <ファイルの名前> <中身> <式=値>...
# ジョブの base の手順が渡す入力で、共通の手順の手順を patch_run で動かし、手順の終わり方で終わる。
# 入力で手順の if が真にならなければ 96 で、入力を作れなければ 99 で終わる
base_act() {
    local j=$1 s=$2 f=$3 body=$4 in c a=()
    shift 4
    in=$(base_inputs "$j" "$@") || return 99
    mapfile -t a <<<"$in"
    c=$(jq -r --arg s "$s" 'first(.jobs.action.steps[]? | select(.id == $s)) // {} | .if // "true" | tostring' "$BJ")
    [ "$(subst_expr "\${{ $c }}" "${a[@]}")" = true ] || return 96
    SF=$BJ patch_run action "$s" "$f" "$body" "${a[@]}"
}
# 使い方: final_bad <ジョブ>
# ジョブの base の手順が渡す入力で、共通の手順の final の手順を、final.patch の SHA-256 が verify の出力と同じときと
# 違うときで動かし、同じときに通って final.patch を当て、違うときに失敗するのでなければ、外れの名前を出す
final_bad() {
    local j=$1 h e
    h=$(printf 'F\n' | sha256sum | cut -d' ' -f1)
    [ -n "$(SF=$BJ patch_paths action final final.patch)" ] || { echo " パス"; return; }
    base_act "$j" final final.patch $'F\n' "${BASE_MAP[@]}" "needs.verify.outputs.final_sha256=$h"
    e=$?
    { [ "$e" -eq 0 ] && grep -q 'final\.patch' < <(git_calls | grep -E '(^| )apply( |$)'); } || echo " 同じSHA-256"
    base_act "$j" final final.patch $'F\n' "${BASE_MAP[@]}" needs.verify.outputs.final_sha256=0000
    case "$?" in 0 | 96 | 97 | 98 | 99) echo " 違うSHA-256" ;; esac
}

# cooldown の判定の手順を動かすフォルダを作り、パスを出す。3つの判定のスクリプトは、
# 今のフォルダと引数と環境変数を stub_log に書き、stub_rc に書いた数で終わる偽のスクリプトに差し替える
judge_tree() {
    local d s
    d=$(stub_tree judge .github/scripts/check-dependency-cooldown.sh .github/scripts/check-go-release-age.sh \
        .github/scripts/check-ci-tool-release-age.sh .github/scripts/install-verified-node.sh .github/scripts/install-verified-trivy.sh \
        .github/scripts/install-verified-terraform.sh) || return 1
    cp "$HERE/lib-claude-auto-fix.sh" "$d/.github/scripts/" || return 1
    echo "$d"
}

# 使い方: judge_outcomes <judge_tree のフォルダ>
# 標準入力の行「judge_npm の rc、judge_go の rc、judge_ci_tool の rc、judge_ci_signature の outcome、期待」ごとに
# judge の手順を動かし、期待と違った行を出す。期待の fail は手順が失敗すること。rc の - は空の値
judge_outcomes() {
    local jd=$1 a b c sg exp e got
    while read -r a b c sg exp; do
        [ -n "$a" ] || continue
        [ "$a" != - ] || a=""
        : >"$jd/out"
        run_step cooldown-judge judge "$jd" "steps.judge_npm.outputs.rc=$a" "steps.judge_go.outputs.rc=$b" \
            "steps.judge_ci_tool.outputs.rc=$c" "steps.judge_ci_signature.outcome=$sg" >/dev/null 2>&1
        e=$?
        got=$(sed -n 's/^result=//p' "$jd/out")
        case "$exp:$e" in
        fail:0 | fail:98 | fail:99) echo "$a,$b,$c,$sg" ;;
        fail:*) ;;
        *:0) [ "$got" = "$exp" ] || echo "$a,$b,$c,$sg" ;;
        *) echo "$a,$b,$c,$sg" ;;
        esac
    done
}

# verify-image の scan_check の手順を動かすフォルダを作り、パスを出す。check-container-scan.sh は、
# 1つ目と3つ目の引数の絶対のパスと、2つ目と4つ目の引数をタブで区切って stub_log に1行足し、
# 1つ目の引数が stub_hit に書いたパスなら stub_det の中身を、ほかは [] を6つ目の引数のファイルに書き、
# 5つ目の引数のファイルに [] を書いて、stub_rc に書いた数で終わる偽のスクリプトに差し替える
scan_tree() {
    local d="$WORK/scan"
    rm -rf "$d" && mkdir -p "$d/.github/scripts" "$d/rt" || return 1
    cat >"$d/.github/scripts/check-container-scan.sh" <<'EOF'
#!/usr/bin/env bash
p=$(realpath -m "$1")
printf '%s\t%s\t%s\t%s\n' "$p" "$2" "$(realpath -m "$3")" "$4" >>"$GITHUB_WORKSPACE/stub_log"
if [ "$p" = "$(cat "$GITHUB_WORKSPACE/stub_hit")" ]; then cat "$GITHUB_WORKSPACE/stub_det" >"$6"; else echo '[]' >"$6"; fi
echo '[]' >"$5"
exit "$(cat "$GITHUB_WORKSPACE/stub_rc")"
EOF
    echo "$d"
}

# 使い方: scan_path <scan_tree のフォルダ> <canon_path でそろえたパス>
# ワークフローの中のパスを、scan_tree のフォルダの中の絶対のパスにして出す
scan_path() {
    case "$2" in
    RUNNER_TEMP/*) echo "$1/rt/${2#RUNNER_TEMP/}" ;;
    /*) echo "$2" ;;
    *) echo "$1/$2" ;;
    esac
}

# 使い方: scan_run <scan_tree のフォルダ> <偽のスクリプトの終わり方> <脆弱性を出すファイルの絶対のパスか -> <出す脆弱性の ID>
# 入力 key を CVE-2099-0001 にして scan_check の手順を動かし、手順の終わり方で終わる
scan_run() {
    local sd=$1
    echo "$2" >"$sd/stub_rc"
    echo "$3" >"$sd/stub_hit"
    printf '[{"id":"%s","severity":"HIGH","pkgName":"p","installedVersion":"1","fixedVersion":"2"}]\n' "$4" >"$sd/stub_det"
    : >"$sd/stub_log"
    run_step verify-image scan_check "$sd" "inputs.key=CVE-2099-0001" "runner.temp=$sd/rt" "github.workspace=$sd" >/dev/null 2>&1
}

TARGET_JOBS='["prepare","regenerate","edit","verify","verify-check","verify-confirm","verify-image","cooldown-push","cooldown-graph","cooldown-judge","ship","report","cleanup"]'
RESULT_JOBS=(prepare regenerate edit verify verify-check verify-confirm verify-image cooldown-push cooldown-graph cooldown-judge ship)
# 専用のブランチの実行だけで動くジョブの if が、括弧の外の && の項として持つ条件(正規化した形)
RUN_REF="github.ref=='refs/heads/claude-auto-fix/run'"

if want target_on; then
    check "きっかけは workflow_dispatch だけである" "$(jq '(.on | keys) == ["workflow_dispatch"]' "$TJ")"
    # head は、reason が red-check のときに、後始末のスクリプトが PR の head の SHA の先頭12文字を渡す入力である。
    # 表示名の末尾の @<head の SHA の先頭12文字> は、入力からしか作れない
    check "入力は kind key reason pr checks detail head の7つである" \
        "$(jq '(.on.workflow_dispatch.inputs // {} | keys) == ["checks","detail","head","key","kind","pr","reason"]' "$TJ")"
    check "入力 head は省いてよく、既定は空である" \
        "$(jq '(.on.workflow_dispatch.inputs.head // {}) as $h | ($h.required // false | tostring) == "false" and ($h.default // "") == ""' "$TJ")"
    rn=$(jq -r '."run-name" // ""' "$TJ")
    check "表示名に claude-auto-fix と kind と key と red-check の扱いと、red-check のときの pr と head がある" \
        "$(if has "$rn" "claude-auto-fix" && has "$rn" "inputs.kind" && has "$rn" "inputs.key" && has "$rn" "red-check" && has "$rn" "inputs.pr" && has "$rn" "inputs.head"; then echo true; else echo false; fi)"
    # 後始末のスクリプトは、lib-claude-auto-fix.sh の target_names が作る表示名
    # 「claude-auto-fix <kind> <key> pr#<pr>@<head>」で同じ実行を探すので、表示名の式の形を1つに決める。
    # 式の中の演算子と括弧と区切りの前後の空白だけを除いて比べる
    rn_norm=$(jq -r '."run-name" // "" | gsub("\\$\\{\\{\\s*"; "${{") | gsub("\\s*\\}\\}"; "}}")
        | gsub("\\s*(?<o>==|&&|\\|\\||,|\\(|\\))\\s*"; .o)' "$TJ")
    check "表示名は claude-auto-fix <kind> <key> で、red-check のときだけ末尾に ' pr#<pr>@<head>' を足す(表示名: $rn)" \
        "$([ "$rn_norm" = "claude-auto-fix \${{inputs.kind}} \${{inputs.key}}\${{inputs.reason=='red-check'&&format(' pr#{0}@{1}',inputs.pr,inputs.head)||''}}" ] && echo true || echo false)"
    check "同時実行の組が claude-auto-fix-target-<kind>-<key> で、動いている実行を止めない" \
        "$(jq '(.concurrency.group // "" | gsub("\\s+"; "")) == "claude-auto-fix-target-${{inputs.kind}}-${{inputs.key}}"
            and (.concurrency["cancel-in-progress"] | tostring) == "false"' "$TJ")"
fi

if want target_permissions; then
    check "ワークフローの既定の権限が無いか contents: read だけである" \
        "$(jq '.permissions == null or .permissions == {} or .permissions == {"contents":"read"}' "$TJ")"
    check "どのジョブも権限を書いている" \
        "$(jq '[.jobs // {} | to_entries[] | select((.value.permissions | type) != "object")] | length == 0' "$TJ")"
    check "prepare の権限" "$(yes_if perm_is "$TJ" prepare \
        '{"contents":"read","issues":"read","pull-requests":"read","checks":"read","security-events":"read","vulnerability-alerts":"read"}')"
    check "regenerate の権限" "$(yes_if perm_is "$TJ" regenerate '{"contents":"read"}')"
    check "edit の権限" "$(yes_if perm_is "$TJ" edit \
        '{"contents":"read","security-events":"read","actions":"read","pull-requests":"read","issues":"read","vulnerability-alerts":"read"}')"
    check "edit に書き込みの権限が無い" \
        "$(jq '(.jobs.edit.permissions // {"x":"write"}) | [.[] | select(. != "read")] | length == 0' "$TJ")"
    check "verify の権限" "$(yes_if perm_is "$TJ" verify '{"contents":"read"}')"
    check "verify-check の権限" "$(yes_if perm_is "$TJ" verify-check '{"contents":"read"}')"
    check "verify-confirm の権限" "$(yes_if perm_is "$TJ" verify-confirm '{"contents":"read","security-events":"read"}')"
    check "verify-image の権限" "$(yes_if perm_is "$TJ" verify-image '{"contents":"read"}')"
    check "ship の権限" "$(yes_if perm_is "$TJ" ship '{"contents":"read"}')"
    check "report の権限" "$(yes_if perm_is "$TJ" report \
        '{"contents":"read","issues":"write","pull-requests":"read","actions":"read"}')"
    check "cleanup の権限" "$(yes_if perm_is "$TJ" cleanup '{"actions":"write"}')"
fi

if want target_secrets; then
    all=$(jq -c '.' "$TJ")
    names=$(all_of "$all" 'secrets[^A-Za-z0-9_]?[A-Za-z0-9_]*' | sort -u | tr '\n' ' ')
    bad=$(all_of "$all" 'secrets[^A-Za-z0-9_]?[A-Za-z0-9_]*' |
        grep -vxE 'secrets\.(CLAUDE_CODE_OAUTH_TOKEN|CI_APP_CLIENT_ID|CI_APP_PRIVATE_KEY|GITHUB_TOKEN)' | sort -u | tr '\n' ' ')
    check "秘密の値は CLAUDE_CODE_OAUTH_TOKEN と CI_APP_CLIENT_ID と CI_APP_PRIVATE_KEY と GITHUB_TOKEN だけである(見つかった: $names)" \
        "$([ -z "$bad" ] && echo true || echo false)"
    rc=$(step_text "$TJ" edit run_claude)
    n_all=$(count_of "$all" CLAUDE_CODE_OAUTH_TOKEN)
    n_rc=$(count_of "$rc" CLAUDE_CODE_OAUTH_TOKEN)
    check "secrets.CLAUDE_CODE_OAUTH_TOKEN は edit ジョブの run_claude の手順にだけ現れる(全体 $n_all、手順 $n_rc)" \
        "$([ "$n_all" -gt 0 ] && [ "$n_all" = "$n_rc" ] && echo true || echo false)"
    check "run_claude の手順の CLAUDE_CODE_OAUTH_TOKEN は secrets.CLAUDE_CODE_OAUTH_TOKEN である" \
        "$([ "$(step_env "$TJ" edit run_claude CLAUDE_CODE_OAUTH_TOKEN)" = secrets.CLAUDE_CODE_OAUTH_TOKEN ] && echo true || echo false)"
    for s in CI_APP_CLIENT_ID CI_APP_PRIVATE_KEY; do
        n_all=$(count_of "$all" "$s")
        n_sh=$(count_of "$(step_text "$TJ" ship app_token)" "$s")
        n_cp=$(count_of "$(step_text "$TJ" cooldown-push app_token)" "$s")
        check "secrets.$s は ship ジョブと cooldown-push ジョブの app_token の手順にだけ現れる(全体 $n_all、ship $n_sh、cooldown-push $n_cp)" \
            "$([ "$n_sh" -gt 0 ] && [ "$n_cp" -gt 0 ] && [ "$n_all" = "$((n_sh + n_cp))" ] && echo true || echo false)"
    done
    n_all=$(count_of "$all" app_token.outputs)
    n_sh=$(count_of "$(step_text "$TJ" ship ship)" steps.app_token.outputs.token)
    n_cp=$(count_of "$(step_text "$TJ" cooldown-push push)" steps.app_token.outputs.token)
    check "app_token の手順が作る鍵は ship ジョブの ship の手順と cooldown-push ジョブの push の手順にだけ渡る(全体 $n_all、ship $n_sh、cooldown-push $n_cp)" \
        "$([ "$n_sh" -gt 0 ] && [ "$n_cp" -gt 0 ] && [ "$n_all" = "$((n_sh + n_cp))" ] && echo true || echo false)"
    check "ship と cooldown-push の手順の GH_TOKEN は app_token の手順が作る鍵である" \
        "$([ "$(step_env "$TJ" ship ship GH_TOKEN)" = steps.app_token.outputs.token ] && [ "$(step_env "$TJ" cooldown-push push GH_TOKEN)" = steps.app_token.outputs.token ] && echo true || echo false)"
    check "ship の鍵の権限は contents と pull-requests と workflows の write と issues の read だけである" \
        "$(yes_if app_token_is "$(step_text "$TJ" ship app_token)" '{"contents":"write","pull-requests":"write","workflows":"write","issues":"read"}')"
    check "cooldown-push の鍵の権限は contents と workflows の write だけである" \
        "$(yes_if app_token_is "$(step_text "$TJ" cooldown-push app_token)" '{"contents":"write","workflows":"write"}')"
    ed=$(job_text "$TJ" edit)
    mt=$(step_text "$TJ" edit materials)
    n_ed=$(token_count "$ed")
    n_mt=$(token_count "$mt")
    check "edit ジョブでは GITHUB_TOKEN を materials の手順にだけ渡す(ジョブ $n_ed、手順 $n_mt)" \
        "$([ "$n_mt" -gt 0 ] && [ "$n_ed" = "$n_mt" ] && echo true || echo false)"
    n_rg=$(token_count "$(job_text "$TJ" regenerate)")
    check "regenerate に GITHUB_TOKEN と秘密の値を渡さない(GITHUB_TOKEN $n_rg)" \
        "$([ "$n_rg" = 0 ] && ! has "$(job_text "$TJ" regenerate)" "secrets" && echo true || echo false)"
    n_vi=$(token_count "$(job_text "$TJ" verify-image)")
    n_sj=$(token_count "$(job_text "$TJ" ship)")
    n_cj=$(token_count "$(job_text "$TJ" cooldown-push)")
    n_cg=$(token_count "$(job_text "$TJ" cooldown-graph)")
    check "verify-image と ship と cooldown-push と cooldown-graph に GITHUB_TOKEN を渡さない(verify-image $n_vi、ship $n_sj、cooldown-push $n_cj、cooldown-graph $n_cg)" \
        "$([ "$n_vi" = 0 ] && [ "$n_sj" = 0 ] && [ "$n_cj" = 0 ] && [ "$n_cg" = 0 ] && echo true || echo false)"
    n_vf=$(token_count "$(job_text "$TJ" verify)")
    n_vc=$(token_count "$(job_text "$TJ" verify-check)")
    check "verify と verify-check に GITHUB_TOKEN と秘密の値を渡さない(verify $n_vf、verify-check $n_vc)" \
        "$([ "$n_vf" = 0 ] && [ "$n_vc" = 0 ] && ! has "$(job_text "$TJ" verify)$(job_text "$TJ" verify-check)" "secrets" && echo true || echo false)"
    check "ワークフローとジョブの env に秘密の値とトークンが無い" \
        "$(jq '[.env, (.jobs // {} | .[] | .env)] | tojson | test("secrets|github\\.token") | not' "$TJ")"
    check "prepare regenerate edit verify verify-check verify-confirm verify-image ship の checkout が persist-credentials: false である" \
        "$(jq '[.jobs | (.prepare, .regenerate, .edit, .verify, ."verify-check", ."verify-confirm", ."verify-image", .ship) | .steps[]?
            | select((.uses // "") | startswith("actions/checkout@"))] as $c
            | ($c | length) > 0 and all($c[]; (.with["persist-credentials"] | tostring) == "false")' "$TJ")"
    # cooldown-push の checkout は、共通の手順の中にだけある(target_base_action が確かめる)
    check "すべてのジョブの checkout が、cooldown-graph と cooldown-judge を含めて、persist-credentials: false である" \
        "$(jq 'def co: .steps[]? | select((.uses // "") | startswith("actions/checkout@"));
            ([.jobs."cooldown-graph" | co] | length) > 1 and ([.jobs."cooldown-judge" | co] | length) > 1
            and all(.jobs[] | co; (.with["persist-credentials"] | tostring) == "false")' "$TJ")"
fi

if want target_order; then
    check "ジョブは ref-check と、prepare から cleanup までの14である" \
        "$(jq --argjson j "$TARGET_JOBS" '(.jobs // {} | keys | sort) == ($j + ["ref-check"] | sort)' "$TJ")"
    check "regenerate は prepare のあと" "$(yes_if needs_has "$TJ" regenerate prepare)"
    check "edit は prepare と regenerate のあと" "$(yes_if needs_has "$TJ" edit prepare regenerate)"
    check "verify は edit のあと" "$(yes_if needs_has "$TJ" verify prepare edit)"
    check "verify-check は verify のあと" "$(yes_if needs_has "$TJ" verify-check prepare verify)"
    check "verify-confirm は verify-check のあと" "$(yes_if needs_has "$TJ" verify-confirm prepare verify verify-check)"
    check "verify-image は verify-confirm のあと" "$(yes_if needs_has "$TJ" verify-image prepare verify verify-confirm)"
    check "cooldown-push は verify-confirm と verify-image のあと" "$(yes_if needs_has "$TJ" cooldown-push prepare verify verify-confirm verify-image)"
    check "cooldown-graph は cooldown-push のあと" "$(yes_if needs_has "$TJ" cooldown-graph prepare cooldown-push)"
    check "cooldown-judge は cooldown-push と cooldown-graph のあと" "$(yes_if needs_has "$TJ" cooldown-judge prepare cooldown-push cooldown-graph)"
    check "ship は verify-confirm と verify-image と cooldown-judge のあと" \
        "$(yes_if needs_has "$TJ" ship prepare verify verify-confirm verify-image cooldown-judge)"
    check "report は prepare から ship までのすべてのあと" "$(yes_if needs_has "$TJ" report "${RESULT_JOBS[@]}")"
    check "cleanup は report のあと" "$(yes_if needs_has "$TJ" cleanup report)"
    i=$(job_if "$TJ" cooldown-push)
    check "cooldown-push は、verify-confirm が ok で cooldown が true で、verify-image が通ったか飛ばされたときだけ動く" \
        "$(if conj_has "$i" "!cancelled()" && conj_has "$i" "needs.verify-confirm.outputs.outcome=='ok'" && conj_has "$i" "needs.verify.outputs.cooldown=='true'" && conj_has_or "$i" "needs.verify-image.result=='success'" "needs.verify-image.result=='skipped'"; then echo true; else echo false; fi)"
    for j in cooldown-graph cooldown-judge; do
        check "$j は cooldown-push が通ったときに動く" \
            "$(yes_if conj_has "$(job_if "$TJ" "$j")" "needs.cooldown-push.result=='success'")"
    done
    # cooldown-judge は、cooldown-graph が失敗しても、一時のブランチを消すために動く
    check "cooldown-judge の if が cooldown-graph の結果を読まない" \
        "$(if has "$(job_if "$TJ" cooldown-judge)" cooldown-graph; then echo false; else echo true; fi)"
    i=$(job_if "$TJ" ship)
    check "ship は、verify-confirm が ok で、verify-image が通ったか飛ばされ、cooldown が要らないか cooldown-judge が ship を出したときだけ動く" \
        "$(if conj_has "$i" "!cancelled()" && conj_has "$i" "needs.verify-confirm.outputs.outcome=='ok'" && conj_has_or "$i" "needs.verify-image.result=='success'" "needs.verify-image.result=='skipped'" && conj_has_or "$i" "needs.verify.outputs.cooldown!='true'" "needs.cooldown-judge.outputs.result=='ship'"; then echo true; else echo false; fi)"
    bad=""
    for j in cooldown-push cooldown-graph cooldown-judge; do job_if_ok "$(job_if "$TJ" "$j")" || bad="$bad $j"; done
    check "cooldown の3つのジョブの if が always() と failure() を使わず、括弧の外に || が無く、cancelled() を !cancelled() の && の項としてだけ使う(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    check "cooldown の3つのジョブの打ち切りは20分である" \
        "$(jq '[.jobs | (."cooldown-push", ."cooldown-graph", ."cooldown-judge") | ."timeout-minutes" | tostring] == ["20","20","20"]' "$TJ")"
fi

if want target_skip_to_report; then
    check "prepare の outcome は prepare の手順の出力である" \
        "$(yes_if has "$(jq -r "$JQ_NORM"' .jobs.prepare.outputs.outcome | norm' "$TJ")" "steps.prepare.outputs.outcome")"
    check "edit の outcome は run_claude の手順の出力である" \
        "$(yes_if has "$(jq -r "$JQ_NORM"' .jobs.edit.outputs.outcome | norm' "$TJ")" "steps.run_claude.outputs.outcome")"
    check "regenerate は prepare が結果を出さなかったときだけ動く" "$(yes_if conj_has "$(job_if "$TJ" regenerate)" "needs.prepare.outputs.outcome==''")"
    check "edit は prepare が結果を出さなかったときだけ動く" "$(yes_if conj_has "$(job_if "$TJ" edit)" "needs.prepare.outputs.outcome==''")"
    # verify は、edit が ok を出したときと、Dependabot の PR(red-check でないとき)で Claude が何も変えなかったときに動く。
    # 1行は「edit の outcome、edit の reason、種類、reason、期待」で、- は空を表す
    vi=$(jq -r '.jobs.verify.if // ""' "$TJ")
    bad=""
    while read -r eo er k r want; do
        [ -n "$eo" ] || continue
        got=$(subst_expr "\${{ $vi }}" "needs.edit.outputs.outcome=${eo#-}" "needs.edit.outputs.reason=${er#-}" \
            "inputs.kind=$k" "inputs.reason=$r" "github.ref=refs/heads/claude-auto-fix/run") || got="式を読めない"
        [ "$got" = "$want" ] || bad="$bad $eo,$er,$k,$r=>${got:-空}"
    done <<'EOF'
ok changed npm trigger true
ok changed dependabot red-check true
unfixed no-change dependabot trigger true
unfixed no-change dependabot manual true
unfixed no-change dependabot retry true
unfixed no-change dependabot red-check false
unfixed no-change npm trigger false
unfixed no-change go-module trigger false
unfixed max-turns dependabot trigger false
unfixed secret-in-diff dependabot trigger false
unavailable timeout dependabot trigger false
key auth-failed dependabot trigger false
- - dependabot trigger false
EOF
    check "verify は edit が ok のときと、red-check でない種類 dependabot で Claude の変更が空のときだけ動く(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    check "verify-check は、verify が結果を出さなかったとき(最後の差分を書けたとき)だけ動く" \
        "$(yes_if conj_is "$(job_if "$TJ" verify-check)" "needs.verify.outputs.outcome==''" "$RUN_REF")"
    check "verify-confirm は、verify-check が ok を出したときだけ動く" \
        "$(yes_if conj_is "$(job_if "$TJ" verify-confirm)" "needs.verify-check.outputs.outcome=='ok'" "$RUN_REF")"
    i=$(job_if "$TJ" verify-image)
    check "verify-image は種類が container で verify-confirm が ok を出したときだけ動く" \
        "$(if conj_has "$i" "inputs.kind=='container'" && conj_has "$i" "needs.verify-confirm.outputs.outcome=='ok'"; then echo true; else echo false; fi)"
    check "ship は verify-confirm が ok を出したときだけ動く" "$(yes_if conj_has "$(job_if "$TJ" ship)" "needs.verify-confirm.outputs.outcome=='ok'")"
    # ship の if は !cancelled() を持ち、暗黙の success() が無いので、ジョブの結果も別に読む
    check "ship は verify-confirm ジョブが通ったときだけ動く" "$(yes_if conj_has "$(job_if "$TJ" ship)" "needs.verify-confirm.result=='success'")"
    # cooldown-judge は、出力 result が ship でも、ブランチを消せないか部品の一覧を作れないか送れないと失敗する
    check "ship は、cooldown が要らないか cooldown-judge ジョブが通ったときだけ動く" \
        "$(yes_if conj_has_or "$(job_if "$TJ" ship)" "needs.verify.outputs.cooldown!='true'" "needs.cooldown-judge.result=='success'")"
    bad=""
    for j in regenerate edit verify verify-check verify-confirm verify-image; do
        case "$(job_if "$TJ" "$j")" in *"()"*) bad="$bad $j" ;; esac
    done
    check "regenerate edit verify verify-check verify-confirm verify-image の if は状態の関数を使わず、前のジョブがすべて通ったときだけ動く(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    bad=""
    for j in regenerate edit verify verify-check verify-confirm verify-image ship; do job_if_ok "$(job_if "$TJ" "$j")" || bad="$bad $j"; done
    check "regenerate edit verify verify-check verify-confirm verify-image ship の if が always() と failure() を使わず、括弧の外に || が無く、cancelled() を !cancelled() の && の項としてだけ使う(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    check "report の if が always() と github.ref == 'refs/heads/claude-auto-fix/run' を && でつないだ形である(if: $(job_if "$TJ" report))" \
        "$(yes_if conj_is "$(job_if "$TJ" report)" "always()" "$RUN_REF")"
    check "report は prepare regenerate edit verify verify-check verify-confirm verify-image ship のあと" "$(yes_if needs_has "$TJ" report prepare regenerate edit verify verify-check verify-confirm verify-image ship)"
fi

if want target_base; then
    # 起点の作り直しは、共通の手順(.github/actions/claude-auto-fix-base)にある。ジョブごとに、base の手順が渡す入力で、
    # 共通の手順の rebuild の手順を動かして確かめる
    hp=$(printf 'P\n' | sha256sum | cut -d' ' -f1)
    he=$(printf '' | sha256sum | cut -d' ' -f1)
    # 使い方: base_run <inputs.reason> <base.patch の中身> <base_sha256>。$j の base の手順が渡す入力で rebuild の手順を動かす
    base_run() {
        base_act "$j" rebuild base.patch "$2" "${BASE_MAP[@]}" "inputs.reason=$1" "needs.prepare.outputs.base_sha256=$3"
    }
    check "共通の手順の rebuild の手順が RUNNER_TEMP の下の base.patch を読む" \
        "$([ -n "$(SF=$BJ patch_paths action rebuild base.patch)" ] && echo true || echo false)"
    bad=""
    for v in commit=yes final=all; do
        SF=$BJ patch_run action rebuild base.patch '' inputs.reason=trigger inputs.base-sha=BASE0 inputs.main-sha=MAIN0 \
            "inputs.base-sha256=$he" inputs.commit=false inputs.final=none "inputs.$v"
        case "$?" in 0 | 97 | 98 | 99) bad="$bad $v" ;; esac
    done
    check "共通の手順の rebuild の手順が、入力 commit と final に決めていない値を受けると失敗する(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    # jb は「ジョブ:base のあとに動く手順の id:渡す入力 commit:渡す入力 final」
    for jb in regenerate:make:false:none edit:materials:false:none verify:apply:true:none verify-check:check:true:apply verify-confirm:confirm:true:apply verify-image:scan_check:false:apply cooldown-push:push:false:apply ship:ship:true:download; do
        IFS=: read -r j s cm fn <<<"$jb"
        bi=$(step_idx "$TJ" "$j" base)
        si=$(step_idx "$TJ" "$j" "$s")
        st=$(step_text "$TJ" "$j" base)
        [ -n "$st" ] || st='{}'
        in=$(base_inputs "$j" "${BASE_MAP[@]}" | sort)
        ex=$(printf 'inputs.%s\n' reason=trigger base-sha=BASE0 main-sha=MAIN0 base-sha256=SHA0 "commit=$cm" "final=$fn" \
            "final-sha256=$([ "$fn" = apply ] && echo FINAL0)" | sort)
        check "$j の base の手順が共通の手順を呼び、prepare の出力と、commit: $cm と final: $fn を渡す(渡す入力: $(tr '\n' ' ' <<<"$in"))" \
            "$(if [ "$(jq -r '.uses // ""' <<<"$st")" = '$/.github/actions/claude-auto-fix-base' ] && [ "$in" = "$ex" ] &&
                jq -e --argjson w "$st" '($w.with // {} | keys) - (.inputs | keys) | length == 0' "$BJ" >/dev/null; then echo true; else echo false; fi)"
        bad=""
        base_run trigger $'P\n' "$hp"
        e=$?
        g=$(git_calls)
        { [ "$e" -eq 0 ] && grep -q MAIN0 <<<"$g" && ! grep -q BASE0 <<<"$g" &&
            awk '/MAIN0/ { m = NR } /(^| )apply( |$)/ && /base\.patch/ && m && NR > m { a = 1 } END { exit !a }' <<<"$g"; } || bad="$bad trigger"
        [ "$(grep -cE '(^| )commit( |$)' <<<"$g")" = "$([ "$cm" = true ] && echo 1 || echo 0)" ] || bad="$bad commit"
        base_run red-check '' "$he"
        e=$?
        g=$(git_calls)
        { [ "$e" -eq 0 ] && grep -q BASE0 <<<"$g" && ! grep -q MAIN0 <<<"$g" && ! grep -qE '(^| )(apply|commit)( |$)' <<<"$g"; } || bad="$bad red-check"
        for r in trigger red-check; do
            base_run "$r" $'P\n' 0000
            case "$?" in 0 | 96 | 97 | 98 | 99) bad="$bad $r:SHA-256の違いを見逃す" ;; esac
        done
        check "$j の base の手順が、red-check では base_sha を、そのほかでは main_sha を checkout して base.patch を当て、$([ "$cm" = true ] && echo 当てた結果をコミットにし || echo コミットせず)、SHA-256 が base_sha256 と違えば失敗する(外れ:${bad:- なし})" \
            "$([ -z "$bad" ] && echo true || echo false)"
        check "$j の base の手順は $s の手順より前にある" "$([ "$bi" -ge 0 ] && [ "$si" -gt "$bi" ] && echo true || echo false)"
    done
fi

if want target_base_action; then
    check "共通の手順が target/ を fetch-depth: 0 と persist-credentials: false で1回だけ checkout する" \
        "$(jq '[.jobs.action.steps[]? | select(.uses // "" | startswith("actions/checkout@"))] as $c | ($c | length) == 1
            and $c[0].with.path == "target" and ($c[0].with["fetch-depth"] | tostring) == "0"
            and ($c[0].with["persist-credentials"] | tostring) == "false"' "$BJ")"
    ai=$(jq -r '[.jobs.action.steps[]? | if (.uses // "" | startswith("actions/checkout@")) then "checkout"
        elif (.uses // "" | startswith("actions/download-artifact@")) then "download:" + (.with.name // "") else .id // "" end] | join(" ")' "$BJ")
    check "共通の手順は、target/ の checkout、base-patch と final-patch の取り出し、rebuild、final の順に並ぶ(並び: ${ai:-なし})" \
        "$([ "$ai" = "checkout download:base-patch download:final-patch rebuild final" ] && echo true || echo false)"
    check "共通の手順が、成果物を RUNNER_TEMP に取り出す" \
        "$(jq "$JQ_NORM"' [.jobs.action.steps[]? | select(.uses // "" | startswith("actions/download-artifact@")) | .with.path | norm] as $p
            | ($p | length) == 2 and all($p[]; . == "runner.temp")' "$BJ")"
    df=$(jq -r 'first(.jobs.action.steps[]? | select(.with.name? == "final-patch")) // {} | .if // "true" | tostring' "$BJ")
    af=$(jq -r 'first(.jobs.action.steps[]? | select(.id == "final")) // {} | .if // "true" | tostring' "$BJ")
    bad=""
    for f in none download apply; do
        [ "$(subst_expr "\${{ $df }}" "inputs.final=$f")" = "$([ "$f" = none ] && echo false || echo true)" ] || bad="$bad final-patchの取り出し:$f"
        [ "$(subst_expr "\${{ $af }}" "inputs.final=$f")" = "$([ "$f" = apply ] && echo true || echo false)" ] || bad="$bad final:$f"
    done
    check "共通の手順は、入力 final が none でないときに final-patch を取り出し、apply のときだけ final の手順で当てる(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    check "共通の手順の出力 start は rebuild の手順の出力 start である" \
        "$([ "$(jq -r "$JQ_NORM"' .outputs.start.value | norm' "$BJ")" = steps.rebuild.outputs.start ] && echo true || echo false)"
    check "共通の手順に秘密の値とトークンが無い" "$(jq 'tojson | test("secrets|github\\.token") | not' "$BAJ")"
fi

if want target_tests_first; then
    # どのジョブでも、claude-auto-fix-<名前>.sh を呼ぶ手順の前に、tests/test-claude-auto-fix-<名前>.sh を流す手順がある
    jq -r '.jobs // {} | to_entries[] | .key as $j | (.value.steps // []) | to_entries[]
        | "\($j)\t\(.key)\t\(.value.run // "" | gsub("\n"; " "))"' "$TJ" >"$WORK/runs.tsv"
    miss=$(perl -F'\t' -lane '
        my ($j, $i, $r) = @F; $r //= "";
        while ($r =~ /(?<![-\w])test-claude-auto-fix-([a-z-]+)\.sh/g) { $t{"$j $1"} //= $i }
        while ($r =~ /(?<![-\w])claude-auto-fix-([a-z-]+)\.sh/g) { push @c, [$j, $i, $1] }
        END { for (@c) { my ($j, $i, $n) = @$_; my $k = "$j $n"; print "$j:$n" unless defined $t{$k} && $t{$k} < $i } }
    ' "$WORK/runs.tsv" | sort -u | tr '\n' ' ')
    calls=$(grep -cE '(^|[^-[:alnum:]_])claude-auto-fix-[a-z-]+\.sh' "$WORK/runs.tsv")
    check "スクリプトを呼ぶ前にそのテストを流す(足りない: ${miss:-なし})" \
        "$([ -z "$miss" ] && [ "$calls" -gt 0 ] && echo true || echo false)"
    # 今ある検査のスクリプトも、呼ぶジョブの中で、呼ぶ手順より前の手順でそのテストを流す
    miss=$(perl -F'\t' -lane '
        my ($j, $i, $r) = @F; $r //= "";
        my $n = qr/check-(?:container-scan|dependency-snapshot|dependency-cooldown|go-release-age|ci-tool-release-age)/;
        while ($r =~ /(?<![-\w])test-($n)\.sh/g) { $t{"$j $1"} //= $i }
        while ($r =~ /(?<![-\w])($n)\.sh/g) { push @c, [$j, $i, $1] }
        END { for (@c) { my ($j, $i, $n) = @$_; my $k = "$j $n"; print "$j:$n" unless defined $t{$k} && $t{$k} < $i } }
    ' "$WORK/runs.tsv" | sort -u | tr '\n' ' ')
    check "check-container-scan.sh などの今ある検査のスクリプトも、呼ぶ前にそのテストを流す(足りない: ${miss:-なし})" \
        "$([ -z "$miss" ] && echo true || echo false)"
fi

if want target_regenerate; then
    # regenerate ジョブが orval で作り直したコードの差分を成果物 generated-patch で edit ジョブに渡し、
    # edit ジョブが SHA-256 を確かめてから、Claude を動かす前に作業のフォルダに当てる
    GP='/claude-auto-fix-generated.patch'
    mk=$(step_text "$TJ" regenerate make)
    check "regenerate の make の手順が、claude-auto-fix-regenerate.sh make で RUNNER_TEMP の下に差分を書き、出力を GITHUB_OUTPUT に書く" \
        "$(if has "$mk" "claude-auto-fix-regenerate.sh make \\\"\$RUNNER_TEMP$GP\\\"" && has "$mk" ">>\\\"\$GITHUB_OUTPUT\\\""; then echo true; else echo false; fi)"
    check "regenerate の出力 sha256 は make の手順の出力である" \
        "$([ "$(jq -r "$JQ_NORM"' .jobs.regenerate.outputs.sha256 | norm' "$TJ")" = steps.make.outputs.sha256 ] && echo true || echo false)"
    ug=$(step_text "$TJ" regenerate upload_generated)
    check "regenerate の upload_generated の手順が、make の手順のあとに、成果物 generated-patch として差分を上げる" \
        "$(if [ "$(step_idx "$TJ" regenerate upload_generated)" -gt "$(step_idx "$TJ" regenerate make)" ] &&
            jq -e --arg p "$GP" '(.uses | startswith("actions/upload-artifact@")) and .with.name == "generated-patch"
                and (.with.path | gsub("\\s"; "")) == ("${{runner.temp}}" + $p) and .with["if-no-files-found"] == "error"' <<<"${ug:-{\}}" >/dev/null; then echo true; else echo false; fi)"
    check "regenerate は make の手順の前に Node.js と pnpm を入れ、Node.js の版は verify の作り直しの道具と verify-check の道具と同じである" \
        "$(if [ "$(step_idx "$TJ" regenerate tools_node)" -ge 0 ] && [ "$(step_idx "$TJ" regenerate tools_pnpm)" -ge 0 ] &&
            [ "$(step_idx "$TJ" regenerate tools_node)" -lt "$(step_idx "$TJ" regenerate make)" ] &&
            [ "$(step_idx "$TJ" regenerate tools_pnpm)" -lt "$(step_idx "$TJ" regenerate make)" ] &&
            [ -n "$(step_with "$TJ" regenerate tools_node node-version)" ] &&
            [ "$(step_with "$TJ" regenerate tools_node node-version)" = "$(step_with "$TJ" verify rebuild_tools_node node-version)" ] &&
            [ "$(step_with "$TJ" regenerate tools_node node-version)" = "$(step_with "$TJ" verify-check area_tools_node node-version)" ]; then echo true; else echo false; fi)"
    dg=$(step_text "$TJ" edit download_generated)
    check "edit の download_generated の手順が、成果物 generated-patch を RUNNER_TEMP に取り出す" \
        "$(if jq -e '(.uses | startswith("actions/download-artifact@")) and .with.name == "generated-patch"
                and (.with.path | gsub("\\s"; "")) == "${{runner.temp}}"' <<<"${dg:-{\}}" >/dev/null; then echo true; else echo false; fi)"
    ag=$(step_text "$TJ" edit apply_generated)
    check "edit の apply_generated の手順が、claude-auto-fix-regenerate.sh apply に差分と regenerate の出力 sha256 を渡す" \
        "$(if has "$ag" "claude-auto-fix-regenerate.sh apply \\\"\$RUNNER_TEMP$GP\\\" \\\"\$GENERATED_SHA256\\\"" &&
            [ "$(step_env "$TJ" edit apply_generated GENERATED_SHA256)" = needs.regenerate.outputs.sha256 ] &&
            jq -e '(.env | keys) == ["GENERATED_SHA256"]' <<<"${ag:-{\}}" >/dev/null; then echo true; else echo false; fi)"
    ord=""
    for s in base download_generated apply_generated materials run_claude; do ord="$ord $(step_idx "$TJ" edit "$s")"; done
    check "edit は base、download_generated、apply_generated、materials、run_claude の順に動く(順: $ord)" \
        "$(awk '{ for (i = 1; i <= NF; i++) { if ($i < 0 || (i > 1 && $i <= $(i - 1))) bad = 1 } } END { exit bad }' <<<"$ord" && echo true || echo false)"
fi

if want target_prepare_trivy; then
    pj=$(job_text "$TJ" prepare)
    check "prepare の prepare の手順が claude-auto-fix-prepare.sh を呼ぶ" "$(yes_if has "$(step_text "$TJ" prepare prepare)" "claude-auto-fix-prepare.sh")"
    td=$(step_env "$TJ" prepare prepare TRIVY_RESULTS_DIR)
    check "prepare の手順に TRIVY_RESULTS_DIR を渡す" "$([ -n "$td" ] && [ "$td" != null ] && echo true || echo false)"
    check "種類が container のとき、ランナーが ubuntu-24.04-arm で、本番の Dockerfile から linux/arm64 で組み立てる" \
        "$(if [ "$(subst_expr "$(jq -r ".jobs.prepare.\"runs-on\" // \"\"" "$TJ")" inputs.kind=container)" = ubuntu-24.04-arm ] && arm_builds prepare docker/backend/Dockerfile.prod && has "$pj" "verified-trivy"; then echo true; else echo false; fi)"
    pv=$(jq -r '[.jobs.prepare.steps[]? | (.uses // "" | test("verified-trivy"))] | index(true) // -1' "$TJ")
    check "prepare で、verified-trivy の手順が、Trivy で調べる scan の手順より前にある" \
        "$([ "$pv" -ge 0 ] && [ "$pv" -lt "$(step_idx "$TJ" prepare scan)" ] && echo true || echo false)"
    check "イメージを、文脈 ./backend で組み立てる" \
        "$(if [ "$(build_ctx prepare docker/backend/Dockerfile.prod)" = backend ]; then echo true; else echo false; fi)"
    tdir=$(canon_path "$(jq -r '.jobs.prepare.steps[]? | select(.id == "prepare") | .env.TRIVY_RESULTS_DIR // ""' "$TJ")")
    touts=$(trivy_outputs prepare | while IFS= read -r p; do canon_path "$p"; echo; done | sort | tr '\n' ' ')
    check "Trivy の結果を、TRIVY_RESULTS_DIR の最上位の trivy.json に書く(書く先: ${touts:-なし})" \
        "$(if [ -n "$tdir" ] && [ "$touts" = "$tdir/trivy.json " ]; then echo true; else echo false; fi)"
    check "docker/backend/Dockerfile.prod のイメージの結果を trivy.json に書く" \
        "$(if [ -n "$tdir" ] && [ "$(trivy_out_of prepare docker/backend/Dockerfile.prod)" = "$tdir/trivy.json" ]; then echo true; else echo false; fi)"
    check "成果物 trivy-results を保存の期間1日で、種類が container のときに上げる" \
        "$(if [ "$(step_with "$TJ" prepare upload_trivy name)" = trivy-results ] && [ "$(step_with "$TJ" prepare upload_trivy retention-days)" = 1 ] && has "$(step_if "$TJ" prepare upload_trivy)" "inputs.kind=='container'" && has "$(jq -r ".jobs.prepare.steps[]? | select(.id == \"upload_trivy\") | .uses // \"\"" "$TJ")" "actions/upload-artifact@"; then echo true; else echo false; fi)"
    check "成果物のフォルダは TRIVY_RESULTS_DIR と同じで、結果のファイルが最上位にある" \
        "$([ -n "$td" ] && [ "$(step_with "$TJ" prepare upload_trivy path)" = "$td" ] && echo true || echo false)"
fi

if want target_edit; then
    check "種類が container のとき、成果物 trivy-results を受け取る" \
        "$(if [ "$(step_with "$TJ" edit download_trivy name)" = trivy-results ] && has "$(step_if "$TJ" edit download_trivy)" "inputs.kind=='container'"; then echo true; else echo false; fi)"
    td=$(step_env "$TJ" edit materials TRIVY_RESULTS_DIR)
    check "materials の手順に、受け取ったフォルダを TRIVY_RESULTS_DIR で渡す" \
        "$([ -n "$td" ] && [ "$td" != null ] && [ "$(step_with "$TJ" edit download_trivy path)" = "$td" ] && echo true || echo false)"
    mt=$(step_text "$TJ" edit materials)
    md=$(stub_tree materials .github/scripts/claude-auto-fix-materials.sh)
    bad=""
    for k in dependabot codeql container; do
        : >"$md/stub_log"
        run_step edit materials "$md" "inputs.kind=$k" inputs.key=KEY0 inputs.reason=trigger inputs.pr= inputs.checks=ICHECKS0 \
            inputs.detail=DETAIL0 needs.prepare.outputs.checks=PCHECKS0 github.token=TOKEN0 "runner.temp=$md/rt" "github.workspace=$md" >/dev/null 2>&1
        e=$?
        ar=$(cut -f3 "$md/stub_log")
        want_c=ICHECKS0 not_c=PCHECKS0
        [ "$k" != dependabot ] || { want_c=PCHECKS0 not_c=ICHECKS0; }
        { [ "$e" -eq 0 ] && [ "$(wc -l <"$md/stub_log")" -eq 1 ] && [ "$(cut -f1 "$md/stub_log")" = claude-auto-fix-materials.sh ] &&
            grep -qw "$want_c" <<<"$ar" && ! grep -qw "$not_c" <<<"$ar"; } || bad="$bad $k"
    done
    check "materials の手順が、種類が dependabot のときは prepare の出力 checks を、ほかでは入力 checks を claude-auto-fix-materials.sh に渡す(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    check "materials の手順が claude-auto-fix-materials.sh を、run_claude の手順が claude-auto-fix-run-claude.sh を、この順に呼ぶ" \
        "$(if has "$mt" "claude-auto-fix-materials.sh" && has "$(step_text "$TJ" edit run_claude)" "claude-auto-fix-run-claude.sh" && [ "$(step_idx "$TJ" edit run_claude)" -gt "$(step_idx "$TJ" edit materials)" ] && [ "$(step_idx "$TJ" edit materials)" -ge 0 ]; then echo true; else echo false; fi)"
    check "verified-claude で CLI を入れる" "$(yes_if has "$(job_text "$TJ" edit)" "verified-claude")"
fi

if want target_verify_order; then
    # 手順の id から段を決め、段が順に並ぶことを確かめる。1行は「ジョブ|段を決める jq の式|段の数」である
    bad=""
    while IFS='|' read -r j n f; do
        order=$(jq -r --arg j "$j" "[.jobs[\$j].steps[]?.id // \"\" | $f] | map(tostring) | join(\" \")" "$TJ")
        jq -ne --arg o "$order" --argjson n "$n" '($o | split(" ") | map(select(. != "") | tonumber)) as $a
            | ($a | length) > 0 and $a == ($a | sort) and ([range(0; $n)] - $a | length) == 0' >/dev/null || bad="$bad $j($order)"
    done <<'EOF'
verify|4|if . == "base" then 0 elif startswith("rebuild_tools") then 1 elif . == "apply" then 2 elif . == "upload_final" then 3 else empty end
verify-check|3|if . == "base" then 0 elif startswith("area_tools") then 1 elif . == "check" then 2 else empty end
verify-confirm|5|if . == "alert" then 0 elif . == "base" then 1 elif startswith("confirm_tools") then 2 elif startswith("codeql_") then 3 elif . == "confirm" then 4 else empty end
EOF
    check "3つのジョブの手順が、決めた段の順に並ぶ(外れ:${bad:- なし})" "$([ -z "$bad" ] && echo true || echo false)"
    check "check の手順は verify-check の最後の手順である" \
        "$(jq '.jobs."verify-check".steps // [] | (length > 0) and (last | .id == "check")' "$TJ")"
    # check が動かすコードの影響を、apply と confirm が受けないように、3つを別のランナーで動かす
    vm=$(jq -r '.jobs // {} | to_entries[] | .key as $j | .value.steps[]?.run // "" | scan("claude-auto-fix-verify[.]sh (apply|check|confirm)") | "\($j):\(.[0])"' "$TJ" | LC_ALL=C sort | tr '\n' ' ')
    check "claude-auto-fix-verify.sh の apply check confirm を、それぞれ verify、verify-check、verify-confirm のジョブだけが1回ずつ呼ぶ(呼び方: ${vm:-なし})" \
        "$([ "$vm" = "verify-check:check verify-confirm:confirm verify:apply " ] && echo true || echo false)"
    check "apply check confirm の手順が claude-auto-fix-verify.sh のそれぞれの形を呼ぶ" \
        "$(if has "$(step_text "$TJ" verify apply)" "claude-auto-fix-verify.sh apply" && has "$(step_text "$TJ" verify-check check)" "claude-auto-fix-verify.sh check" && has "$(step_text "$TJ" verify-confirm confirm)" "claude-auto-fix-verify.sh confirm"; then echo true; else echo false; fi)"
    bad=""
    while IFS=$'\t' read -r j s; do
        [ -n "$s" ] || continue
        i=$(step_if "$TJ" "$j" "$s")
        case "$s" in
        area_tools_node | area_tools_pnpm) p="contains(needs.verify.outputs.areas,'frontend')" ;;
        area_tools*) p="contains(needs.verify.outputs.areas,'backend_go')" ;;
        codeql_*) p="inputs.kind=='codeql'" ;;
        esac
        if [ "$i" != "$p" ] && [ "${i#"$p"&&}" = "$i" ]; then bad="$bad $s"; continue; fi
        no_top_or "$i" || { bad="$bad $s"; continue; }
        case "$i" in *'always()'* | *'cancelled()'* | *'failure()'*) bad="$bad $s" ;; esac
    done < <(jq -r '.jobs // {} | to_entries[] | .key as $j | .value.steps[]?.id // "" | select(startswith("area_tools") or startswith("codeql_")) | "\($j)\t\(.)"' "$TJ")
    check "変わった領域の道具は領域が変わったときだけ、CodeQL は種類が codeql のときだけ動く(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    gi=$(jq -r '.jobs."verify-confirm".steps[]? | select(.id == "confirm_tools_go") | .if // "true"' "$TJ")
    bad=""
    for k in npm go-stdlib go-module codeql container dependabot; do
        case "$k" in go-* | codeql) w=true ;; *) w=false ;; esac
        [ "$(subst_expr "\${{ $gi }}" "inputs.kind=$k")" = "$w" ] || bad="$bad $k"
    done
    check "verify-confirm は、種類が go-stdlib と go-module と codeql のときだけ Go を入れる(外れ:${bad:- なし})" "$([ -z "$bad" ] && echo true || echo false)"
    check "check と confirm は if を持たず、前の手順が通ればいつも動く" \
        "$([ "$(step_idx "$TJ" verify-check check)" -ge 0 ] && [ -z "$(step_if "$TJ" verify-check check)" ] && [ "$(step_idx "$TJ" verify-confirm confirm)" -ge 0 ] && [ -z "$(step_if "$TJ" verify-confirm confirm)" ] && echo true || echo false)"
    check "alert は種類が codeql のときだけ動く" "$([ "$(step_if "$TJ" verify-confirm alert)" = "inputs.kind=='codeql'" ] && echo true || echo false)"
    check "apply は if を持たず、いつも動く" "$([ "$(step_idx "$TJ" verify apply)" -ge 0 ] && [ -z "$(step_if "$TJ" verify apply)" ] && echo true || echo false)"
    check "Claude の変更の成果物は、edit が ok を出したときだけ取り出す" \
        "$(if [ "$(step_if "$TJ" verify claude_patch)" = "needs.edit.outputs.outcome=='ok'" ] && [ "$(step_with "$TJ" verify claude_patch name)" = claude-patch ]; then echo true; else echo false; fi)"
    ed=$(stub_tree empty_claude_patch)
    echo stale >"$ed/rt/claude-auto-fix-claude.patch"
    run_step verify empty_claude_patch "$ed" >/dev/null 2>&1
    e=$?
    check "edit が ok を出さなかったときは、空の Claude の変更を apply より前に置く" \
        "$(if [ "$(step_if "$TJ" verify empty_claude_patch)" = "needs.edit.outputs.outcome!='ok'" ] && [ "$e" -eq 0 ] &&
            [ -f "$ed/rt/claude-auto-fix-claude.patch" ] && [ ! -s "$ed/rt/claude-auto-fix-claude.patch" ] &&
            [ "$(step_idx "$TJ" verify empty_claude_patch)" -lt "$(step_idx "$TJ" verify apply)" ] &&
            [ "$(step_idx "$TJ" verify claude_patch)" -lt "$(step_idx "$TJ" verify apply)" ]; then echo true; else echo false; fi)"
    check "最後の差分の成果物は、apply が最後の差分を書いたときだけ上げる" \
        "$(if [ "$(step_if "$TJ" verify upload_final)" = "steps.apply.outputs.outcome==''" ] && [ "$(step_with "$TJ" verify upload_final name)" = final-patch ]; then echo true; else echo false; fi)"
fi

if want target_verify_outputs; then
    # 使い方: out <出力の名前> [ジョブ]
    out() { jq -r --arg o "$1" --arg j "${2:-verify}" "$JQ_NORM"' .jobs[$j].outputs[$o] | norm' "$TJ"; }
    check "verify の出力 outcome は apply の、verify-check の出力 outcome は check の、verify-confirm の出力 outcome は confirm の手順の出力である" \
        "$([ "$(out outcome)" = steps.apply.outputs.outcome ] && [ "$(out outcome verify-check)" = steps.check.outputs.outcome ] && [ "$(out outcome verify-confirm)" = steps.confirm.outputs.outcome ] && echo true || echo false)"
    check "出力 areas は apply の手順の出力である" "$([ "$(out areas)" = "steps.apply.outputs.areas" ] && echo true || echo false)"
    # check が動かすコードの影響を、outcome のほかの値でほかのジョブに渡さないためである
    check "verify-check の出力は outcome だけである" "$(jq '.jobs."verify-check".outputs // {} | keys == ["outcome"]' "$TJ")"
    check "出力 cooldown は apply の手順の出力である" "$([ "$(out cooldown)" = "steps.apply.outputs.cooldown" ] && echo true || echo false)"
    check "出力 final_sha256 は apply の手順の出力 sha256 である" "$([ "$(out final_sha256)" = "steps.apply.outputs.sha256" ] && echo true || echo false)"
fi

if want target_verify_codeql; then
    al=$(step_text "$TJ" verify-confirm alert)
    check "alert は verify-confirm ジョブの最初の手順である" "$([ "$(step_idx "$TJ" verify-confirm alert)" = 0 ] && echo true || echo false)"
    ad=$(stub_tree alert bin/gh)
    echo '{"number":7,"state":"open","rule":{"id":"R0"},"most_recent_instance":{"category":"C0","location":{"path":"P0"}}}' >"$ad/gh_json"
    run_step verify-confirm alert "$ad" inputs.key=7 inputs.kind=codeql github.token=TOKEN0 "runner.temp=$ad/rt" "github.workspace=$ad" >/dev/null 2>&1
    e=$?
    check "alert が、入力 key の警告の rule_id と path と category を \$RUNNER_TEMP/codeql-alert.json に書く" \
        "$(if [ "$e" -eq 0 ] && grep -q 'code-scanning/alerts/7\( \|$\)' <(cut -f3 "$ad/stub_log") && [ "$(cut -f6 "$ad/stub_log" | sort -u)" = TOKEN0 ] &&
            jq -e '{rule_id, path, category} == {"rule_id":"R0","path":"P0","category":"C0"}' "$ad/rt/codeql-alert.json" >/dev/null 2>&1 &&
            [ "$(find "$ad/rt" -type f | wc -l)" -eq 1 ]; then echo true; else echo false; fi)"
    vj=$(job_text "$TJ" verify-confirm)
    n_vj=$(token_count "$vj")
    n_al=$(token_count "$al")
    check "verify-confirm ジョブでは GITHUB_TOKEN を alert の手順にだけ渡す(ジョブ $n_vj、手順 $n_al)" \
        "$([ "$n_al" -gt 0 ] && [ "$n_vj" = "$n_al" ] && echo true || echo false)"
    cq_init=$(jq -r 'first(.jobs[]?.steps[]? | .uses // "" | select(startswith("github/codeql-action/init@"))) // "none"' "$CJ")
    cq_an=$(jq -r 'first(.jobs[]?.steps[]? | .uses // "" | select(startswith("github/codeql-action/analyze@"))) // "none"' "$CJ")
    check "codeql_init が codeql.yaml と同じ版の init に source-root: target を渡す" \
        "$(if [ "$(step_with "$TJ" verify-confirm codeql_init source-root)" = target ] && [ "$(jq -r ".jobs[\"verify-confirm\"].steps[]? | select(.id == \"codeql_init\") | .uses" "$TJ")" = "$cq_init" ]; then echo true; else echo false; fi)"
    check "codeql_build が working-directory: target で動く" \
        "$([ "$(jq -r '.jobs."verify-confirm".steps[]? | select(.id == "codeql_build") | ."working-directory" // ""' "$TJ")" = target ] && echo true || echo false)"
    sarif=$(step_with "$TJ" verify-confirm codeql_analyze output)
    # checkout_path は ${{ }} の後ろに文字が続くため、正規化せずに空白だけを除いて比べる
    cpath=$(jq -r '.jobs."verify-confirm".steps[]? | select(.id == "codeql_analyze") | .with.checkout_path // "" | gsub("\\s+"; "")' "$TJ")
    check "codeql_analyze が codeql.yaml と同じ版の analyze に checkout_path: target のパスを渡し、上げずに SARIF を書く" \
        "$(if [ "$cpath" = "\${{github.workspace}}/target" ] && [ "$(step_with "$TJ" verify-confirm codeql_analyze upload)" = never ] && [ "$(step_with "$TJ" verify-confirm codeql_analyze upload-database)" = false ] && has "$sarif" "codeql-sarif" && [ "$(jq -r ".jobs[\"verify-confirm\"].steps[]? | select(.id == \"codeql_analyze\") | .uses" "$TJ")" = "$cq_an" ]; then echo true; else echo false; fi)"
    check "init、ビルド、analyze の順に並ぶ" \
        "$(if [ "$(step_idx "$TJ" verify-confirm codeql_init)" -ge 0 ] && [ "$(step_idx "$TJ" verify-confirm codeql_build)" -gt "$(step_idx "$TJ" verify-confirm codeql_init)" ] && [ "$(step_idx "$TJ" verify-confirm codeql_analyze)" -gt "$(step_idx "$TJ" verify-confirm codeql_build)" ]; then echo true; else echo false; fi)"
    check "confirm に CODEQL_SARIF_DIR として analyze の出力のフォルダを渡す" \
        "$([ -n "$sarif" ] && [ "$(step_env "$TJ" verify-confirm confirm CODEQL_SARIF_DIR)" = "$sarif" ] && echo true || echo false)"
fi

if want target_verify_checkout; then
    # target/ の checkout は、base の手順が呼ぶ共通の手順の中にある(target_base_action が確かめる)
    for j in verify verify-check verify-confirm; do
        check "$j ジョブは target/ を自分で checkout せず、base の手順で共通の手順を呼ぶ" \
            "$(if [ "$(jq --arg j "$j" '[.jobs[$j].steps[]? | select((.uses // "" | startswith("actions/checkout@")) and .with.path == "target")] | length' "$TJ")" = 0 ] && [ "$(jq -r --arg j "$j" 'first(.jobs[$j].steps[]? | select(.id == "base")) // {} | .uses // ""' "$TJ")" = '$/.github/actions/claude-auto-fix-base' ]; then echo true; else echo false; fi)"
        check "$j ジョブは依存のキャッシュを保存しない" \
            "$(jq --arg j "$j" '[.jobs[$j].steps[]? | select(
                (.uses // "" | test("^actions/cache(/save)?@"))
                or ((.uses // "" | startswith("actions/setup-go@")) and ((.with.cache | tostring) != "false"))
                or ((.with.cache // false | tostring) as $c | $c != "false" and $c != ""))] | length == 0' "$TJ")"
    done
    for j in verify-check verify-confirm; do
        check "$j の base の手順が final.patch の SHA-256 を verify の出力と比べ、同じときだけ当てる(外れ:$(final_bad "$j"))" \
            "$([ -z "$(final_bad "$j")" ] && echo true || echo false)"
    done
fi

if want target_verify_image; then
    vi=$(job_text "$TJ" verify-image)
    check "ランナーが ubuntu-24.04-arm で、本番の Dockerfile から linux/arm64 で組み立て、Trivy で調べる" \
        "$(if [ "$(jq -r ".jobs.\"verify-image\".\"runs-on\" // \"\"" "$TJ")" = "ubuntu-24.04-arm" ] && arm_builds verify-image target/docker/backend/Dockerfile.prod && has "$vi" "verified-trivy"; then echo true; else echo false; fi)"
    check "base の手順が final.patch の SHA-256 を verify の出力と比べ、同じときだけ当てる(外れ:$(final_bad verify-image))" \
        "$([ -z "$(final_bad verify-image)" ] && echo true || echo false)"
    check "イメージを、final.patch を当てた target/ の Dockerfile から、文脈 target/backend で組み立てる" \
        "$(if [ "$(build_ctx verify-image target/docker/backend/Dockerfile.prod)" = target/backend ] && [ -z "$(build_ctx verify-image docker/backend/Dockerfile.prod)" ]; then echo true; else echo false; fi)"
    bi=$(jq -r '[.jobs."verify-image".steps[]? | (.run // "" | test("docker\\s+buildx\\s+build"))] | to_entries | map(select(.value) | .key) | map(tostring) | join(" ")' "$TJ")
    fi_=$(step_idx "$TJ" verify-image base)
    si=$(step_idx "$TJ" verify-image scan_check)
    check "イメージを組み立てる手順は base のあと、scan_check の前にある(番号: ${bi:-なし})" \
        "$(jq -n --arg b "$bi" --argjson f "$fi_" --argjson s "$si" '($b | split(" ") | map(select(. != "") | tonumber)) as $a | ($a | length) > 0 and $f >= 0 and ($a | all(. > $f and . < $s))')"
    itag=$(build_tag verify-image target/docker/backend/Dockerfile.prod)
    tl=$(trivy_lines verify-image)
    iout=$(awk -F'\t' -v t="$itag" '$2 == t { print $1 }' <<<"$tl")
    check "イメージを1つだけ組み立て、Trivy で1回だけ調べて、結果をファイルに書く(${itag:-なし} → ${iout:-なし})" \
        "$(if one_line "$itag" && one_line "$iout" && [ "$(build_lines verify-image | wc -l)" -eq 1 ] && [ "$(printf '%s\n' "$tl" | grep -c .)" -eq 1 ]; then echo true; else echo false; fi)"
    ti=$(jq -r '[.jobs."verify-image".steps[]? | (.run // "" | test("(^|\n|[ \t;&|(])trivy[ \t]"))] | to_entries | map(select(.value) | .key) | map(tostring) | join(" ")' "$TJ")
    vt=$(jq -r '[.jobs."verify-image".steps[]? | (.uses // "" | test("verified-trivy"))] | index(true) // -1' "$TJ")
    check "Trivy で調べる手順は、verified-trivy とイメージを組み立てる手順のあと、scan_check までにある(番号: ${ti:-なし})" \
        "$(jq -n --arg t "$ti" --arg b "$bi" --argjson v "$vt" --argjson s "$si" '($t | split(" ") | map(select(. != "") | tonumber)) as $a | ($b | split(" ") | map(select(. != "") | tonumber)) as $c | ($a | length) > 0 and ($c | length) > 0 and $v >= 0 and ($a | all(. > $v and . >= ($c | max) and . <= $s))')"
    sd=$(scan_tree)
    while IFS= read -r p; do
        [ -z "$p" ] || mkdir -p "$(dirname "$(scan_path "$sd" "$(canon_path "$p")")")"
    done < <(trivy_outputs verify-image)
    ia=$(realpath -m "$(scan_path "$sd" "$(canon_path "$iout")")")
    scan_run "$sd" 0 - CVE-2099-0001
    e=$?
    want=$(printf '%s\tarm64\t%s\treport\n' "$ia" "$sd/.github/container-scan-suppressions.json")
    check "scan_check の手順が、Trivy の結果について、check-container-scan.sh を arm64 と .github/container-scan-suppressions.json と report で1回呼ぶ" \
        "$([ "$e" -eq 0 ] && [ "$(sort "$sd/stub_log")" = "$want" ] && echo true || echo false)"
    bad=""
    while read -r rc hit id exp name; do
        [ -n "$rc" ] || continue
        case "$hit" in image) hit=$ia ;; esac
        scan_run "$sd" "$rc" "$hit" "$id"
        e=$?
        case "$exp:$e" in
        pass:0 | fail:[1-9] | fail:[1-9][0-9] | fail:[1-9][0-9][0-9]) [ "$e" -ne 98 ] && [ "$e" -ne 99 ] || bad="$bad $name" ;;
        *) bad="$bad $name" ;;
        esac
    done <<'EOF'
1 - CVE-2099-0001 pass 止める脆弱性がほかにある
0 image CVE-2099-00010 pass 似たIDだけがある
0 image CVE-2099-0001 fail イメージにある
1 image CVE-2099-0001 fail 止める脆弱性として出る
2 - CVE-2099-0001 fail 結果を読めない
EOF
    check "scan_check の手順が、入力 key と同じ ID の脆弱性がイメージに残るときと、結果を読めないときだけ失敗する(違った場合:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
fi

if want target_report_steps; then
    r=$(step_idx "$TJ" report record)
    u=$(step_idx "$TJ" report upload_outcome)
    n=$(step_idx "$TJ" report notify)
    check "record、成果物 outcome を上げる手順、notify の順に並ぶ" "$([ "$r" -ge 0 ] && [ "$u" -gt "$r" ] && [ "$n" -gt "$u" ] && echo true || echo false)"
    check "record の手順が claude-auto-fix-report.sh record を呼び、JOB_RESULTS を受け取る" \
        "$(if has "$(step_text "$TJ" report record)" "claude-auto-fix-report.sh record" && jr=$(step_env "$TJ" report record JOB_RESULTS) && [ -n "$jr" ] && [ "$jr" != null ] && has "$jr" "needs.prepare.result"; then echo true; else echo false; fi)"
    check "upload_outcome の手順が成果物 outcome を、保存の期間7日で上げる" \
        "$(if [ "$(step_with "$TJ" report upload_outcome name)" = outcome ] && [ "$(step_with "$TJ" report upload_outcome retention-days)" = 7 ] && has "$(jq -r ".jobs.report.steps[]? | select(.id == \"upload_outcome\") | .uses // \"\"" "$TJ")" "actions/upload-artifact@"; then echo true; else echo false; fi)"
    # record に渡す OUTCOME は、最も後ろで結果を出したジョブの outcome である。edit と verify-check と verify-confirm の ok は途中の結果なので渡さず、
    # どのジョブも結果を出していなければ空にする(record が JOB_RESULTS から決める)。
    # cooldown-judge の出力 result は、ジョブが通り、blocked のときだけ結果にする(ship は ship に進むこと、fail と
    # ジョブの失敗は、record が JOB_RESULTS から決める)。
    # 1行は「prepare edit verify verify-check verify-confirm cooldown-judge の出力 result cooldown-judge のジョブの結果 ship 期待」で、- は空を表す
    oe=$(jq -r '.jobs.report.steps[]? | select(.id == "record") | .env.OUTCOME // ""' "$TJ")
    bad=""
    while read -r p e v vc vf c cj s want_o; do
        [ -n "$p" ] || continue
        got=$(subst_expr "$oe" "needs.prepare.outputs.outcome=${p#-}" "needs.edit.outputs.outcome=${e#-}" \
            "needs.verify.outputs.outcome=${v#-}" "needs.verify-check.outputs.outcome=${vc#-}" \
            "needs.verify-confirm.outputs.outcome=${vf#-}" "needs.cooldown-judge.outputs.result=${c#-}" \
            "needs.cooldown-judge.result=${cj#-}" "needs.ship.outputs.outcome=${s#-}") || got="式を読めない"
        [ "$got" = "${want_o#-}" ] || bad="$bad $p,$e,$v,$vc,$vf,$c,$cj,$s=>${got:-空}"
    done <<'EOF'
gone - - - - - skipped - gone
- unavailable - - - - skipped - unavailable
- key - - - - skipped - key
- unfixed - - - - skipped - unfixed
- ok unfixed - - - skipped - unfixed
- ok blocked - - - skipped - blocked
- ok - unfixed - - skipped - unfixed
- ok - gone - - skipped - unfixed
- ok - ok unfixed - skipped - unfixed
- ok - ok - - skipped - -
- ok - ok ok - skipped - -
- ok - ok ok - skipped pr pr
- ok - ok ok - skipped skipped skipped
- ok - ok ok - skipped unfixed unfixed
- ok - - - - - - -
- - - - - - - - -
- ok - ok ok blocked success - blocked
- ok - ok ok blocked failure - -
- ok - ok ok blocked cancelled - -
- ok - ok ok ship success pr pr
- ok - ok ok ship success - -
- ok - ok ok ship failure - -
- ok - ok ok fail failure - -
EOF
    check "record の手順の OUTCOME が、最も後ろで結果を出したジョブの outcome で、edit と verify-check と verify-confirm の ok と cooldown-judge の ship と fail を渡さない(外れ:${bad:- なし})" \
        "$([ -n "$oe" ] && [ "$oe" != null ] && [ -z "$bad" ] && echo true || echo false)"
    rd=$(stub_tree report .github/scripts/claude-auto-fix-report.sh)
    run_step report notify "$rd" needs.edit.outputs.outcome=EO0 steps.record.outputs.result=RR0 steps.record.outputs.cause=RC0 inputs.kind=codeql inputs.key=KEY0 \
        github.token=TOKEN0 "runner.temp=$rd/rt" "github.workspace=$rd" >/dev/null 2>&1
    e=$?
    check "notify の手順が、EDIT_OUTCOME に edit の結果を、引数に record の結果を渡して claude-auto-fix-report.sh notify を呼ぶ" \
        "$(if [ "$e" -eq 0 ] && [ "$(wc -l <"$rd/stub_log")" -eq 1 ] && [ "$(cut -f1 "$rd/stub_log")" = claude-auto-fix-report.sh ] &&
            [ "$(cut -f3 "$rd/stub_log" | cut -d' ' -f1-2)" = "notify RR0" ] && [ "$(cut -f10 "$rd/stub_log" | cut -d'|' -f1)" = EO0 ]; then echo true; else echo false; fi)"
    # 理由の種類は、record が止まったジョブから決めたものを渡す
    nc=$(step_env "$TJ" report notify CAUSE)
    check "notify の手順が、record が決めた理由の種類を引数に渡す(CAUSE: ${nc:-なし})" \
        "$(if [ "$nc" = steps.record.outputs.cause ] && grep -q 'RC0' "$rd/stub_log"; then echo true; else echo false; fi)"
fi

if want target_job_results; then
    jr=$(step_env "$TJ" report record JOB_RESULTS)
    miss=""
    for j in "${RESULT_JOBS[@]}"; do
        grep -qE "needs(\\.$j|\\['$j'\\])\\.result" <<<"$jr" || miss="$miss $j"
    done
    check "JOB_RESULTS に、cooldown の3つのジョブを含む prepare から ship までのすべての結果が入る(足りない:${miss:- なし})" \
        "$([ -z "$miss" ] && echo true || echo false)"
    jmaps=()
    for j in "${RESULT_JOBS[@]}"; do jmaps+=("needs.$j.result=r-$j"); done
    jv=$(subst_expr "$(jq -r '.jobs.report.steps[]? | select(.id == "record") | .env.JOB_RESULTS // ""' "$TJ")" "${jmaps[@]}")
    check "JOB_RESULTS は、ジョブの名前ごとにそのジョブの結果を入れた JSON である" \
        "$(jq -n --argjson v "${jv:-null}" '$ARGS.positional | map({(.): ("r-" + .)}) | add | . == $v' --args "${RESULT_JOBS[@]}" 2>/dev/null || echo false)"
    check "report の needs に、そのすべてのジョブがある" "$(yes_if needs_has "$TJ" report "${RESULT_JOBS[@]}")"
fi

if want target_cleanup; then
    check "cleanup は report のあとに、always() と github.ref == 'refs/heads/claude-auto-fix/run' を && でつないだ if で動く(if: $(job_if "$TJ" cleanup))" \
        "$(if needs_has "$TJ" cleanup report && conj_is "$(job_if "$TJ" cleanup)" "always()" "$RUN_REF"; then echo true; else echo false; fi)"
    check "cleanup の権限は actions: write だけである" "$(yes_if perm_is "$TJ" cleanup '{"actions":"write"}')"
    cd_=$(stub_tree cleanup bin/gh)
    echo '{"artifacts":[{"name":"outcome","id":101},{"name":"trivy-results","id":102},{"name":"base-patch","id":103}]}' >"$cd_/gh_json"
    run_step cleanup cleanup "$cd_" github.token=TOKEN0 github.run_id=RUN0 "runner.temp=$cd_/rt" "github.workspace=$cd_" >/dev/null 2>&1
    e=$?
    dl=$(cut -f3 "$cd_/stub_log" | grep -E '(^| )DELETE( |$)' | grep -oE 'artifacts/[0-9]+' | sort | tr '\n' ' ')
    check "cleanup の手順が、成果物 outcome のほかの成果物をすべて消し、outcome を残す(消した: ${dl:-なし})" \
        "$(if [ "$e" -eq 0 ] && [ "$dl" = "artifacts/102 artifacts/103 " ] && grep -q 'repos/o/r/actions/runs/RUN0/artifacts' "$cd_/stub_log" && [ "$(cut -f6 "$cd_/stub_log" | sort -u)" = TOKEN0 ]; then echo true; else echo false; fi)"
fi

if want target_timeouts; then
    check "打ち切りは prepare 45、regenerate 20、edit 40、verify 45、verify-check 120、verify-confirm 60、verify-image 60、ship 15、report 15、cleanup 10 分である" \
        "$(jq '[.jobs | (.prepare, .regenerate, .edit, .verify, ."verify-check", ."verify-confirm", ."verify-image", .ship, .report, .cleanup) | ."timeout-minutes" | tostring]
            == ["45","20","40","45","120","60","60","15","15","10"]' "$TJ")"
fi

if want target_cooldown_push_if; then
    check "cooldown-push の if が verify の出力 cooldown を読む" \
        "$(yes_if conj_has "$(job_if "$TJ" cooldown-push)" "needs.verify.outputs.cooldown=='true'")"
    check "cooldown-push は verify-confirm ジョブが通ったときだけ動く" \
        "$(yes_if conj_has "$(job_if "$TJ" cooldown-push)" "needs.verify-confirm.result=='success'")"
    # 一時のブランチの名前は fix/claude-auto-fix-cooldown-<kind>-<key のスラグ> で、出力 branch に同じ名前を出す
    patch_run cooldown-push push final.patch '' inputs.kind=go-module inputs.key=golang.org/x/net@V0.1
    e=$?
    pb=$(sed -n 's/^branch=//p' "$WORK/patch/out" 2>/dev/null)
    check "cooldown-push が一時のブランチ fix/claude-auto-fix-cooldown-<種類>-<key のスラグ> に push し、その名前を出力 branch に出す(出力: ${pb:-なし})" \
        "$(if [ "$e" -eq 0 ] && [ "$pb" = fix/claude-auto-fix-cooldown-go-module-golang-org-x-net-v0-1 ] && grep -qF "refs/heads/$pb" < <(git_calls | grep -E '(^| )push( |$)') && [ "$(jq -r "$JQ_NORM"' .jobs."cooldown-push".outputs.branch | norm' "$TJ")" = steps.push.outputs.branch ] && [ "$(jq -r "$JQ_NORM"' .jobs."cooldown-push".outputs.sha | norm' "$TJ")" = steps.push.outputs.sha ]; then echo true; else echo false; fi)"
    # GitHub は .github/workflows/ を変えるコミットを GITHUB_TOKEN で push させないので、GitHub App の鍵で push する。
    # gh auth setup-git が GH_TOKEN の鍵を git に渡したあとに、git push が同じ GH_TOKEN のもとで動くこと
    ga=$(awk -F'\t' '$1 == "gh" && $3 == "auth setup-git" && $6 == "BOT0" && !g { g = NR }
        $1 == "git" && $3 ~ /(^| )push( |$)/ { p = NR; t = $6 } END { if (g && p > g && t == "BOT0") print "yes" }' "$WORK/patch/stub_log" 2>/dev/null)
    check "cooldown-push の push の手順が、GH_TOKEN の GitHub App の鍵で gh auth setup-git を動かしてから push する" \
        "$([ "$e" -eq 0 ] && [ "$ga" = yes ] && echo true || echo false)"
    check "cooldown-push の権限は contents: read だけである" "$(yes_if perm_is "$TJ" cooldown-push '{"contents":"read"}')"
    cp=$(job_text "$TJ" cooldown-push)
    check "cooldown-push が final.patch を確かめて当て、一時のブランチ fix/claude-auto-fix-cooldown- に push する" \
        "$(if has "$cp" "fix/claude-auto-fix-cooldown-" && [ "$(step_with "$TJ" cooldown-push base final-sha256)" = needs.verify.outputs.final_sha256 ]; then echo true; else echo false; fi)"
    check "cooldown-push の base の手順が final.patch の SHA-256 を verify の出力と比べ、同じときだけ当て、push の手順が push する(外れ:$(final_bad cooldown-push))" \
        "$(if [ -z "$(final_bad cooldown-push)" ] && { patch_run cooldown-push push final.patch '' inputs.kind=container inputs.key=KEY0 github.run_id=RUN0; grep -q 'fix/claude-auto-fix-cooldown-' < <(git_calls | grep -E '(^| )push( |$)'); }; then echo true; else echo false; fi)"
    # 共通の手順は GitHub がこのワークフローのファイルと同じコミットから読む。GitHub App の鍵を持つこのジョブの
    # 作業のフォルダの最上位に、直す対象のコードも Claude が変えたコードも置かない
    check "cooldown-push が、自分の手順では何も checkout しない" \
        "$(jq '[.jobs."cooldown-push".steps[]? | select(.uses // "" | startswith("actions/checkout@"))] | length == 0' "$TJ")"
fi

if want target_cooldown_graph; then
    check "cooldown-graph の権限は contents: read だけである" "$(yes_if perm_is "$TJ" cooldown-graph '{"contents":"read"}')"
    check "cooldown-graph が、一時のブランチのコミットを target/ に checkout する" \
        "$(jq '.jobs."cooldown-graph" as $g | [$g.steps[]? | select((.uses // "" | startswith("actions/checkout@")) and .with.path == "target") | .with.ref] | length == 1 and (.[0] | test("needs\\.cooldown-push\\.outputs\\.sha"))' "$TJ")"
    check "cooldown-graph が、target/backend/go.mod の Go をキャッシュを使わずに入れる" \
        "$(jq '.jobs."cooldown-graph" as $g | [$g.steps[]? | select(.uses // "" | startswith("actions/setup-go@")) | .with] == [{"go-version-file": "target/backend/go.mod", "cache": false}]' "$TJ")"
    check "cooldown-graph が、一覧を作る前に、部品が go.sum の検査の値と合うことを確かめる" \
        "$(jq '.jobs."cooldown-graph" as $g | [$g.steps[]?] | (map((.run // "" | contains("go mod verify")) and ."working-directory" == "target/backend") | index(true)) as $v
            | (map(.id == "make_list") | index(true)) as $m | $v != null and $m != null and $v < $m' "$TJ")"
    gd=$(stub_tree graph .github/scripts/claude-auto-fix-snapshot.sh)
    run_step cooldown-graph make_list "$gd" "runner.temp=$gd/rt" "github.workspace=$gd" >/dev/null 2>&1
    check "make_list の手順が、target/backend の一覧を作る" \
        "$([ "$(cut -f1,3 "$gd/stub_log")" = "claude-auto-fix-snapshot.sh"$'\t'"make target/backend $gd/rt/go-list/list.json" ] && echo true || echo false)"
    check "cooldown-graph が、作った一覧を成果物 go-list に上げる" \
        "$(jq '.jobs."cooldown-graph" as $g | [$g.steps[]? | select(.uses // "" | startswith("actions/upload-artifact@")) | .with | (.name == "go-list" and (.path | test("runner\\.temp *\\}\\}/go-list$")) and ."if-no-files-found" == "error")] == [true]' "$TJ")"
    check "cooldown-judge が、成果物 go-list を受け取る" \
        "$(jq '[.jobs."cooldown-judge".steps[]? | select(.uses // "" | startswith("actions/download-artifact@")) | .with | (.name == "go-list" and (.path | test("runner\\.temp *\\}\\}/go-list$")))] == [true]' "$TJ")"
    sd=$(stub_tree submit .github/scripts/claude-auto-fix-snapshot.sh)
    run_step cooldown-judge submit_list "$sd" needs.prepare.outputs.main_sha=MAIN0 needs.cooldown-push.outputs.sha=HEAD0 \
        needs.cooldown-push.outputs.branch=BR0 github.token=TOKEN0 "runner.temp=$sd/rt" "github.workspace=$sd" >/dev/null 2>&1
    check "submit_list の手順が、受け取った一覧を GITHUB_TOKEN で送る" \
        "$([ "$(cut -f1,3,6 "$sd/stub_log")" = "claude-auto-fix-snapshot.sh"$'\t'"submit $sd/rt/go-list/list.json"$'\t'TOKEN0 ] && echo true || echo false)"
    check "submit_list の手順が、main のコミットと、一時のブランチのコミットと名前を渡す" \
        "$([ "$(step_env "$TJ" cooldown-judge submit_list BASE) $(step_env "$TJ" cooldown-judge submit_list HEAD) $(step_env "$TJ" cooldown-judge submit_list BRANCH)" = \
            "needs.prepare.outputs.main_sha needs.cooldown-push.outputs.sha needs.cooldown-push.outputs.branch" ] && echo true || echo false)"
    # 送る先のコミットを選べない道具を使うと、main のコミットの一覧を書き換えてしまう
    check "どのジョブも actions/go-dependency-submission を使わない" \
        "$(jq '[.jobs // {} | .[] | .steps[]? | select((.uses // "") | test("^actions/go-dependency-submission@"))] | length == 0' "$TJ")"
fi

if want target_cooldown_pnpm; then
    np=$(step_text "$TJ" cooldown-judge judge_npm)
    check "judge_npm が check-dependency-cooldown.sh に PNPM_WORKSPACE_FILE=target/frontend/pnpm-workspace.yaml と COOLDOWN_MODE=predict を渡す" \
        "$(if has "$np" "check-dependency-cooldown.sh" && { [ "$(step_env "$TJ" cooldown-judge judge_npm PNPM_WORKSPACE_FILE)" = target/frontend/pnpm-workspace.yaml ] || has "$np" "PNPM_WORKSPACE_FILE=target/frontend/pnpm-workspace.yaml"; } && { [ "$(step_env "$TJ" cooldown-judge judge_npm COOLDOWN_MODE)" = predict ] || has "$np" "COOLDOWN_MODE=predict"; } && has "$np" "needs.prepare.outputs.main_sha"; then echo true; else echo false; fi)"
fi

if want target_cooldown_judge; then
    check "cooldown-judge の権限は contents: write と vulnerability-alerts: read である" \
        "$(yes_if perm_is "$TJ" cooldown-judge '{"contents":"write","vulnerability-alerts":"read"}')"
    check "一時のブランチを target/ に checkout する" \
        "$(jq '[.jobs."cooldown-judge".steps[]? | select((.uses // "" | startswith("actions/checkout@")) and .with.path == "target")] | length == 1' "$TJ")"
    cr=$(subst_expr "$(jq -r '[.jobs."cooldown-judge".steps[]? | select((.uses // "" | startswith("actions/checkout@")) and .with.path == "target") | .with.ref // ""] | .[0] // ""' "$TJ")" \
        needs.cooldown-push.outputs.sha=SHA0 needs.cooldown-push.outputs.branch=BR0)
    check "target/ に checkout するのは一時のブランチである(ref: ${cr:-なし})" \
        "$(case "$cr" in BR0 | refs/heads/BR0 | SHA0) echo true ;; *) echo false ;; esac)"
    ni=$(step_idx "$TJ" cooldown-judge judge_npm)
    ti=$(jq -r '[.jobs."cooldown-judge".steps[]? | .run // "" | (contains("test-check-dependency-cooldown.sh") and contains("test-lib-claude-auto-fix.sh"))] | index(true) // -1' "$TJ")
    check "判定の手順の前に、dependency-cooldown のテストと test-lib-claude-auto-fix.sh を流す" \
        "$([ "$ti" -ge 0 ] && [ "$ni" -gt "$ti" ] && echo true || echo false)"
    # 3つの判定の手順を、スクリプトを偽のスクリプトに差し替えたフォルダで動かす
    jd=$(judge_tree)
    jmap=("needs.prepare.outputs.main_sha=MAIN0" "needs.cooldown-push.outputs.sha=HEAD0" "github.token=TOKEN0"
        "secrets.GITHUB_TOKEN=TOKEN0" "runner.temp=$jd/rt" "github.workspace=$jd")
    bad=""
    for s in judge_npm judge_go judge_ci_tool; do
        coe=$(jq -r --arg s "$s" '.jobs."cooldown-judge".steps[]? | select(.id == $s) | ."continue-on-error" | tostring' "$TJ")
        case "$s" in judge_npm) rcs="0 1 2 3" ;; *) rcs="0 1 2" ;; esac
        for n in $rcs; do
            for x in check-dependency-cooldown.sh check-go-release-age.sh check-ci-tool-release-age.sh; do echo "$n" >"$jd/stub_rc_$x"; done
            : >"$jd/out"
            run_step cooldown-judge "$s" "$jd" "${jmap[@]}" >/dev/null 2>&1
            e=$?
            got=$(sed -n 's/^rc=//p' "$jd/out")
            if [ "$got" != "$n" ] || [ "$e" = 98 ] || [ "$e" = 99 ] || { [ "$e" != 0 ] && [ "$coe" != true ]; }; then bad="$bad $s:$n"; fi
        done
    done
    check "3つの判定の手順が、スクリプトの終わり方を出力 rc に書き、ジョブを止めない(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    bad=""
    for s in judge_npm judge_go judge_ci_tool; do
        for x in check-dependency-cooldown.sh check-go-release-age.sh check-ci-tool-release-age.sh; do echo 0 >"$jd/stub_rc_$x"; done
        : >"$jd/out"
        : >"$jd/stub_log"
        run_step cooldown-judge "$s" "$jd" "${jmap[@]}" >/dev/null 2>&1
        nm="" pw="" ar="" cm="" pn="" tk="" cf=""
        [ "$(wc -l <"$jd/stub_log")" -eq 1 ] && IFS=$'\037' read -r nm pw ar cm pn tk cf _ < <(tr '\t' '\037' <"$jd/stub_log")
        pn=${pn#"$jd"/}
        case "$s" in
        judge_npm) [ "$nm" = check-dependency-cooldown.sh ] || bad="$bad $s:name" ;;
        judge_go) [ "$nm" = check-go-release-age.sh ] || bad="$bad $s:name" ;;
        judge_ci_tool) [ "$nm" = check-ci-tool-release-age.sh ] || bad="$bad $s:name" ;;
        esac
        case "$s" in
        judge_npm)
            if ! { [ "$pw" = "$jd" ] && [ "$ar" = "MAIN0 HEAD0" ] && [ "$cm" = predict ] && [ "$pn" = target/frontend/pnpm-workspace.yaml ]; }; then bad="$bad $s"; fi
            ;;
        judge_go)
            if ! { [ "$pw" = "$jd/target" ] && [ "$ar" = "MAIN0 HEAD0" ] && [ "$tk" = TOKEN0 ]; }; then bad="$bad $s"; fi
            ;;
        judge_ci_tool)
            if ! { [ "$pw" = "$jd/target" ] && [ "$ar" = "MAIN0 HEAD0" ] && [ "$cm" = predict ] && [ "$tk" = TOKEN0 ] && [ "$cf" = "$jd/rt/ci-tool-changed.tsv" ]; }; then bad="$bad $s"; fi
            ;;
        esac
    done
    check "judge_npm は最上位で COOLDOWN_MODE=predict と PNPM_WORKSPACE_FILE を、judge_go は target/ の中で GH_TOKEN を、judge_ci_tool は target/ の中で GH_TOKEN と COOLDOWN_MODE=predict と CI_TOOL_CHANGED_FILE を渡し、どれも main_sha と一時のブランチの SHA を引数に渡す(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    bad=""
    for s in judge_npm judge_go judge_ci_tool judge; do
        i=$(step_if "$TJ" cooldown-judge "$s")
        [ "$i" = '!cancelled()' ] || [ "$i" = 'always()' ] || bad="$bad $s"
    done
    check "3つの判定の手順と judge が、前の手順の終わり方によらず動く(外れ:${bad:- なし})" "$([ -z "$bad" ] && echo true || echo false)"
    bad=$(judge_outcomes "$jd" <<'EOF' | tr '\n' ' '
0 0 0 skipped ship
3 0 0 success ship
0 0 0 success ship
1 0 0 skipped blocked
0 1 0 skipped blocked
0 0 1 skipped blocked
1 1 1 skipped blocked
2 0 0 skipped fail
0 2 0 skipped fail
0 0 2 skipped fail
1 2 0 skipped fail
- 0 0 skipped fail
EOF
    )
    check "judge の手順が、3つの rc を cooldown_outcome に渡し、ship と blocked を出力 result に書き、fail では失敗する(外れ: ${bad:-なし})" \
        "$(if has "$(step_text "$TJ" cooldown-judge judge)" "cooldown_outcome" && [ -z "$bad" ]; then echo true; else echo false; fi)"
    order=""
    for s in submit_list judge_npm judge_go judge_ci_tool judge_ci_signature judge delete_branch; do order="$order $(step_idx "$TJ" cooldown-judge "$s")"; done
    check "一覧を送る手順、判定の手順、署名の確かめ、judge、ブランチを消す手順の順に並ぶ(番号:$order)" \
        "$(jq -n --arg o "$order" '($o | split(" ") | map(select(. != "") | tonumber)) as $a | ($a | min) >= 0 and $a == ($a | sort) and ($a | unique | length) == ($a | length)')"
    check "ブランチを消す手順は always() で動く" "$([ "$(step_if "$TJ" cooldown-judge delete_branch)" = 'always()' ] && echo true || echo false)"
    dd=$(stub_tree delete bin/gh)
    run_step cooldown-judge delete_branch "$dd" needs.cooldown-push.outputs.branch=fix/claude-auto-fix-cooldown-npm-a github.token=TOKEN0 \
        "runner.temp=$dd/rt" "github.workspace=$dd" >/dev/null 2>&1
    e=$?
    dl=$(awk -F'\t' '$1 == "gh" && $3 ~ /(^| )DELETE( |$)/ && $3 ~ /repos\/o\/r\/git\/refs\/heads\/fix\/claude-auto-fix-cooldown-npm-a( |$)/ && $6 == "TOKEN0"' "$dd/stub_log" | wc -l)
    check "ブランチを消す手順が、一時のブランチを GITHUB_TOKEN で消す" \
        "$([ "$e" -eq 0 ] && [ "$dl" -eq 1 ] && echo true || echo false)"
    check "出力 result は judge の手順の出力である" \
        "$([ "$(jq -r "$JQ_NORM"' .jobs."cooldown-judge".outputs.result | norm' "$TJ")" = steps.judge.outputs.result ] && echo true || echo false)"
fi

if want target_cooldown_signature; then
    check "judge_ci_signature が、check-ci-tool-release-age.sh が0で終わったときに動き、ジョブを止めない" \
        "$(if conj_has "$(step_if "$TJ" cooldown-judge judge_ci_signature)" "steps.judge_ci_tool.outputs.rc=='0'" && [ "$(jq -r ".jobs.\"cooldown-judge\".steps[]? | select(.id == \"judge_ci_signature\") | .\"continue-on-error\" | tostring" "$TJ")" = true ]; then echo true; else echo false; fi)"
    jd=$(judge_tree)
    sig_run() {
        printf '%b' "$1" >"$jd/rt/ci-tool-changed.tsv"
        echo "$2" >"$jd/stub_rc_install-verified-node.sh"
        echo "$3" >"$jd/stub_rc_install-verified-trivy.sh"
        : >"$jd/stub_log"
        rm -f "$jd/github_path"
        run_step cooldown-judge judge_ci_signature "$jd" "runner.temp=$jd/rt" "github.workspace=$jd" "github.token=TOKEN0" >/dev/null 2>&1
    }
    bad=""
    sig_run 'node\t24.0.1\ntrivy\t0.77.0\n' 0 0
    e=$?
    calls=$(cut -f1,3 "$jd/stub_log" | sort)
    { [ "$e" -eq 0 ] && [ "$calls" = "$(printf 'install-verified-node.sh\t24.0.1\ninstall-verified-trivy.sh\t0.77.0')" ]; } || bad="$bad 2つの版"
    # 2つの呼び方の GITHUB_PATH が、どちらも空でなく、手順の GITHUB_PATH と違い、手順の GITHUB_PATH に何も書かれない
    [ "$(cut -f8 "$jd/stub_log" | grep -cvxF -e "$jd/github_path" -e '')" -eq 2 ] && [ ! -s "$jd/github_path" ] || bad="$bad GITHUB_PATH"
    for c in '0 1' '1 0'; do
        read -r c1 c2 <<<"$c"
        sig_run 'node\t24.0.1\ntrivy\t0.77.0\n' "$c1" "$c2"
        e=$?
        case "$e" in 0 | 98 | 99) bad="$bad 失敗を見逃す($c)" ;; esac
    done
    sig_run '' 0 0
    e=$?
    { [ "$e" -eq 0 ] && [ ! -s "$jd/stub_log" ]; } || bad="$bad 空のファイル"
    check "judge_ci_signature が、ci-tool-changed.tsv の版ごとに install-verified-<道具>.sh を使い捨ての GITHUB_PATH で呼び、どれかが失敗すれば失敗する(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
fi

if want target_cooldown_signature_fail; then
    jd=$(judge_tree)
    bad=$(judge_outcomes "$jd" <<'EOF' | tr '\n' ' '
0 0 0 failure blocked
3 0 0 failure blocked
0 0 0 skipped ship
EOF
    )
    check "judge の手順が、署名を確かめられなかったときに3つ目の終わり方を1にして blocked を出す(外れ: ${bad:-なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
fi

if want target_ref_branch; then
    check "ref-check ジョブの if が github.ref != 'refs/heads/claude-auto-fix/run' で、権限を持たず、1分で打ち切られる(if: $(job_if "$TJ" ref-check))" \
        "$(if [ "$(job_if "$TJ" ref-check)" = "github.ref!='refs/heads/claude-auto-fix/run'" ] &&
            jq -e '.jobs["ref-check"] as $r | ($r | type) == "object" and $r.permissions == {} and ($r."timeout-minutes" | tostring) == "1"' "$TJ" >/dev/null 2>&1; then echo true; else echo false; fi)"
    bad=""
    for j in $(jq -r '.jobs // {} | keys[] | select(. != "ref-check")' "$TJ"); do
        conj_has "$(job_if "$TJ" "$j")" "$RUN_REF" || bad="$bad $j"
    done
    check "ほかのすべてのジョブの if が github.ref == 'refs/heads/claude-auto-fix/run' を含む(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && [ "$(jq '.jobs // {} | length' "$TJ")" -gt 1 ] && echo true || echo false)"
    # ref_check の手順を、main で起動された実行の値で動かす。手順は ref_check の1つだけで、checkout も、ほかのアクションも使わない
    rd=$(stub_tree ref_check)
    run_step ref-check ref_check "$rd" github.ref=refs/heads/main github.ref_name=main github.event_name=workflow_dispatch \
        "runner.temp=$rd/rt" "github.workspace=$rd" >"$WORK/ref_check.out" 2>&1
    e=$?
    el=$(grep -E '^::error::' "$WORK/ref_check.out" | grep -F 'claude-auto-fix/run' | grep -F 'claude-auto-fix.yaml')
    check "ref-check ジョブの手順が、専用のブランチで起動されていないことと claude-auto-fix.yaml を起動することを書いた ::error:: の行を出して0以外で終わる(終わり方 $e)" \
        "$(if [ "$e" -ne 0 ] && [ "$e" -ne 98 ] && [ "$e" -ne 99 ] && [ -n "$el" ] &&
            jq -e '[.jobs["ref-check"].steps[]?] | length == 1 and .[0].id == "ref_check" and (.[0] | has("uses") | not)' "$TJ" >/dev/null 2>&1; then echo true; else echo false; fi)"
    lb=$(bash -c '. "$1" >/dev/null 2>&1 </dev/null; printf "%s" "${CAF_RUN_BRANCH:-}"' _ "$HERE/lib-claude-auto-fix.sh")
    yb=$(jq -r '.jobs // {} | .[] | .if // "" | tostring' "$TJ" | while IFS= read -r l; do all_of "$l" 'refs/heads/[A-Za-z0-9_./-]+'; done |
        sed 's|^refs/heads/||' | sort -u | tr '\n' ' ')
    check "YAML に書いたブランチの名前が lib-claude-auto-fix.sh の CAF_RUN_BRANCH と同じである(YAML: ${yb:-なし}、CAF_RUN_BRANCH: ${lb:-なし})" \
        "$([ -n "$lb" ] && [ "$yb" = "$lb " ] && echo true || echo false)"
fi

if want target_cache; then
    # ジョブの名前(空ならすべてのジョブ)の、uses が2つ目の引数で始まる手順の配列
    JQ_ST='def st(j; p): [(if j == "" then (.jobs // {} | .[]) else .jobs[j] end) | .steps[]? | select((.uses // "") | startswith(p))];'
    cache_check() { check "$1" "$(jq "$JQ_ST $2" "$TJ" 2>/dev/null || echo false)"; }
    cache_check "verify と verify-check と verify-confirm の setup-go のすべての手順に cache: false が渡される" \
        '(st("verify"; "actions/setup-go@") | length) > 0 and (st("verify-check"; "actions/setup-go@") | length) > 0
            and (st("verify-confirm"; "actions/setup-go@") | length) > 0 and all(st(""; "actions/setup-go@")[]; (.with.cache | tostring) == "false")'
    cache_check "verify-check ジョブの golangci-lint-action に skip-cache: true が渡される" \
        '(st("verify-check"; "golangci/golangci-lint-action@") | length) > 0
            and all(st(""; "golangci/golangci-lint-action@")[]; (.with["skip-cache"] | tostring) == "true")'
    cache_check "pnpm/action-setup にキャッシュの入力が無い" \
        '(st(""; "pnpm/action-setup@") | length) > 0
            and all(st(""; "pnpm/action-setup@")[]; .with // {} | keys | any(test("cache"; "i")) | not)'
    cache_check "どのジョブにも actions/cache の手順が無い" \
        '[.jobs // {} | .[] | .steps[]? | select((.uses // "") | test("^actions/cache(/|@)"))] | length == 0'
    cache_check "どのジョブにも type=gha が無い" '.jobs // {} | tojson | test("type\\s*=\\s*gha") | not'
    for s in init analyze; do
        cache_check "CodeQL の $s に CODEQL_OVERLAY_DATABASE_MODE: none が渡される" \
            "(st(\"\"; \"github/codeql-action/$s@\") | length) > 0
                and all(st(\"\"; \"github/codeql-action/$s@\")[]; (.env.CODEQL_OVERLAY_DATABASE_MODE | tostring) == \"none\")"
    done
    cache_check "CodeQL の init に trap-caching: false が渡される" \
        '(st(""; "github/codeql-action/init@") | length) > 0 and all(st(""; "github/codeql-action/init@")[]; (.with["trap-caching"] | tostring) == "false")'
    cache_check "CodeQL の init に dependency-caching が無い" \
        '(st(""; "github/codeql-action/init@") | length) > 0 and all(st(""; "github/codeql-action/init@")[]; .with // {} | has("dependency-caching") | not)'
fi

DISPATCH_WATCH='["Audit Weekly","Backend Vulnerability Fix","Frontend Transitive Vulnerability Fix","Scheduled Container Image Vulnerability Scan"]'

if want dispatch_on; then
    check "きっかけは workflow_run と schedule と workflow_dispatch だけである" \
        "$(jq '(.on | keys) == ["schedule","workflow_dispatch","workflow_run"]' "$DJ")"
    cw=$(lib_const CAF_CHECK_WORKFLOWS)
    check "workflow_run は今の4つと CAF_CHECK_WORKFLOWS を合わせたワークフローの completed である(CAF_CHECK_WORKFLOWS: ${cw:-なし})" \
        "$(jq --argjson w "$DISPATCH_WATCH" --argjson c "${cw:-null}" '($c | type) == "array" and ($c | length) > 0
            and (.on.workflow_run.workflows | sort) == ($w + $c | sort)
            and (.on.workflow_run.workflows | length) == (.on.workflow_run.workflows | unique | length)
            and .on.workflow_run.types == ["completed"]' "$DJ" 2>/dev/null || echo false)"
    check "定期実行は cron 17 * * * * だけである" "$(jq '.on.schedule == [{"cron":"17 * * * *"}]' "$DJ")"
    check "workflow_dispatch に入力が無い" \
        "$(jq '(.on | has("workflow_dispatch")) and ((.on.workflow_dispatch // {}) | (.inputs // {}) == {})' "$DJ")"
    # dispatch ジョブだけが同時実行の組を持つ。dependabot で動く実行は組 claude-auto-fix-dependabot で1つずつ動き、
    # ほかの実行は組を実行ごとに分ける。動いている実行は止めない
    cg="(github.event_name == 'workflow_run' && !contains(fromJSON('[\"Frontend Transitive Vulnerability Fix\",\"Backend Vulnerability Fix\",\"Audit Weekly\",\"Scheduled Container Image Vulnerability Scan\"]'), github.event.workflow_run.name)) && 'claude-auto-fix-dependabot' || format('claude-auto-fix-dispatch-{0}', github.run_id)"
    check "同時実行の組の group の式が設計の式と同じで、cancel-in-progress が false である(group: $(jq -r "$JQ_NORM"' .jobs.dispatch.concurrency.group | norm' "$DJ" 2>/dev/null))" \
        "$(jq --arg want "$cg" "$JQ_NORM"' .concurrency == null
            and ([.jobs // {} | to_entries[] | select(.key != "dispatch") | .value.concurrency] | all(. == null))
            and (.jobs.dispatch.concurrency | type) == "object"
            and (.jobs.dispatch.concurrency | keys) == ["cancel-in-progress","group"]
            and (.jobs.dispatch.concurrency.group | norm) == ($want | norm)
            and (.jobs.dispatch.concurrency["cancel-in-progress"] | tostring) == "false"' "$DJ" 2>/dev/null || echo false)"
fi

if want dispatch_permissions; then
    check "ワークフローの既定の権限は contents: read だけである" "$(jq '.permissions == {"contents":"read"}' "$DJ")"
    check "ジョブは run-branch と dispatch と sweep である" "$(jq '(.jobs // {} | keys) == ["dispatch","run-branch","sweep"]' "$DJ")"
    check "dispatch の権限" "$(yes_if perm_is "$DJ" dispatch \
        '{"contents":"read","actions":"write","issues":"read","pull-requests":"read","checks":"read","security-events":"read","vulnerability-alerts":"read"}')"
    check "sweep の権限" "$(yes_if perm_is "$DJ" sweep \
        '{"contents":"write","actions":"write","issues":"write","pull-requests":"write","checks":"read","security-events":"read","vulnerability-alerts":"read"}')"
fi

if want dispatch_secrets; then
    all=$(jq -c '.' "$DJ")
    check "secrets.CLAUDE_CODE_OAUTH_TOKEN が現れない" "$(if ! has "$all" "CLAUDE_CODE_OAUTH_TOKEN"; then echo true; else echo false; fi)"
    # run-branch ジョブの、claude-auto-fix-run-branch.sh を tests/ の外から呼ぶ手順
    rbs=$(jq -c 'first(.jobs["run-branch"].steps[]? | select((.run // "") | test("(^|[^-[:alnum:]_])claude-auto-fix-run-branch\\.sh"))) // empty' "$DJ")
    n_all=$(count_of "$all" app_token.outputs)
    n_rb=$(count_of "$rbs" steps.app_token.outputs.token)
    [ -n "$rbs" ] || rbs='{}'
    gt=$(jq -r "$JQ_NORM"' .env.GH_TOKEN | norm' <<<"$rbs")
    check "app_token の手順が作る鍵は run-branch ジョブの claude-auto-fix-run-branch.sh を呼ぶ手順にだけ渡る(全体 $n_all、手順 $n_rb、手順の GH_TOKEN: ${gt:-なし})" \
        "$([ "$n_rb" -gt 0 ] && [ "$n_all" = "$n_rb" ] && [ "$gt" = steps.app_token.outputs.token ] && echo true || echo false)"
    at=$(step_text "$DJ" run-branch app_token)
    for s in CI_APP_CLIENT_ID CI_APP_PRIVATE_KEY; do
        n_all=$(count_of "$all" "$s")
        n_at=$(count_of "$at" "$s")
        check "secrets.$s は run-branch ジョブの app_token の手順にだけ現れる(全体 $n_all、手順 $n_at)" \
            "$([ "$n_at" -gt 0 ] && [ "$n_all" = "$n_at" ] && echo true || echo false)"
    done
    check "run-branch の鍵の権限は contents と workflows の write だけである" \
        "$(yes_if app_token_is "$at" '{"contents":"write","workflows":"write"}')"
    bad=$(all_of "$all" 'secrets[^A-Za-z0-9_]?[A-Za-z0-9_]*' | grep -vxE 'secrets\.(GITHUB_TOKEN|CI_APP_CLIENT_ID|CI_APP_PRIVATE_KEY)' | sort -u | tr '\n' ' ')
    check "秘密の値は GITHUB_TOKEN と CI_APP_CLIENT_ID と CI_APP_PRIVATE_KEY のほかに無い(外れ: ${bad:-なし})" "$([ -z "$bad" ] && echo true || echo false)"
fi

if want dispatch_conditions; then
    # ジョブの if を jq の式に直して、きっかけごとに動くかを決める。
    # 読めるのは、文字列、文脈の名前、== != && || と括弧と、contains(fromJSON('<JSON の配列>'), <文脈の名前>) と
    # startsWith(<文脈の名前>, '<文字列>') だけである。ほかの書き方は読めないとして失敗にする
    runs() {
        local job=$1 ctx=$2 e
        e=$(jq -r --arg j "$job" '.jobs[$j].if // "" | tostring' "$DJ")
        e=$(perl -0pe 's/^\s*\$\{\{\s*//s; s/\s*\}\}\s*$//s' <<<"$e")
        [ -n "$e" ] || { echo true; return; }
        if perl -e '$_ = $ARGV[0]; s/\x27[^\x27]*\x27//g; my $id = qr/[A-Za-z_][A-Za-z0-9_.]*/;
            s/\bcontains\(\s*fromJSON\(\s*\)\s*,\s*$id\s*\)/X/g; s/\bstartsWith\(\s*$id\s*,\s*\)/X/g;
            exit((/!(?!=)/ || /[A-Za-z_]\s*\(/ || /[^\sA-Za-z0-9_.=!&|()]/) ? 1 : 0)' "$e"; then
            :
        else
            echo unreadable
            return
        fi
        # contains(fromJSON('<配列>'), <名前>) は、配列が名前の値を含むかに直す。startsWith(<名前>, '<文字列>') は、
        # 名前の値(無ければ空)が文字列で始まるかに直す
        e=$(perl -0pe 's{\bcontains\(\s*fromJSON\(\s*\x27([^\x27]*)\x27\s*\)\s*,\s*([A-Za-z_][A-Za-z0-9_.]*)\s*\)|\bstartsWith\(\s*([A-Za-z_][A-Za-z0-9_.]*)\s*,\s*\x27([^\x27]*)\x27\s*\)|\x27([^\x27]*)\x27|(&&)|(\|\|)|\b(true|false|null)\b|([A-Za-z_][A-Za-z0-9_.]*)}{defined $1 ? "(.$2 as \$v | ($1) | any(.[]; . == \$v))" : defined $3 ? "((.$3 // \"\") | tostring | startswith(\"$4\"))" : defined $5 ? "\"$5\"" : defined $6 ? " and " : defined $7 ? " or " : defined $8 ? $8 : ".$9"}ge' <<<"$e")
        jq -n --argjson c "$ctx" "\$c | ($e) | if . == \"\" or . == null or . == false then false else true end" 2>/dev/null || echo unreadable
    }
    # workflow_run の文脈。3つ目から先は、きっかけの実行の head_repository.full_name と head_branch と event で、
    # 既定はこのリポジトリ owner/repo と main と schedule である。github.repository は owner/repo である
    wr() {
        jq -nc --arg n "$1" --arg c "$2" --arg r "${3:-owner/repo}" --arg b "${4:-main}" --arg e "${5:-schedule}" \
            '{github: {event_name: "workflow_run", repository: "owner/repo",
                event: {workflow_run: {name: $n, conclusion: $c, head_repository: {full_name: $r}, head_branch: $b, event: $e}}}}'
    }
    ev() { jq -nc --arg e "$1" '{github: {event_name: $e, repository: "owner/repo", event: {}}}'; }
    bad=""
    expect_runs() { local got; got=$(runs "$1" "$2"); [ "$got" = "$3" ] || bad="$bad [$1 $4: $got]"; }
    expect_runs dispatch "$(ev schedule)" true "schedule"
    expect_runs sweep "$(ev schedule)" true "schedule"
    expect_runs dispatch "$(ev workflow_dispatch)" true "workflow_dispatch"
    expect_runs sweep "$(ev workflow_dispatch)" false "workflow_dispatch"
    for w in "Frontend Transitive Vulnerability Fix" "Backend Vulnerability Fix"; do
        expect_runs dispatch "$(wr "$w" failure)" true "$w failure"
        expect_runs dispatch "$(wr "$w" success)" false "$w success"
        expect_runs dispatch "$(wr "$w" cancelled)" false "$w cancelled"
        expect_runs sweep "$(wr "$w" failure)" false "$w failure"
    done
    for w in "Audit Weekly" "Scheduled Container Image Vulnerability Scan"; do
        expect_runs dispatch "$(wr "$w" success)" true "$w success"
        expect_runs dispatch "$(wr "$w" failure)" true "$w failure"
        expect_runs sweep "$(wr "$w" success)" false "$w success"
    done
    check "定期実行で dispatch と sweep が動き、手での起動では dispatch だけが動き、vuln-fix の2つは failure のときだけ dispatch が動く(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"

    # run-branch ジョブの if。dispatch ジョブと sweep ジョブは run-branch ジョブを needs に持つので、run-branch ジョブが
    # 飛ばされると一緒に飛ばされる。after は、run-branch ジョブの if と、渡したジョブの if の両方で動くかを出す
    after() {
        local a b
        a=$(runs run-branch "$2")
        b=$(runs "$1" "$2")
        if [ "$a" = unreadable ] || [ "$b" = unreadable ]; then echo unreadable
        elif [ "$a" = true ] && [ "$b" = true ]; then echo true
        else echo false; fi
    }
    expect_after() { local got; got=$(after "$1" "$2"); [ "$got" = "$3" ] || bad="$bad [$1 $4: $got]"; }
    bad=""
    expect_runs run-branch "$(ev schedule)" true "schedule"
    expect_runs run-branch "$(ev workflow_dispatch)" true "workflow_dispatch"
    expect_after dispatch "$(ev schedule)" true "schedule"
    expect_after sweep "$(ev schedule)" true "schedule"
    expect_after dispatch "$(ev workflow_dispatch)" true "workflow_dispatch"
    # 今の4つのきっかけでは、きっかけの実行のブランチとイベントによらず動く
    for w in "Frontend Transitive Vulnerability Fix" "Backend Vulnerability Fix" "Audit Weekly" "Scheduled Container Image Vulnerability Scan"; do
        expect_runs run-branch "$(wr "$w" failure)" true "$w"
        expect_runs run-branch "$(wr "$w" failure fork/repo feature/x push)" true "$w fork のブランチの push"
        expect_after dispatch "$(wr "$w" failure)" true "$w failure"
    done
    n=0
    dep=dependabot/npm_and_yarn/frontend/vite-7.1.2
    while IFS= read -r w; do
        [ -n "$w" ] || continue
        n=$((n + 1))
        for c in success failure; do
            for e in pull_request pull_request_target; do
                expect_runs run-branch "$(wr "$w" "$c" owner/repo "$dep" "$e")" true "$w $c Dependabot のブランチの $e"
            done
        done
        expect_after dispatch "$(wr "$w" failure owner/repo "$dep" pull_request)" true "$w Dependabot のブランチの pull_request"
        expect_after sweep "$(wr "$w" failure owner/repo "$dep" pull_request)" false "$w Dependabot のブランチの pull_request"
        expect_runs run-branch "$(wr "$w" failure fork/repo "$dep" pull_request)" false "$w fork のブランチ"
        expect_after dispatch "$(wr "$w" failure fork/repo "$dep" pull_request)" false "$w fork のブランチ"
        expect_runs run-branch "$(wr "$w" failure owner/repo feature/dependabot/x pull_request)" false "$w Dependabot でないブランチ"
        expect_runs run-branch "$(wr "$w" failure owner/repo dependabot-x pull_request)" false "$w dependabot/ で始まらないブランチ"
        expect_runs run-branch "$(wr "$w" failure owner/repo main push)" false "$w main の push"
        expect_runs run-branch "$(wr "$w" failure owner/repo "$dep" push)" false "$w Dependabot のブランチの push"
        expect_after dispatch "$(wr "$w" failure owner/repo "$dep" push)" false "$w Dependabot のブランチの push"
    done < <(jq -r '.[]?' <<<"$(lib_const CAF_CHECK_WORKFLOWS)" 2>/dev/null)
    [ "$n" -gt 0 ] || bad="$bad [CAF_CHECK_WORKFLOWS を読めない]"
    check "run-branch ジョブは、fork のブランチと Dependabot でないブランチと push の実行で飛ばされ、Dependabot のブランチの pull_request の実行と、今の4つのきっかけと、定期実行と、手での起動で動く(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
fi

if want dispatch_steps; then
    check "dispatch のランナーは ubuntu-24.04 である" "$(jq '.jobs.dispatch."runs-on" == "ubuntu-24.04"' "$DJ")"
    check "dispatch と sweep の打ち切りは30分である" \
        "$(jq '[.jobs | (.dispatch, .sweep) | ."timeout-minutes" | tostring] == ["30","30"]' "$DJ")"
    idx_of() { jq -r --arg j "$1" --arg p "$2" '[.jobs[$j].steps[]? | .run // "" | test($p)] | index(true) // -1' "$DJ"; }
    d=$(idx_of dispatch '(^|[^-[:alnum:]_])claude-auto-fix-dispatch\.sh')
    s=$(idx_of sweep '(^|[^-[:alnum:]_])claude-auto-fix-sweep\.sh')
    bad=""
    for t in test-claude-auto-fix-workflows test-claude-auto-fix-dispatch test-lib-claude-auto-fix; do
        i=$(idx_of dispatch "tests/$t\\.sh")
        { [ "$i" -ge 0 ] && [ "$d" -gt "$i" ]; } || bad="$bad dispatch:$t"
    done
    for t in test-claude-auto-fix-sweep test-lib-claude-auto-fix; do
        i=$(idx_of sweep "tests/$t\\.sh")
        { [ "$i" -ge 0 ] && [ "$s" -gt "$i" ]; } || bad="$bad sweep:$t"
    done
    check "スクリプトを呼ぶ前に、ワークフローのテストとスクリプトのテストと共通の関数のテストを流す(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    # 振り分けのスクリプトが dependabot で呼ぶ、赤の検査を動かし直すスクリプトのテストも、スクリプトを呼ぶ前に流す
    i=$(idx_of dispatch 'tests/test-claude-auto-fix-dependabot-rerun\.sh')
    tds=$(jq -r 'first(.jobs.dispatch.steps[]? | select(.name == "Test dispatch script")) // {} | .run // ""' "$DJ")
    check "Test dispatch script の手順が test-claude-auto-fix-dependabot-rerun.sh を流す(手順: ${tds:-なし})" \
        "$(if has "$tds" "bash .github/scripts/tests/test-claude-auto-fix-dependabot-rerun.sh" && [ "$i" -ge 0 ] && [ "$d" -gt "$i" ]; then
            echo true; else echo false; fi)"
    tb=$(jq -r '[.jobs | (.dispatch, .sweep) | .steps[]? | .run // "" | select(test("tests/test-"))] | .[]' "$DJ" |
        sed 's/[[:space:]]*$//' | grep -vxE 'bash \.github/scripts/tests/test-[a-z-]+\.sh( && bash \.github/scripts/tests/test-[a-z-]+\.sh)*' | tr '\n' ' ')
    check "テストの手順は、テストを bash で呼んで && でつなぐだけで、失敗を握りつぶさない(外れ: ${tb:-なし})" "$([ -z "$tb" ] && echo true || echo false)"
    check "テストが失敗したら、スクリプトの手順を動かさない" \
        "$(jq '([.jobs | (.dispatch, .sweep) | .steps[]? | select(((.run // "") | test("tests/test-")) and ((."continue-on-error" // false) | tostring) != "false")] | length == 0)
            and ([.jobs | (.dispatch, .sweep) | .steps[]? | select((.run // "") | test("claude-auto-fix-(dispatch|sweep)\\.sh")) | select(.if != null and .if != "")] | length == 0)
            and ([.jobs | (.dispatch, .sweep) | .steps[]?] | length > 0)' "$DJ")"
    # dispatch の手順を、2つのスクリプトを差し替えたフォルダで、きっかけごとに動かす。
    # workflow_run は、今の4つのワークフローの終わりでは trigger、ほかのワークフロー(CAF_CHECK_WORKFLOWS と、知らない名前)の
    # 終わりでは dependabot、workflow_dispatch は manual、schedule は retry で呼び、ほかのきっかけでは呼ばずに失敗する
    dd=$(stub_tree dispatch .github/scripts/claude-auto-fix-dispatch.sh .github/scripts/claude-auto-fix-sweep.sh)
    bad=""
    n=0
    cases=$(printf 'workflow_run\ttrigger\t%s\n' "Frontend Transitive Vulnerability Fix" "Backend Vulnerability Fix" "Audit Weekly" \
        "Scheduled Container Image Vulnerability Scan"
        jq -r '.[]? | "workflow_run\tdependabot\t\(.)"' <<<"$(lib_const CAF_CHECK_WORKFLOWS)" 2>/dev/null
        printf 'workflow_run\tdependabot\tW0\nworkflow_dispatch\tmanual\tW0\nschedule\tretry\tW0\npush\t-\tW0\n')
    while IFS=$'\t' read -r evn wm wn; do
        n=$((n + 1))
        : >"$dd/stub_log"
        (TJ=$DJ run_step dispatch dispatch "$dd" "github.event_name=$evn" github.token=TOKEN0 secrets.GITHUB_TOKEN=TOKEN0 \
            "github.event.workflow_run.name=$wn" github.event.workflow_run.id=RID0 >/dev/null 2>&1)
        e=$?
        if [ "$wm" = - ]; then
            { [ "$e" -ne 0 ] && [ "$e" -ne 98 ] && [ "$e" -ne 99 ] && [ ! -s "$dd/stub_log" ]; } || bad="$bad [$evn $wn:$e]"
        else
            { [ "$e" -eq 0 ] && [ "$(wc -l <"$dd/stub_log")" -eq 1 ] && [ "$(cut -f1 "$dd/stub_log")" = claude-auto-fix-dispatch.sh ] &&
                [ "$(cut -f3 "$dd/stub_log")" = "$wm" ] && [ "$(cut -f6 "$dd/stub_log")" = TOKEN0 ]; } ||
                bad="$bad [$evn $wn:$e $(cut -f3 "$dd/stub_log" | head -1)]"
        fi
    done <<<"$cases"
    # 今の4つと、CAF_CHECK_WORKFLOWS の10と、知らない名前と、ほかの3つのきっかけ
    [ "$n" -eq 18 ] || bad="$bad [場合の数: $n]"
    check "dispatch の手順が、今の4つのきっかけのワークフローの終わりでは trigger を、ほかの workflow_run では dependabot を引数にし、workflow_dispatch では manual、schedule では retry を引数にし、GH_TOKEN に GITHUB_TOKEN を渡して claude-auto-fix-dispatch.sh を呼び、ほかのきっかけでは呼ばずに失敗する(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
    check "dispatch の手順が、TRIGGER_WORKFLOW にきっかけのワークフローの名前を、TRIGGER_RUN_ID にきっかけの実行の ID を渡す" \
        "$(if [ "$(step_env "$DJ" dispatch dispatch TRIGGER_WORKFLOW)" = github.event.workflow_run.name ] &&
            [ "$(step_env "$DJ" dispatch dispatch TRIGGER_RUN_ID)" = github.event.workflow_run.id ]; then echo true; else echo false; fi)"
    : >"$dd/stub_log"
    (TJ=$DJ run_step sweep sweep "$dd" github.token=TOKEN0 secrets.GITHUB_TOKEN=TOKEN0 >/dev/null 2>&1)
    e=$?
    check "sweep の手順が、引数なしで、GH_TOKEN に GITHUB_TOKEN を渡して claude-auto-fix-sweep.sh を呼ぶ" \
        "$(if [ "$e" -eq 0 ] && [ "$(wc -l <"$dd/stub_log")" -eq 1 ] && [ "$(cut -f1 "$dd/stub_log")" = claude-auto-fix-sweep.sh ] &&
            [ -z "$(cut -f3 "$dd/stub_log")" ] && [ "$(cut -f6 "$dd/stub_log")" = TOKEN0 ]; then echo true; else echo false; fi)"
    check "checkout は persist-credentials: false である" \
        "$(jq '[.jobs | (.dispatch, .sweep) | .steps[]? | select((.uses // "") | startswith("actions/checkout@"))] as $c
            | ($c | length) == 2 and all($c[]; (.with["persist-credentials"] | tostring) == "false")' "$DJ")"
fi

if want dispatch_run_branch; then
    check "dispatch ジョブと sweep ジョブが needs: [run-branch] を持つ" \
        "$(if needs_has "$DJ" dispatch run-branch && needs_has "$DJ" sweep run-branch; then echo true; else echo false; fi)"
    # run-branch ジョブがどのきっかけで動くかは dispatch_conditions で確かめる。
    # テストの手順にも、ジョブの env にも、秘密の値とトークンを渡さない
    rb_if="github.event_name != 'workflow_run' ||
      contains(fromJSON('[\"Frontend Transitive Vulnerability Fix\",\"Backend Vulnerability Fix\",\"Audit Weekly\",\"Scheduled Container Image Vulnerability Scan\"]'), github.event.workflow_run.name) ||
      (github.event.workflow_run.head_repository.full_name == github.repository &&
       startsWith(github.event.workflow_run.head_branch, 'dependabot/') &&
       startsWith(github.event.workflow_run.event, 'pull_request'))"
    check "run-branch ジョブの if が設計の式と同じで、権限と checkout とテストの手順と打ち切りの時間とジョブの env は今のとおりである(if: $(job_if "$DJ" run-branch))" \
        "$(jq --arg want "$rb_if" "$JQ_NORM"' .jobs["run-branch"] as $r | ($r | type) == "object" and ($r.if | norm) == ($want | norm)
            and $r.permissions == {"contents":"read"} and ($r."timeout-minutes" | tostring) == "5"
            and ($r.env // {} | tojson | test("secrets|github\\.token") | not)
            and ([$r.steps[]? | select((.uses // "") | startswith("actions/checkout@"))] as $c
                | ($c | length) > 0 and all($c[]; (.with["persist-credentials"] | tostring) == "false"))
            and ([$r.steps[]? | select((.run // "") | test("tests/test-"))] as $t
                | ($t | length) > 0 and all($t[]; tojson | test("secrets|github\\.token") | not))' "$DJ" 2>/dev/null || echo false)"
    # テストの手順が失敗したら、run-branch ジョブはスクリプトを呼ばずに止まる
    rb_idx() { jq -r --arg p "$1" '[.jobs["run-branch"].steps[]? | .run // "" | test($p)] | index(true) // -1' "$DJ"; }
    s=$(rb_idx '(^|[^-[:alnum:]_])claude-auto-fix-run-branch\.sh')
    bad=""
    for t in test-claude-auto-fix-run-branch test-lib-claude-auto-fix; do
        i=$(rb_idx "tests/$t\\.sh")
        { [ "$i" -ge 0 ] && [ "$s" -gt "$i" ]; } || bad="$bad 順番:$t"
    done
    jq -e '[.jobs["run-branch"].steps[]? | select((.run // "") | test("tests/test-")) | select(has("if") or has("continue-on-error"))]
        | length == 0' "$DJ" >/dev/null 2>&1 || bad="$bad if/continue-on-error"
    tb=$(jq -r '[.jobs["run-branch"].steps[]? | .run // "" | select(test("tests/test-"))] | .[]' "$DJ" |
        sed 's/[[:space:]]*$//' | grep -vxE 'bash \.github/scripts/tests/test-[a-z-]+\.sh( && bash \.github/scripts/tests/test-[a-z-]+\.sh)*' | tr '\n' ' ')
    [ -z "$tb" ] || bad="$bad テストの呼び方:$tb"
    check "run-branch ジョブが、テストを流す手順のあとに claude-auto-fix-run-branch.sh を呼び、テストを流す手順に if と continue-on-error が無い(外れ:${bad:- なし})" \
        "$([ -z "$bad" ] && echo true || echo false)"
fi

# lib-claude-auto-fix.sh の定数 CAF_CHECK_WORKFLOWS CAF_RERUN_WITH_GATED CAF_RERUN_NEEDS
# ワークフローのファイルと期待一覧から同じ値を作り直し、定数と比べる。必須の検査を持つワークフローか、
# 期待一覧か、必須の検査のジョブの needs が変わったのに定数を直し忘れると、ここで失敗する

# ワークフローのフォルダのすべてのワークフローを、{file, name, on, jobs} の JSON の配列にして AJ に書く
AJ="$WORK/all-workflows.json"
all_workflows() {
    [ -s "$AJ" ] && return 0
    local f j n=0
    : >"$WORK/all-workflows.jsonl"
    for f in "$WF_DIR"/*.yaml "$WF_DIR"/*.yml; do
        [ -f "$f" ] || continue
        j="$WORK/wf-$n.json"
        n=$((n + 1))
        to_json "$f" "$j" || return 1
        # name の無いワークフローは、GitHub がファイルのパスを名前にする
        jq -c --arg file "$(basename "$f")" '{file: $file, name: (.name // (".github/workflows/" + $file)), on: .on, jobs: (.jobs // {})}' \
            "$j" >>"$WORK/all-workflows.jsonl" || return 1
    done
    [ "$n" -gt 0 ] || { echo "  ワークフローがありません: $WF_DIR" >&2; return 1; }
    jq -s '.' "$WORK/all-workflows.jsonl" >"$AJ"
}

# 作り直しに使う jq の関数と、期待一覧から作る名前の配列。どの作り直しの式も、この中身を前に付けて jq に渡す。
# 単引用符の中の $ を警告する SC2016 に当たらないよう、jq の式はヒアドキュメントか jq の引数に直接書く
#   arr: needs の値を配列にそろえる
#   on_pr: 入力のワークフローが、きっかけに pull_request を持つか
#   jname(ID): 入力のワークフローのジョブの検査の名前(name が無ければジョブの ID)
#   closure(ID の配列): ID の配列に、入力のワークフローで needs でたどれるジョブの ID をすべて足す
#   $all は期待一覧の全部の名前、$active は state が active の名前、$gated はそのうち承認を待つ検査、$plain は承認を待たない検査
cat >"$WORK/wf-defs.jq" <<'EOF'
def arr: if . == null then [] elif type == "string" then [.] else . end;
def on_pr: .on | if type == "string" then . == "pull_request"
    elif type == "array" then index("pull_request") != null
    elif type == "object" then has("pull_request") else false end;
def jname($id): .jobs[$id].name // $id;
def closure($ids): . as $w | ($ids + [$ids[] | ($w.jobs[.].needs | arr)[]] | unique) as $n
    | if $n == $ids then $n else closure($n) end;
($req[0].checks | map(.context)) as $all
| ($req[0].checks | map(select(.state == "active"))) as $act
| ($act | map(select(.approval_gated == true) | .context)) as $gated
| ($act | map(select(.approval_gated != true) | .context)) as $plain
| ($act | map(.context)) as $active |
EOF

if want const_check_workflows; then
    c=$(lib_const CAF_CHECK_WORKFLOWS)
    r=$(all_workflows && jq -c --slurpfile req "$REQ" "$(cat "$WORK/wf-defs.jq")"'
        [.[] | select(on_pr) | . as $w | select(any(.jobs | keys[]; . as $id | $w | jname($id) | IN($active[]))) | .name] | unique' "$AJ")
    check "CAF_CHECK_WORKFLOWS が必須の検査を持つワークフローの名前と同じである(定数: ${c:-なし}、作り直した値: ${r:-なし})" \
        "$(jq -n --argjson c "${c:-null}" --argjson r "${r:-null}" '($r | type) == "array" and ($r | length) > 0
            and ($c | type) == "array" and ($c | sort) == $r and ($c | length) == ($c | unique | length)')"
fi

if want const_rerun_with_gated; then
    c=$(lib_const CAF_RERUN_WITH_GATED)
    r=$(all_workflows && jq -c --slurpfile req "$REQ" "$(cat "$WORK/wf-defs.jq")"'
        [.[] | select(on_pr) | . as $w | (.jobs | keys[]) as $g | select($w | jname($g) | IN($gated[]))
            | ($w | closure([$g]))[] | select(. != $g) | . as $d | $w | jname($d) | select(IN($plain[]))] | unique' "$AJ")
    check "CAF_RERUN_WITH_GATED が承認を待つ検査のジョブに needs でたどられるジョブの名前と同じである(定数: ${c:-なし}、作り直した値: ${r:-なし})" \
        "$(jq -n --argjson c "${c:-null}" --argjson r "${r:-null}" '($r | type) == "array" and ($r | length) > 0
            and ($c | type) == "array" and ($c | sort) == $r and ($c | length) == ($c | unique | length)')"
fi

if want const_rerun_needs; then
    c=$(lib_const CAF_RERUN_NEEDS)
    # 承認を待たない必須の検査のジョブのうち if に always() を含むジョブごとに、needs に挙げたジョブのうち、
    # ジョブの中で needs.<ID>.result として結論を読まれ、期待一覧に名前が無いジョブの名前を集める
    r=$(all_workflows && jq -c --slurpfile req "$REQ" "$(cat "$WORK/wf-defs.jq")"'
        [.[] | select(on_pr) | . as $w | (.jobs | keys[]) as $j | ($w | jname($j)) as $jn
            | select(($jn | IN($plain[])) and (($w.jobs[$j].if // "") | tostring | contains("always()")))
            | ($w.jobs[$j] | tojson) as $text
            | [($w.jobs[$j].needs | arr)[] | . as $n | select($text | contains("needs." + $n + ".result"))
                | $w | jname($n) | select(IN($all[]) | not)] | unique
            | select(length > 0) | {($jn): .}] | add // {}' "$AJ")
    check "CAF_RERUN_NEEDS が always() の必須の検査が結論を読む期待一覧に無いジョブと同じである(定数: ${c:-なし}、作り直した値: ${r:-なし})" \
        "$(jq -n --argjson c "${c:-null}" --argjson r "${r:-null}" '($r | type) == "object" and ($r | length) > 0
            and ($c | type) == "object" and ($c | map_values(sort)) == $r
            and all($c[]; length == (unique | length))')"
fi

finish_tests
