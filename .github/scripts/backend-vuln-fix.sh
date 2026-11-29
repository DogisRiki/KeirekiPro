#!/usr/bin/env bash
# backend の Go の部品と標準ライブラリの脆弱性のうち、make vuln(govulncheck)が呼ばれる箇所を見つけたものを直す PR を作る(go_run)。
# 部品は go get と go mod tidy で直し、標準ライブラリは go.mod の toolchain と golang のイメージの版を1つの PR で上げる。
# Dependabot の PR か同じ名前のブランチがある組と、Claude の変更のブランチ(lib-claude-auto-fix.sh の target_names の名前)が
# origin にある組では作らない。
# PR を作れなかった組は、環境変数 VULN_FIX_UNRESOLVED のファイルに、1行に1つの JSON {kind, group, reason} で書く
# (claude-auto-fix の dispatch が成果物で読む)。go_run は、始めにファイルを空にする。
# 書くのは go_run の4か所。組を読む前に止まる2か所は、組が無いので書かない。
# 使い方: backend-vuln-fix.sh go_run(GH_TOKEN が要る)。
# tree vulncheck go_bump digest は claude-auto-fix の確認のスクリプトが呼ぶ。ほかはテストが呼ぶ。
# tree resolved vulnerable in_range は、Gradle の依存の木を読む。claude-auto-fix の種類 maven の確かめ
# (claude-auto-fix-verify.sh の confirm_maven)だけが使うので、種類 maven を消すときに一緒に消す
set -euo pipefail
# shellcheck source=.github/scripts/lib-claude-auto-fix.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib-claude-auto-fix.sh"
BACKEND=backend
# 警告の範囲(">= 11.0.0, < 11.0.28" の形)に版 $1 が入るか。版の大小は sort -V で比べる
in_range() {
    local cond op bound r conds
    IFS=',' read -ra conds <<<"$2"
    for cond in "${conds[@]}"; do
        cond="${cond// /}"; op="${cond%%[0-9]*}"; bound="${cond#"$op"}"
        if [ "$1" = "$bound" ]; then r=0
        elif [ "$(printf '%s\n%s\n' "$1" "$bound" | sort -V | head -n 1)" = "$1" ]; then r=-1
        else r=1; fi
        case "$op" in
            '<') [ "$r" -lt 0 ] ;; '<=') [ "$r" -le 0 ] ;; '>') [ "$r" -gt 0 ] ;;
            '>=') [ "$r" -ge 0 ] ;; '=' | '') [ "$r" -eq 0 ] ;; *) false ;;
        esac || return 1
    done
}
# Gradle の依存の木(dependencies と buildEnvironment の出力)から、解決した「<group:name> <版>」を出す。
# 解決していない宣言((n))と、解決先の無い版の制約({strictly …})は読まない
resolved() {
    sed -nE 's/^[| +\\-]*--- //p' "$1" | sed -E 's/ \([*c]\)$//' |
        awk '/ \(n\)$|^project / { next }
             { split($0, p, " -> "); split(p[1], c, ":"); v = (2 in p) ? p[2] : c[3]
               if (c[2] != "" && v != "" && v !~ /^\{/) print c[1] ":" c[2], v }' | LC_ALL=C sort -u
}
# 依存の木の <名前> の版のうち、範囲 $3 に入る版を出す。範囲を省くと組 $4 の範囲のどれかで見る。1つでもあれば 0
vulnerable() {
    local v range found=1
    while IFS= read -r v; do
        while IFS= read -r range; do
            if in_range "$v" "$range"; then echo "$v"; found=0; break; fi
        done < <(if [ -n "$3" ]; then echo "$3"; else jq -r '.ranges[]' <<<"$4"; fi)
    done < <(resolved "$1" | awk -v n="$2" '$1 == n { print $2 }')
    return "$found"
}
slug() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' '-' | sed -E 's/-+/-/g; s/^-//; s/-$//'; }
# 依存の木を書き出す。ビルドには GH_TOKEN を渡さない。解決に失敗した部品があれば 0 以外
tree() {
    (cd "$BACKEND" && env -u GH_TOKEN ./gradlew -q --console=plain dependencies buildEnvironment </dev/null) >"$1" &&
        ! grep -q ' FAILED' "$1"
}
# PR を作れなかった組 $2(種類 $1)を、VULN_FIX_UNRESOLVED のファイルに理由 $3 と1行の JSON で足す。
# 環境変数が無ければ書かない
unresolved() {
    [ -n "${VULN_FIX_UNRESOLVED:-}" ] || return 0
    jq -nc --arg k "$1" --argjson g "$2" --arg r "$3" '{kind: $k, group: $g, reason: $r}' >>"$VULN_FIX_UNRESOLVED" ||
        echo "::error::vuln-fix の結果のファイルに書けませんでした(${3})。"
}
# 種類 $1 の組 $2 の Claude の変更のブランチが origin にあれば 0、無ければ 1、名前を作れなければ 2 を返す
# (git ls-remote --exit-code はブランチが無いときに 2 で終わるので、そのまま返さない)
claude_exists() {
    local b
    b=$(target_names "$1" "$(target_key "$1" "$2")" | jq -er .branch) || return 2
    git ls-remote --exit-code --heads origin "$b" >/dev/null || return 1
    echo "::notice::Claude の変更のブランチ ${b} があるので作りません。"
}
# --- Go の仕事(go_run)----------------------------------------------------
# golang のイメージの版を上げる Dockerfile(開発環境と本番の backend のイメージ)
GO_DOCKERFILES="docker/backend/Dockerfile docker/backend/Dockerfile.prod"
# govulncheck の JSON(整形した JSON の並び)から、呼ばれる箇所のある脆弱性(trace[0] に function のある finding)を、
# 標準ライブラリと部品ごとにまとめ、直した版のうちいちばん新しい版を選ぶ。直した版の無い脆弱性は nofix に出す
go_plan() {
    jq -s 'def vkey: ltrimstr("v") | split("+")[0] | split("-") as $p
                | ($p[0] | split(".") | map(tonumber? // 0)) + [if ($p | length) > 1 then 0 else 1 end];
        def std: .trace[0].module | IN("stdlib", "toolchain");
        [ .[] | .finding? // empty | select(.trace[0].function != null) ] as $called
        | ($called | map(select(.fixed_version != null))) as $fix
        | { stdlib: ($fix | map(select(std))
                | if length == 0 then null
                  else { version: (map(.fixed_version) | max_by(vkey) | ltrimstr("v")), osv: (map(.osv) | unique) } end),
            modules: ($fix | map(select(std | not)) | group_by(.trace[0].module)
                | map({ module: .[0].trace[0].module, version: (map(.fixed_version) | max_by(vkey)), osv: (map(.osv) | unique) })),
            nofix: ($called | map(select(.fixed_version == null) | .osv) | unique) }' "$1"
}
# govulncheck の JSON を $1 に書く。go.mod の toolchain の行の Go で調べるため、GOTOOLCHAIN=auto にする
vulncheck() { (cd "$BACKEND" && env -u GH_TOKEN GOTOOLCHAIN=auto go tool govulncheck -format json ./... </dev/null) >"$1"; }
# イメージ $1 の digest(CPU ごとのイメージをまとめた索引の digest)を出す
digest() { docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' | jq -re '.digest | select(test("^sha256:[0-9a-f]{64}$"))'; }
# go.mod の toolchain の行と、Dockerfile の golang のイメージ(golang:<版>-<種類>@sha256:<digest>)を Go $1 にする。
# digest は種類ごとに1度だけ読む。toolchain の行が無いか、上げられない Dockerfile があれば 0 以外
go_bump() {
    local kinds kind d f
    grep -q '^toolchain go' "$BACKEND/go.mod" || return 1
    sed -i -E "s/^toolchain go[^ ]+\$/toolchain go$1/" "$BACKEND/go.mod"
    # shellcheck disable=SC2086 # GO_DOCKERFILES は空白で区切った一覧
    kinds=$(sed -nE 's/^FROM golang:[0-9.]+-([a-z0-9]+)@sha256:[0-9a-f]{64}( .*)?$/\1/p' $GO_DOCKERFILES | LC_ALL=C sort -u)
    for kind in $kinds; do
        d=$(digest "golang:$1-$kind") || return 1
        for f in $GO_DOCKERFILES; do
            sed -i -E "s/^FROM golang:[0-9.]+-$kind@sha256:[0-9a-f]{64}/FROM golang:$1-$kind@$d/" "$f"
        done
    done
    for f in $GO_DOCKERFILES; do
        grep -q "^FROM golang:$1-" "$f" && ! grep -E '^FROM golang:' "$f" | grep -qvF "FROM golang:$1-" || return 1
    done
}
# shellcheck disable=SC2016 # 本文の ` は Markdown の印であり、シェルの展開ではない
go_pr_body() {
    printf '## 概要\n%s。\n' "$2"
    printf 'この PR は、定期実行のワークフロー backend-vuln-fix の Go の仕事が、`make vuln`(govulncheck)で呼ばれる箇所のある脆弱性を見つけて作った。\n'
    printf '直した版が公開から72時間たっていなければ、公開の時刻の検査がこの PR を止める。そのときは、所有者が ci-tool-fast-update の決まりで扱いを決める。\n'
    printf '\n## 消える脆弱性\n'
    jq -r '.osv[] | "- https://pkg.go.dev/vuln/\(.)"' <<<"$1"
    printf '\nRefs: N/A\n'
}
# 直したあとに調べ直し、jq の式 $1 が真なら(脆弱性が消えていれば)、ブランチ $2 に題 $3 でコミットして PR を作る。
# $4 は直し方の説明、$5 は組の JSON。直せていないか、送れなければ 0 以外
go_ship() {
    local after; after=$(mktemp)
    if git diff --quiet || ! vulncheck "$after" || ! go_plan "$after" | jq -e "$1" >/dev/null; then
        echo "::error::$3 ができませんでした。手で直してください。"; return 1; fi
    git switch -q -c "$2" && git add -u && git commit -q -m "$3" -m "Changes:
- $4
Reason:
- 呼ばれる箇所のある Go の脆弱性を消すため(backend-vuln-fix の Go の仕事が自動で作った)
BREAKING CHANGE: N/A
Related: N/A
Refs: N/A" && git push -q -u origin "$2" </dev/null &&
        gh pr create --base main --head "$2" --title "$3" --body "$(go_pr_body "$5" "$4")" </dev/null
}
# ブランチ $1 があるか、題に部品 $2 の名前を含む Dependabot の PR があれば 0
go_exists() {
    { [ -n "$2" ] && grep -qF " $2 " <<<"$open"; } || git ls-remote --exit-code --heads origin "$1" >/dev/null
}
go_run() {
    local json plan open group mod ver branch title rc failed=0
    [ -z "${VULN_FIX_UNRESOLVED:-}" ] || : >"$VULN_FIX_UNRESOLVED"
    json=$(mktemp)
    if (cd "$BACKEND" && env -u GH_TOKEN GOTOOLCHAIN=auto make vuln </dev/null); then
        echo "呼ばれる箇所のある Go の脆弱性はありません。"; return 0; fi
    vulncheck "$json" || { echo "::error::govulncheck の JSON を読めませんでした。"; return 1; }
    plan=$(go_plan "$json")
    jq -r '.nofix[] | "::warning::\(.) は直した版が無いので、PR を作りません。"' <<<"$plan"
    if jq -e '.stdlib == null and (.modules | length) == 0' <<<"$plan" >/dev/null; then
        jq -e '.nofix | length > 0' <<<"$plan" >/dev/null && return 0
        echo "::error::make vuln が失敗しましたが、呼ばれる箇所のある脆弱性を読めませんでした。"; return 1; fi
    open=$(gh pr list --author app/dependabot --state open --limit 200 --json title --jq '.[].title')
    gh auth setup-git
    git config user.name "keirekipro-vuln-fix-bot" && git config user.email "vuln-fix-bot@users.noreply.github.com"
    group=$(jq -c '.stdlib // empty' <<<"$plan")
    if [ -n "$group" ]; then
        ver=$(jq -r .version <<<"$group"); branch="chore/backend-vuln-fix-go-stdlib-$(slug "$ver")"
        title="chore: backend の Go を ${ver} に上げる"
        rc=0; claude_exists go-stdlib "$group" || rc=$?
        if [ "$rc" -eq 2 ]; then echo "::error::Go ${ver}: Claude の変更のブランチの名前を作れませんでした。"; failed=1
        elif [ "$rc" -eq 0 ]; then :
        elif go_exists "$branch" ""; then echo "::notice::Go ${ver}: ブランチ ${branch} があるので作りません。"
        else
            git switch -q -f --detach origin/main
            if go_bump "$ver"; then
                go_ship '.stdlib == null' "$branch" "$title" \
                    "go.mod の toolchain と2つの Dockerfile の golang のイメージを Go ${ver} に上げ、標準ライブラリの脆弱性を消す" "$group" ||
                    { unresolved go-stdlib "$group" "Go を上げた変更を PR にできなかった"; failed=1; }
            else echo "::error::Go を ${ver} に上げられませんでした。手で直してください。"
                unresolved go-stdlib "$group" "Go の版を上げられなかった"; failed=1; fi
        fi
    fi
    while IFS= read -r group <&3; do
        mod=$(jq -r .module <<<"$group"); ver=$(jq -r .version <<<"$group")
        branch="chore/backend-vuln-fix-go-$(slug "${mod}-${ver}")"; title="chore: backend の Go の部品 ${mod} を ${ver} 以上に上げる"
        rc=0; claude_exists go-module "$group" || rc=$?
        if [ "$rc" -eq 0 ]; then continue; fi
        if [ "$rc" -eq 2 ]; then echo "::error::${mod} ${ver}: Claude の変更のブランチの名前を作れませんでした。"; failed=1; continue; fi
        if go_exists "$branch" "$mod"; then
            echo "::notice::${mod} ${ver}: Dependabot の PR かブランチ ${branch} があるので作りません。"; continue; fi
        git switch -q -f --detach origin/main
        if (cd "$BACKEND" && env -u GH_TOKEN GOTOOLCHAIN=auto go get "${mod}@${ver}" </dev/null &&
            env -u GH_TOKEN GOTOOLCHAIN=auto go mod tidy </dev/null); then
            go_ship "[.modules[] | select(.module == \"${mod}\")] | length == 0" "$branch" "$title" \
                "Go の部品 ${mod} を、go get と go mod tidy で ${ver} に上げ、脆弱性を消す" "$group" ||
                { unresolved go-module "$group" "部品を上げた変更を PR にできなかった"; failed=1; }
        else echo "::error::${mod} を ${ver} に上げられませんでした。手で直してください。"
            unresolved go-module "$group" "go get か go mod tidy が失敗した"; failed=1; fi
    done 3< <(jq -c '.modules[]' <<<"$plan")
    return "$failed"
}
case "${1:-}" in
    go_run | resolved | vulnerable | go_plan | tree | vulncheck | go_bump | digest) "$@" ;;
    *) echo "使い方: backend-vuln-fix.sh go_run | resolved | vulnerable | go_plan | tree | vulncheck | go_bump | digest" >&2; exit 2 ;;
esac
