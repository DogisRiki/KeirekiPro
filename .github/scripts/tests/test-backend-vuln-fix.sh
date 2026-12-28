#!/usr/bin/env bash
# =====================================================================
# backend-vuln-fix.sh の自動テスト
#
# Go の仕事の go_run は、本物の git(手元の bare のリポジトリを origin にする)と、
# make・go・gh・docker の代わりのスクリプトで、PR を作るまでを流して確かめる。
# 外から呼ぶ vulncheck go_bump digest も、同じ代わりのスクリプトで呼んで確かめる。
#
# 場合の名前を KP_TEST_CASE に入れると、その場合だけを流す(例: KP_TEST_CASE=go_stdlib_pr)。
# 名前は usage go_plan go_module_pr go_stdlib_pr
# go_not_called go_unfixed go_unresolved go_leftover go_claude callable。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/backend-vuln-fix.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

if want usage; then
echo "使い方"
bash "$SCRIPT" unknown >/dev/null 2>&1
expect_eq "知らないサブコマンドは 2 で終わる" "$?" 2
bash "$SCRIPT" run >/dev/null 2>&1
expect_eq "PR を作る run は無く、go_run を使う(2 で終わる)" "$?" 2
fi

# govulncheck の JSON の finding を1つ出す。本物と同じく、複数行に整形した JSON を並べる。
# 呼ばれる箇所のある finding は trace[0] に function が入る。部品と package だけの finding は、呼ばれる箇所が無い
finding() { # osv module version fixed(none は直した版が無い) [package] [function]
    local fix='' pkg='' fn=''
    [ "$4" = none ] || fix="\"fixed_version\": \"$4\","
    [ -z "${5:-}" ] || pkg=",
        \"package\": \"$5\""
    [ -z "${6:-}" ] || fn=",
        \"function\": \"$6\""
    printf '{\n  "finding": {\n    "osv": "%s",\n    %s\n    "trace": [\n      {\n        "module": "%s",\n        "version": "%s"%s%s\n      }\n    ]\n  }\n}\n' \
        "$1" "$fix" "$2" "$3" "$pkg" "$fn"
}
config() { printf '{\n  "config": {\n    "scanner_name": "govulncheck",\n    "go_version": "go1.27.3",\n    "scan_level": "symbol"\n  }\n}\n'; }

if want go_plan; then
echo "go_plan: govulncheck の結果のまとめ方"
{
    config
    finding GO-2026-0001 stdlib v1.27.3 v1.27.4 net/http Serve
    finding GO-2026-0002 stdlib v1.27.3 v1.27.10 crypto/tls Conn.Read
    finding GO-2026-0002 stdlib v1.27.3 v1.27.10 crypto/tls
    finding GO-2026-0003 stdlib v1.27.3 v1.28.1
    finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn
    finding GO-2026-0011 golang.org/x/net v0.37.0 v0.39.0 golang.org/x/net/html Parse
    finding GO-2026-0012 golang.org/x/net v0.37.0 v0.45.0 golang.org/x/net/idna
    finding GO-2026-0020 gopkg.in/yaml.v3 v3.0.0 v3.0.1
    finding GO-2026-0030 golang.org/x/crypto v0.40.0 none golang.org/x/crypto/ssh Dial
} >"$WORK/govuln.json"
if ! out=$(bash "$SCRIPT" go_plan "$WORK/govuln.json"); then ng "go_plan が失敗した"; out='{}'; fi
expect_eq "標準ライブラリは、呼ばれる箇所のある脆弱性の直した版のうち、いちばん新しい版にする(1.27.10 は 1.27.4 より新しい)" \
    "$(jq -c '.stdlib' <<<"$out")" '{"version":"1.27.10","osv":["GO-2026-0001","GO-2026-0002"]}'
expect_eq "部品は部品ごとにまとめ、呼ばれる箇所の無い脆弱性(package だけ・部品だけ)は数えない" \
    "$(jq -c '.modules' <<<"$out")" '[{"module":"golang.org/x/net","version":"v0.39.0","osv":["GO-2026-0010","GO-2026-0011"]}]'
expect_eq "直した版の無い脆弱性は nofix に出す" "$(jq -c '.nofix' <<<"$out")" '["GO-2026-0030"]'
{ config; finding GO-2026-0003 stdlib v1.27.3 v1.28.1 net/http; finding GO-2026-0020 gopkg.in/yaml.v3 v3.0.0 v3.0.1; } >"$WORK/govuln-none.json"
expect_eq "呼ばれる箇所のある脆弱性が無ければ、直すものは無い" "$(bash "$SCRIPT" go_plan "$WORK/govuln-none.json" | jq -c '[.stdlib, .modules, .nofix]')" '[null,[],[]]'
fi

# go_run を、本物の git(手元の bare のリポジトリを origin にする)と、make・go・gh・docker の代わりのスクリプトで流す。
# 代わりの go は、作業フォルダの go.mod の版に合わせて、$GO_FIX の下の結果を出す(直せば消える)。
# 代わりのスクリプトは、呼ばれた引数を $GO_LOG に書く
GO_FILES="docker/backend/Dockerfile docker/backend/Dockerfile.prod"
DIGEST_OLD="sha256:$(printf 'a%.0s' $(seq 64))"
DIGEST_NEW="sha256:$(printf 'b%.0s' $(seq 64))"
go_setup() { # 作業の名前
    local d=$WORK/$1 f
    GO_REPO=$d/repo GO_ORIGIN=$d/origin.git GO_LOG=$d/log GO_FIX=$d/fix GO_STUB=$d/bin GO_UNRESOLVED=$d/unresolved.jsonl
    mkdir -p "$GO_REPO/backend" "$GO_FIX" "$GO_STUB" && : >"$GO_LOG"
    git init -q --bare "$GO_ORIGIN"
    printf 'module example.test/backend\n\ngo 1.27.0\n\ntoolchain go1.27.3\n\nrequire golang.org/x/net v0.37.0\n' >"$GO_REPO/backend/go.mod"
    printf 'golang.org/x/net v0.37.0 h1:old\n' >"$GO_REPO/backend/go.sum"
    for f in $GO_FILES; do
        mkdir -p "$GO_REPO/$(dirname "$f")"
        printf 'FROM golang:1.27.3-trixie@%s AS builder\nRUN go build\nFROM gcr.io/distroless/static-debian13:nonroot@%s\n' "$DIGEST_OLD" "$DIGEST_OLD" >"$GO_REPO/$f"
    done
    printf 'FROM docker:29-cli@%s AS docker-cli\nFROM golang:1.27.3-trixie@%s\n' "$DIGEST_OLD" "$DIGEST_OLD" >"$GO_REPO/docker/backend/Dockerfile"
    (cd "$GO_REPO" && git init -q && git checkout -q -b main && git add -A &&
        git -c user.name=t -c user.email=t@example.test commit -q -m init &&
        git remote add origin "$GO_ORIGIN" && git push -q origin main && git fetch -q origin) || ng "作業のリポジトリを作れなかった"
    config >"$GO_FIX/always.json"
    finding GO-2026-0020 gopkg.in/yaml.v3 v3.0.0 v3.0.1 gopkg.in/yaml.v3 >>"$GO_FIX/always.json"
    : >"$GO_FIX/stdlib.json"
    : >"$GO_FIX/net.json"
    cat >"$GO_STUB/make" <<'EOF'
#!/usr/bin/env bash
echo "make $*" >>"$GO_LOG"
exit "${STUB_MAKE_RC:-2}"
EOF
    cat >"$GO_STUB/go" <<'EOF'
#!/usr/bin/env bash
echo "go $* (GOTOOLCHAIN=${GOTOOLCHAIN:-})" >>"$GO_LOG"
case "$1" in
    tool)
        cat "$GO_FIX/always.json"
        if grep -qx 'toolchain go1.27.3' go.mod; then cat "$GO_FIX/stdlib.json"; fi
        if grep -q 'golang.org/x/net v0.37.0' go.mod; then cat "$GO_FIX/net.json"; fi ;;
    get) [ -z "${STUB_GET_FAIL:-}" ] || exit 1; [ -n "${STUB_GET_NOOP:-}${STUB_KEEP_VULN:-}" ] || sed -i "s#golang.org/x/net v0.37.0#golang.org/x/net ${2#*@}#" go.mod ;;
    mod) [ -n "${STUB_GET_NOOP:-}" ] || echo "golang.org/x/net ${STUB_TIDY:-new} h1:new" >go.sum ;;
esac
EOF
    cat >"$GO_STUB/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$GO_LOG"
if [ "$1 $2" = "pr list" ]; then printf '%s\n' "${STUB_OPEN_TITLES:-}"; fi
if [ "$1 $2" = "pr create" ]; then
    [ -z "${STUB_PR_FAIL:-}" ] || exit 1
    echo "$6" >>"$GO_FIX/prs"
fi
# PR を作ったブランチの一覧 $GO_FIX/prs から、ブランチの PR の一覧を返す。閉じた PR も返すのは state=all のときだけである
if [ "$1" = api ]; then
    [ -z "${STUB_API_FAIL:-}" ] || exit 1
    b=${2#"repos/o/r/pulls?state=all&head=o:"}
    [ "$b" != "$2" ] || { echo "知らない取り先: $2" >&2; exit 1; }
    if grep -qxF "${b%&per_page=1}" "$GO_FIX/prs" 2>/dev/null; then echo '[{"number":1}]'; else echo '[]'; fi
fi
EOF
    cat >"$GO_STUB/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >>"$GO_LOG"
[ -z "${STUB_DOCKER_FAIL:-}" ] || exit 1
printf '{"schemaVersion":2,"mediaType":"application/vnd.oci.image.index.v1+json","digest":"%s","size":1}\n' "$DIGEST_NEW"
EOF
    chmod +x "$GO_STUB"/*
}
go_run() { # go_run を流し、出力を $GO_OUT、終了コードを $GO_RC に入れる
    GO_OUT=$(cd "$GO_REPO" && env PATH="$GO_STUB:$PATH" GO_LOG="$GO_LOG" GO_FIX="$GO_FIX" DIGEST_NEW="$DIGEST_NEW" \
        GITHUB_REPOSITORY=o/r VULN_FIX_UNRESOLVED="$GO_UNRESOLVED" bash "$SCRIPT" go_run 2>&1)
    GO_RC=$?
}
branches() { git --git-dir="$GO_ORIGIN" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '; }
changed() { git --git-dir="$GO_ORIGIN" diff --name-only main "$1" | tr '\n' ' '; }
shown() { git --git-dir="$GO_ORIGIN" show "$1:$2"; }
prs() { grep -c '^gh pr create' "$GO_LOG"; }

if want go_module_pr; then
echo "go_run: Go の部品の脆弱性で go get の PR を作る"
go_setup go-module
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
go_run
expect_eq "PR を作って 0 で終わる" "$GO_RC" 0
expect_eq "部品と直した版の名前のブランチを送る(標準ライブラリのブランチは作らない)" "$(branches)" 'chore/backend-vuln-fix-go-golang-org-x-net-v0-38-0 main '
expect_eq "go get と go mod tidy で直す" "$(grep -c -e '^go get golang.org/x/net@v0.38.0 ' -e '^go mod tidy ' "$GO_LOG")" 2
expect_eq "変えるのは go.mod と go.sum だけ" "$(changed chore/backend-vuln-fix-go-golang-org-x-net-v0-38-0)" 'backend/go.mod backend/go.sum '
expect_eq "go.mod の部品の版が上がる" "$(shown chore/backend-vuln-fix-go-golang-org-x-net-v0-38-0 backend/go.mod | grep -c 'golang.org/x/net v0.38.0')" 1
expect_eq "PR を1つ作る" "$(prs)" 1
expect_eq "PR の題に部品と直した版を書く" "$(grep -cF -- '--title chore: backend の Go の部品 golang.org/x/net を v0.38.0 以上に上げる' "$GO_LOG")" 1
expect_eq "PR の本文に消える脆弱性を書く" "$(grep -cF 'https://pkg.go.dev/vuln/GO-2026-0010' "$GO_LOG")" 1
expect_eq "直したあとに、toolchain の行の Go で調べ直す" "$(grep -c '^go tool govulncheck -format json ./... (GOTOOLCHAIN=auto)$' "$GO_LOG")" 2
git -C "$GO_REPO" switch -q -f main # 本物の仕事は、毎回 main を取り出し直してから動く
go_run
expect_eq "ブランチの PR があれば、もう1度は作らない" "$GO_RC:$(prs)" 0:1
go_setup go-module-dependabot
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
STUB_OPEN_TITLES='chore(deps): bump golang.org/x/net from 0.37.0 to 0.38.0 in /backend' go_run
expect_eq "Dependabot の PR があれば作らない" "$GO_RC:$(prs):$(branches)" '0:0:main '
fi

if want go_stdlib_pr; then
echo "go_run: 標準ライブラリの脆弱性で toolchain と docker/backend の2つの Dockerfile を上げる"
go_setup go-stdlib
{
    finding GO-2026-0001 stdlib v1.27.3 v1.27.4 net/http Serve
    finding GO-2026-0002 stdlib v1.27.3 v1.27.4 crypto/tls Conn.Read
} >"$GO_FIX/stdlib.json"
go_run
stdlib_branch=chore/backend-vuln-fix-go-stdlib-1-27-4
expect_eq "PR を作って 0 で終わる" "$GO_RC" 0
expect_eq "Go の版の名前のブランチを送る" "$(branches)" "$stdlib_branch main "
expect_eq "go.mod と docker/backend の2つの Dockerfile を1つのブランチで変える" "$(changed "$stdlib_branch")" \
    'backend/go.mod docker/backend/Dockerfile docker/backend/Dockerfile.prod '
expect_eq "go.mod の toolchain を上げる" "$(shown "$stdlib_branch" backend/go.mod | grep '^toolchain')" 'toolchain go1.27.4'
for f in $GO_FILES; do
    expect_eq "$f の golang のイメージを、新しい版とその digest にする" "$(shown "$stdlib_branch" "$f" | grep -c "^FROM golang:1.27.4-trixie@${DIGEST_NEW}\( AS builder\)\?$")" 1
    expect_eq "$f の golang でないイメージは変えない" "$(shown "$stdlib_branch" "$f" | grep -c "^FROM .*@${DIGEST_OLD}")" 1
done
expect_eq "digest は新しい版のイメージから1度だけ読む" "$(grep '^docker ' "$GO_LOG")" "docker buildx imagetools inspect golang:1.27.4-trixie --format {{json .Manifest}}"
expect_eq "PR を1つ作り、題に Go の版を書く" "$(prs):$(grep -cF -- '--title chore: backend の Go を 1.27.4 に上げる' "$GO_LOG")" 1:1
expect_eq "PR の本文に消える脆弱性を書く" "$(grep -cF -e 'https://pkg.go.dev/vuln/GO-2026-0001' -e 'https://pkg.go.dev/vuln/GO-2026-0002' "$GO_LOG")" 2
expect_eq "部品の go get は動かさない" "$(grep -c '^go get' "$GO_LOG")" 0
fi

if want go_not_called; then
echo "go_run: 呼ばれる箇所の無い脆弱性では PR を作らない"
go_setup go-not-called
STUB_MAKE_RC=0 go_run
expect_eq "make vuln が成功すれば、0 で終わる" "$GO_RC" 0
expect_eq "make vuln を動かす" "$(grep -c '^make vuln$' "$GO_LOG")" 1
expect_eq "make vuln が成功すれば、JSON の検査も PR も作らない" "$(grep -c -e '^go ' -e '^gh ' "$GO_LOG"):$(branches)" '0:main '
go_setup go-not-called-json
go_run
expect_eq "make vuln が失敗したのに直すものが無ければ、失敗で終える" "$GO_RC" 1
expect_eq "そのときも PR とブランチを作らない" "$(prs):$(branches)" '0:main '
fi

if want go_unfixed; then
echo "go_run: 直せなかったとき"
go_setup go-unfixed
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
finding GO-2026-0001 stdlib v1.27.3 v1.27.4 net/http Serve >"$GO_FIX/stdlib.json"
STUB_GET_NOOP=1 go_run
expect_eq "部品を直せなければ失敗で終える" "$GO_RC" 1
expect_eq "直せなかった部品の PR は作らず、ほかの組(標準ライブラリ)の PR は作る" "$(prs):$(branches)" '1:chore/backend-vuln-fix-go-stdlib-1-27-4 main '
go_setup go-still-vulnerable
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
STUB_KEEP_VULN=1 go_run # go.sum だけが変わり、部品の版は上がらない
expect_eq "差分はできても、調べ直して脆弱性が残っていれば、PR を作らずに失敗で終える" "$GO_RC:$(prs):$(branches)" '1:0:main '
go_setup go-nofix
{ finding GO-2026-0030 golang.org/x/crypto v0.40.0 none golang.org/x/crypto/ssh Dial; } >"$GO_FIX/net.json"
go_run
expect_eq "直した版の無い脆弱性だけなら、警告を出して 0 で終える" "$GO_RC:$(prs):$(grep -c 'GO-2026-0030' <<<"$GO_OUT")" 0:0:1
fi

unresolved_lines() { if [ -f "$GO_UNRESOLVED" ]; then wc -l <"$GO_UNRESOLVED" | tr -d ' '; else echo none; fi; }
unresolved_of() { jq -r "$1" "$GO_UNRESOLVED" 2>/dev/null; }

if want go_unresolved; then
echo "go_run: PR を作れなかった組を結果のファイルに書く"
std_group='{"osv":["GO-2026-0001","GO-2026-0002"],"version":"1.27.4"}'
mod_group='{"module":"golang.org/x/net","osv":["GO-2026-0010"],"version":"v0.38.0"}'
std_findings() {
    finding GO-2026-0001 stdlib v1.27.3 v1.27.4 net/http Serve
    finding GO-2026-0002 stdlib v1.27.3 v1.27.4 crypto/tls Conn.Read
}
go_setup go-unresolved-bump
std_findings >"$GO_FIX/stdlib.json"
STUB_DOCKER_FAIL=1 go_run
expect_eq "Go の版を上げられない: 1 で終わり、1行だけ書く" "$GO_RC:$(unresolved_lines)" 1:1
expect_eq "Go の版を上げられない: 種類と理由" "$(unresolved_of '[.kind, .reason] | join(":")')" "go-stdlib:Go の版を上げられなかった"
expect_eq "Go の標準ライブラリの組を1行にまとめる(組は go_plan の stdlib)" "$(jq -cS .group "$GO_UNRESOLVED" 2>/dev/null)" "$std_group"
go_setup go-unresolved-std-ship
std_findings >"$GO_FIX/stdlib.json"
STUB_PR_FAIL=1 go_run
expect_eq "Go を上げた変更を PR にできない: 1 で終わり、1行だけ書く" "$GO_RC:$(unresolved_lines)" 1:1
expect_eq "Go を上げた変更を PR にできない: 種類と理由" "$(unresolved_of '[.kind, .reason] | join(":")')" "go-stdlib:Go を上げた変更を PR にできなかった"
expect_eq "Go を上げた変更を PR にできない: 組" "$(jq -cS .group "$GO_UNRESOLVED" 2>/dev/null)" "$std_group"
go_setup go-unresolved-get
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
STUB_GET_FAIL=1 go_run
expect_eq "go get が失敗する: 1 で終わり、1行だけ書く" "$GO_RC:$(unresolved_lines)" 1:1
expect_eq "go get が失敗する: 種類と理由" "$(unresolved_of '[.kind, .reason] | join(":")')" "go-module:go get か go mod tidy が失敗した"
expect_eq "go get が失敗する: 組は go_plan の modules の組" "$(jq -cS .group "$GO_UNRESOLVED" 2>/dev/null)" "$mod_group"
go_setup go-unresolved-mod-ship
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
STUB_GET_NOOP=1 go_run
expect_eq "部品を上げた変更を PR にできない: 1 で終わり、1行だけ書く" "$GO_RC:$(unresolved_lines)" 1:1
expect_eq "部品を上げた変更を PR にできない: 種類と理由" "$(unresolved_of '[.kind, .reason] | join(":")')" "go-module:部品を上げた変更を PR にできなかった"
expect_eq "部品を上げた変更を PR にできない: 組" "$(jq -cS .group "$GO_UNRESOLVED" 2>/dev/null)" "$mod_group"
go_setup go-unresolved-ok
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
std_findings >"$GO_FIX/stdlib.json"
printf 'stale\n' >"$GO_UNRESOLVED"
go_run
expect_eq "PR を作れた: 0 で終わり、結果のファイルを空にする" "$GO_RC:$(prs):$(unresolved_lines)" 0:2:0
go_setup go-unresolved-noread
go_run # make vuln が失敗したのに、呼ばれる箇所のある脆弱性を読めない(組を読む前に止まる)
expect_eq "組を読む前に止まれば、1 で終わり、書かない" "$GO_RC:$(unresolved_lines)" 1:0
fi

if want go_leftover; then
echo "go_run: 前の実行が push のあとに PR を作れなかった組"
left_std=chore/backend-vuln-fix-go-stdlib-1-27-4
left_mod=chore/backend-vuln-fix-go-golang-org-x-net-v0-38-0
# main を1つ進めてから、go_run を流し直す。本物の仕事は、毎回 main を取り出し直してから動く
go_again() {
    git -C "$GO_REPO" switch -q -f main
    git -C "$GO_REPO" branch -q -D "$left_std" "$left_mod" 2>/dev/null
    git -C "$GO_REPO" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m next
    git -C "$GO_REPO" push -q origin main
    : >"$GO_LOG"
    go_run
}
parent_is_main() { [ "$(git --git-dir="$GO_ORIGIN" rev-parse "$1^")" = "$(git --git-dir="$GO_ORIGIN" rev-parse main)" ] && echo yes; }
go_setup go-leftover
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
finding GO-2026-0001 stdlib v1.27.3 v1.27.4 net/http Serve >"$GO_FIX/stdlib.json"
STUB_PR_FAIL=1 go_run
expect_eq "PR を作れなければ、1 で終わり、ブランチが残る" "$GO_RC:$(branches)" "1:$left_mod $left_std main "
before=$(git --git-dir="$GO_ORIGIN" rev-parse "$left_std" "$left_mod")
STUB_API_FAIL=1 go_again
expect_eq "残ったブランチの PR を読めなければ、作らずに 1 で終わる" "$GO_RC:$(prs)" 1:0
expect_eq "残ったブランチの PR を読めなければ、ブランチを書き換えない" "$(git --git-dir="$GO_ORIGIN" rev-parse "$left_std" "$left_mod")" "$before"
go_again
expect_eq "次の実行が、標準ライブラリと部品の PR を作り、0 で終わる" "$GO_RC:$(prs)" 0:2
expect_eq "残ったブランチを、今の main から作り直す" "$(parent_is_main "$left_std"):$(parent_is_main "$left_mod")" yes:yes
go_again
expect_eq "PR を作ったあとの実行では、閉じた PR も数えて、もう1度は作らない" "$GO_RC:$(prs)" 0:0
fi

if want go_claude; then
echo "go_run: Claude の変更のブランチがある組で PR を作らない"
go_setup go-claude
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
finding GO-2026-0001 stdlib v1.27.3 v1.27.4 net/http Serve >"$GO_FIX/stdlib.json"
git --git-dir="$GO_ORIGIN" branch fix/claude-auto-fix-backend-vuln-fix-go-stdlib-1-27-4 main
git --git-dir="$GO_ORIGIN" branch fix/claude-auto-fix-backend-vuln-fix-go-golang-org-x-net-v0-38-0 main
go_run
expect_eq "Claude の変更のブランチがある: 0 で終わる" "$GO_RC" 0
expect_eq "Claude の変更のブランチがある: PR もブランチも作らない" "$(prs):$(branches)" \
    '0:fix/claude-auto-fix-backend-vuln-fix-go-golang-org-x-net-v0-38-0 fix/claude-auto-fix-backend-vuln-fix-go-stdlib-1-27-4 main '
expect_eq "Claude の変更のブランチがある: go get も digest の読み取りもしない" "$(grep -c -e '^go get' -e '^docker ' "$GO_LOG")" 0
expect_eq "Claude の変更のブランチがある: 結果のファイルに書かない" "$(unresolved_lines)" 0
fi

if want callable; then
echo "vulncheck go_bump digest を引数で呼べる"
go_setup callable
out=$(cd "$GO_REPO" && env PATH="$GO_STUB:$PATH" GO_LOG="$GO_LOG" DIGEST_NEW="$DIGEST_NEW" bash "$SCRIPT" digest golang:1.27.4-trixie)
expect_eq "digest: イメージの digest を出す" "$?:$out" "0:$DIGEST_NEW"
(cd "$GO_REPO" && env PATH="$GO_STUB:$PATH" GO_LOG="$GO_LOG" DIGEST_NEW="$DIGEST_NEW" bash "$SCRIPT" go_bump 1.27.4)
expect_eq "go_bump: 0 で終わり、toolchain の行を上げる" "$?:$(grep '^toolchain' "$GO_REPO/backend/go.mod")" "0:toolchain go1.27.4"
expect_eq "go_bump: Dockerfile の golang のイメージを上げる" "$(grep -c "^FROM golang:1.27.4-trixie@${DIGEST_NEW}" "$GO_REPO/docker/backend/Dockerfile.prod")" 1
finding GO-2026-0010 golang.org/x/net v0.37.0 v0.38.0 golang.org/x/net/http2 Server.ServeConn >"$GO_FIX/net.json"
(cd "$GO_REPO" && env PATH="$GO_STUB:$PATH" GO_LOG="$GO_LOG" GO_FIX="$GO_FIX" bash "$SCRIPT" vulncheck "$WORK/callable-vuln.json")
expect_eq "vulncheck: 0 で終わり、govulncheck の JSON を書く" "$?:$(bash "$SCRIPT" go_plan "$WORK/callable-vuln.json" | jq -r '.modules[0].module')" "0:golang.org/x/net"
fi

finish_tests
