#!/usr/bin/env bash
# =====================================================================
# cooldown-check-signer.sh の自動テスト(dependency-review CI から実行)
#
# curl と gh をスタブし、前の版と新しい版の署名した者の比べ方と、調べられないときの
# 扱いを検証する。npm の来歴の形は、2026-11-02 に registry.npmjs.org の
# /-/npm/v1/attestations/sigstore@3.0.0 と sigstore@3.1.0 から1回ずつ取った答えを
# もとにしてある。real_same の場合は、そのとき取った2つの来歴の証明書をそのまま使う。
# ほかの場合の証明書は、同じ拡張の OID を持たせて、テストの中で作る。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/cooldown-check-signer.sh"
WORK=$(mktemp -d) || exit 1
[ -n "$WORK" ] && [ -d "$WORK" ] || exit 1
trap 'rm -rf "$WORK"' EXIT
FAILED=0
CASE="${KP_TEST_CASE:-}"
NPM="https://registry.npm.invalid"
STUB="$WORK/stub"

mkdir -p "$WORK/bin" "$STUB/att" "$STUB/doc" "$STUB/tgz"

# --- curl と gh のスタブ -------------------------------------------------------------
# curl: 取った URL と --max-time の値を $STUB_CALLS に1行で記録する。
#   <NPM>/-/npm/v1/attestations/<名前>@<版>: $STUB_DIR/att/<名前の / を _ にしたもの>@<版>
#   <NPM>/.../<ファイル>.tgz: $STUB_DIR/tgz/<ファイル>.tgz
#   <NPM>/<名前>: $STUB_DIR/doc/<URL のままの名前>
#   ファイルの名前に .fail を足したファイルがあれば HTTP 500、.fail-once なら1回だけ 500。
#   ファイルが無ければ 404。
cat >"$WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
url="" out="" maxt="" prev=""
for a in "$@"; do
    case "$prev" in
    -o) out="$a" ;;
    --max-time) maxt="$a" ;;
    esac
    case "$a" in
    http*) url="$a" ;;
    esac
    prev="$a"
done
echo "GET ${url} max-time=${maxt}" >>"${STUB_CALLS:?}"
case "$url" in
"${STUB_NPM:?}"/-/npm/v1/attestations/*) f="${STUB_DIR:?}/att/$(printf '%s' "${url#*/attestations/}" | tr '/' '_')" ;;
*.tgz) f="${STUB_DIR:?}/tgz/${url##*/}" ;;
"${STUB_NPM}"/*) f="${STUB_DIR:?}/doc/${url#"${STUB_NPM}"/}" ;;
*) exit 6 ;;
esac
if [ -e "${f}.fail-once" ]; then rm -f "${f}.fail-once"; printf '{}' >"$out"; printf 500; exit 0; fi
if [ -e "${f}.fail" ]; then printf '{}' >"$out"; printf 500; exit 0; fi
if [ -f "$f" ]; then cp "$f" "$out"; printf 200; exit 0; fi
printf '{"error":"not found"}' >"$out"
printf 404
STUB
chmod +x "$WORK/bin/curl"

# gh: 引数を $STUB_CALLS に "GH <引数>" の1行で記録し、--bundle のファイルを
#   $STUB_DIR/gh-bundle.json に写す。$STUB_DIR/gh.fail があれば終了コード 1。
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "GH $*" >>"${STUB_CALLS:?}"
prev=""
for a in "$@"; do
    [ "$prev" = "--bundle" ] && cp "$a" "${STUB_DIR:?}/gh-bundle.json"
    prev="$a"
done
if [ -e "${STUB_DIR:?}/gh.fail" ]; then echo "verification failed" >&2; exit 1; fi
echo "Loaded digest sha512:... ✓ Verification succeeded!"
STUB
chmod +x "$WORK/bin/gh"

# --- 2026-11-02 に取った sigstore@3.0.0 と 3.1.0 の SLSA の来歴の証明書 -------------------
# 3つの欄は、どちらも OIDC の発行元 https://token.actions.githubusercontent.com、
# 元のリポジトリの ID 495574555、組み立ての設定
# https://github.com/sigstore/sigstore-js/.github/workflows/release.yml@refs/heads/main である。
cat >"$WORK/real-3.0.0.b64" <<'CERT'
MIIGtTCCBjugAwIBAgIUFZbCpi3CDAWvgrLHxtg1Y7uuzmUwCgYIKoZIzj0EAwMwNzEVMBMGA1UE
ChMMc2lnc3RvcmUuZGV2MR4wHAYDVQQDExVzaWdzdG9yZS1pbnRlcm1lZGlhdGUwHhcNMjQxMDE0
MTYxMzQ1WhcNMjQxMDE0MTYyMzQ1WjAAMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEf1geHKJm
qtJp8PDuLWzA/2kUwTWxIQZuDpBv+oyuT7r/Ja7Ro8kGEQrJ/DBFSpT/npc35Pk3LmmRylyYoedR
t6OCBVowggVWMA4GA1UdDwEB/wQEAwIHgDATBgNVHSUEDDAKBggrBgEFBQcDAzAdBgNVHQ4EFgQU
mohazNhKN4gAImBmQV8TTMyBpeswHwYDVR0jBBgwFoAU39Ppz1YkEZb5qNjpKFWixi4YZD8wYwYD
VR0RAQH/BFkwV4ZVaHR0cHM6Ly9naXRodWIuY29tL3NpZ3N0b3JlL3NpZ3N0b3JlLWpzLy5naXRo
dWIvd29ya2Zsb3dzL3JlbGVhc2UueW1sQHJlZnMvaGVhZHMvbWFpbjA5BgorBgEEAYO/MAEBBCto
dHRwczovL3Rva2VuLmFjdGlvbnMuZ2l0aHVidXNlcmNvbnRlbnQuY29tMBIGCisGAQQBg78wAQIE
BHB1c2gwNgYKKwYBBAGDvzABAwQoM2E1N2E3NDFiZmI5ZjdjM2JjYTY5YjYzZTE3MGZjMjhlOTQz
MmU2OTAVBgorBgEEAYO/MAEEBAdSZWxlYXNlMCIGCisGAQQBg78wAQUEFHNpZ3N0b3JlL3NpZ3N0
b3JlLWpzMB0GCisGAQQBg78wAQYED3JlZnMvaGVhZHMvbWFpbjA7BgorBgEEAYO/MAEIBC0MK2h0
dHBzOi8vdG9rZW4uYWN0aW9ucy5naXRodWJ1c2VyY29udGVudC5jb20wZQYKKwYBBAGDvzABCQRX
DFVodHRwczovL2dpdGh1Yi5jb20vc2lnc3RvcmUvc2lnc3RvcmUtanMvLmdpdGh1Yi93b3JrZmxv
d3MvcmVsZWFzZS55bWxAcmVmcy9oZWFkcy9tYWluMDgGCisGAQQBg78wAQoEKgwoM2E1N2E3NDFi
ZmI5ZjdjM2JjYTY5YjYzZTE3MGZjMjhlOTQzMmU2OTAdBgorBgEEAYO/MAELBA8MDWdpdGh1Yi1o
b3N0ZWQwNwYKKwYBBAGDvzABDAQpDCdodHRwczovL2dpdGh1Yi5jb20vc2lnc3RvcmUvc2lnc3Rv
cmUtanMwOAYKKwYBBAGDvzABDQQqDCgzYTU3YTc0MWJmYjlmN2MzYmNhNjliNjNlMTcwZmMyOGU5
NDMyZTY5MB8GCisGAQQBg78wAQ4EEQwPcmVmcy9oZWFkcy9tYWluMBkGCisGAQQBg78wAQ8ECwwJ
NDk1NTc0NTU1MCsGCisGAQQBg78wARAEHQwbaHR0cHM6Ly9naXRodWIuY29tL3NpZ3N0b3JlMBgG
CisGAQQBg78wAREECgwINzEwOTYzNTMwZQYKKwYBBAGDvzABEgRXDFVodHRwczovL2dpdGh1Yi5j
b20vc2lnc3RvcmUvc2lnc3RvcmUtanMvLmdpdGh1Yi93b3JrZmxvd3MvcmVsZWFzZS55bWxAcmVm
cy9oZWFkcy9tYWluMDgGCisGAQQBg78wARMEKgwoM2E1N2E3NDFiZmI5ZjdjM2JjYTY5YjYzZTE3
MGZjMjhlOTQzMmU2OTAUBgorBgEEAYO/MAEUBAYMBHB1c2gwWwYKKwYBBAGDvzABFQRNDEtodHRw
czovL2dpdGh1Yi5jb20vc2lnc3RvcmUvc2lnc3RvcmUtanMvYWN0aW9ucy9ydW5zLzExMzMxMjkw
Mzg3L2F0dGVtcHRzLzEwFgYKKwYBBAGDvzABFgQIDAZwdWJsaWMwgYkGCisGAQQB1nkCBAIEewR5
AHcAdQDdPTBqxscRMmMZHhyZZzcCokpeuN48rf+HinKALynujgAAAZKLzphoAAAEAwBGMEQCIHQ9
LL9LECgBdY6bClnXOGR7hznz7bzwEz0gPvFmanWuAiBeeN3h0wium7ANLgDTBsFqY/df2Op54BC9
EAtias1ZJjAKBggqhkjOPQQDAwNoADBlAjEA2bLa8wNOQQ43ANDZOFJ85DDyn4DaFWQFjoWlQP3R
FIYQ9WDD4a5km9mVxQ9og82+AjApsAV76yLFvmDXHiOHNptbeDageiM1/nWekZZJj1Cix43RclqC
Nu0Q4+fNKeqlrnU=
CERT
cat >"$WORK/real-3.1.0.b64" <<'CERT'
MIIGtTCCBjugAwIBAgIUN5/v7FqchUyUo5Nb+G9zfECOsAcwCgYIKoZIzj0EAwMwNzEVMBMGA1UE
ChMMc2lnc3RvcmUuZGV2MR4wHAYDVQQDExVzaWdzdG9yZS1pbnRlcm1lZGlhdGUwHhcNMjUwMjA0
MjAzNTQ3WhcNMjUwMjA0MjA0NTQ3WjAAMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEfBAonJlS
eH6t8S7LaYyGyJLIAeCdf2e1IjbOHBLoZTytrGL7dVCBdzLEWZa22cjYbihgfE57lIn9zW90Gy3m
7KOCBVowggVWMA4GA1UdDwEB/wQEAwIHgDATBgNVHSUEDDAKBggrBgEFBQcDAzAdBgNVHQ4EFgQU
mFmCQoyAACh9xjpWTS5e3Rne2a0wHwYDVR0jBBgwFoAU39Ppz1YkEZb5qNjpKFWixi4YZD8wYwYD
VR0RAQH/BFkwV4ZVaHR0cHM6Ly9naXRodWIuY29tL3NpZ3N0b3JlL3NpZ3N0b3JlLWpzLy5naXRo
dWIvd29ya2Zsb3dzL3JlbGVhc2UueW1sQHJlZnMvaGVhZHMvbWFpbjA5BgorBgEEAYO/MAEBBCto
dHRwczovL3Rva2VuLmFjdGlvbnMuZ2l0aHVidXNlcmNvbnRlbnQuY29tMBIGCisGAQQBg78wAQIE
BHB1c2gwNgYKKwYBBAGDvzABAwQoMDZjZDI2N2NiZGMyZWVhYTA0Mjk0OTk1NjIyZGI5ZjZhZDJm
YTdjZjAVBgorBgEEAYO/MAEEBAdSZWxlYXNlMCIGCisGAQQBg78wAQUEFHNpZ3N0b3JlL3NpZ3N0
b3JlLWpzMB0GCisGAQQBg78wAQYED3JlZnMvaGVhZHMvbWFpbjA7BgorBgEEAYO/MAEIBC0MK2h0
dHBzOi8vdG9rZW4uYWN0aW9ucy5naXRodWJ1c2VyY29udGVudC5jb20wZQYKKwYBBAGDvzABCQRX
DFVodHRwczovL2dpdGh1Yi5jb20vc2lnc3RvcmUvc2lnc3RvcmUtanMvLmdpdGh1Yi93b3JrZmxv
d3MvcmVsZWFzZS55bWxAcmVmcy9oZWFkcy9tYWluMDgGCisGAQQBg78wAQoEKgwoMDZjZDI2N2Ni
ZGMyZWVhYTA0Mjk0OTk1NjIyZGI5ZjZhZDJmYTdjZjAdBgorBgEEAYO/MAELBA8MDWdpdGh1Yi1o
b3N0ZWQwNwYKKwYBBAGDvzABDAQpDCdodHRwczovL2dpdGh1Yi5jb20vc2lnc3RvcmUvc2lnc3Rv
cmUtanMwOAYKKwYBBAGDvzABDQQqDCgwNmNkMjY3Y2JkYzJlZWFhMDQyOTQ5OTU2MjJkYjlmNmFk
MmZhN2NmMB8GCisGAQQBg78wAQ4EEQwPcmVmcy9oZWFkcy9tYWluMBkGCisGAQQBg78wAQ8ECwwJ
NDk1NTc0NTU1MCsGCisGAQQBg78wARAEHQwbaHR0cHM6Ly9naXRodWIuY29tL3NpZ3N0b3JlMBgG
CisGAQQBg78wAREECgwINzEwOTYzNTMwZQYKKwYBBAGDvzABEgRXDFVodHRwczovL2dpdGh1Yi5j
b20vc2lnc3RvcmUvc2lnc3RvcmUtanMvLmdpdGh1Yi93b3JrZmxvd3MvcmVsZWFzZS55bWxAcmVm
cy9oZWFkcy9tYWluMDgGCisGAQQBg78wARMEKgwoMDZjZDI2N2NiZGMyZWVhYTA0Mjk0OTk1NjIy
ZGI5ZjZhZDJmYTdjZjAUBgorBgEEAYO/MAEUBAYMBHB1c2gwWwYKKwYBBAGDvzABFQRNDEtodHRw
czovL2dpdGh1Yi5jb20vc2lnc3RvcmUvc2lnc3RvcmUtanMvYWN0aW9ucy9ydW5zLzEzMTQ0MzU3
Njg0L2F0dGVtcHRzLzEwFgYKKwYBBAGDvzABFgQIDAZwdWJsaWMwgYkGCisGAQQB1nkCBAIEewR5
AHcAdQDdPTBqxscRMmMZHhyZZzcCokpeuN48rf+HinKALynujgAAAZTSrRlwAAAEAwBGMEQCIG6z
SGVykpyfLV+DYSfTYdd83d0jGeJADXoKc0SuZ3CsAiBoa8ERFDEIsg799ZgYT6frfjA7RUnGBsL1
vBPYrLoK3TAKBggqhkjOPQQDAwNoADBlAjEA5zy+m61vFvP4s8kJTTZlLAEqd5TOeD9jb2b4WIcZ
usvIuBBlkmm26XAKD434joK0AjAub9Ly1MgsVb9ytqYuaM4FopYnNs5v7kf4jOOE+CNitiXwyv/x
ALYCYPkEASI621Q=
CERT


# --- 材料を作る -----------------------------------------------------------------------
openssl ecparam -name prime256v1 -genkey -noout -out "$WORK/key.pem" 2>/dev/null || exit 1

ISS="https://token.actions.githubusercontent.com"
WF="https://github.com/acme/widget/.github/workflows/release.yml"
REPO_URI="https://github.com/acme/widget"

# 使い方: mkcert <OIDC の発行元> <元のリポジトリの ID> <組み立ての設定の URI> <元のリポジトリの URI>
# 来歴の証明書と同じ OID の拡張を持つ証明書を作り、DER の base64 を1行で出す
mkcert() {
    openssl req -x509 -new -key "$WORK/key.pem" -subj "/CN=test" -days 1 -outform DER \
        -addext "1.3.6.1.4.1.57264.1.8=ASN1:UTF8String:$1" \
        -addext "1.3.6.1.4.1.57264.1.15=ASN1:UTF8String:$2" \
        -addext "1.3.6.1.4.1.57264.1.18=ASN1:UTF8String:$3" \
        -addext "1.3.6.1.4.1.57264.1.12=ASN1:UTF8String:$4" \
        -out "$WORK/c.der" 2>/dev/null || return 1
    base64 -w0 "$WORK/c.der"
}

# 使い方: att <名前> <版> <証明書の base64(空なら SLSA の来歴を付けない)> [v03]
# publish attestation はいつも付ける。v03 なら証明書を verificationMaterial.certificate に置く
att() {
    local key
    key=$(printf '%s@%s' "$1" "$2" | tr '/' '_')
    jq -n --arg cert "$3" --arg fmt "${4:-v02}" '{attestations: ([{
        predicateType: "https://github.com/npm/attestation/tree/main/specs/publish/v0.1",
        bundle: {mediaType: "application/vnd.dev.sigstore.bundle+json;version=0.2",
            verificationMaterial: {publicKey: {hint: "SHA256:jl3bwswu80PjjokCgh0o2w5c2U4LhQAE57gj9cz1kzA"},
                tlogEntries: []},
            dsseEnvelope: {payload: "e30=", payloadType: "application/vnd.in-toto+json", signatures: []}}}]
      + (if $cert == "" then [] else [{
        predicateType: "https://slsa.dev/provenance/v1",
        bundle: ({dsseEnvelope: {payload: "e30=", payloadType: "application/vnd.in-toto+json", signatures: []}}
          + if $fmt == "v03" then {mediaType: "application/vnd.dev.sigstore.bundle.v0.3+json",
                verificationMaterial: {certificate: {rawBytes: $cert}, tlogEntries: []}}
            else {mediaType: "application/vnd.dev.sigstore.bundle+json;version=0.2",
                verificationMaterial: {x509CertificateChain: {certificates: [{rawBytes: $cert}]},
                    tlogEntries: [], timestampVerificationData: {}}} end)}] end))}' \
        >"$STUB/att/$key"
}

# 使い方: pkg <名前> <版>。tgz と、dist.tarball と dist.integrity と registry の署名を持つ部品の文書を作る
pkg() {
    local base="${1##*/}" doc
    doc="$STUB/doc/${1//\//%2f}"
    printf 'contents of %s@%s\n' "$1" "$2" | gzip -c >"$STUB/tgz/${base}-$2.tgz"
    [ -f "$doc" ] || echo '{"versions":{}}' >"$doc"
    jq --arg v "$2" --arg t "${NPM}/$1/-/${base}-$2.tgz" \
        --arg i "sha512-$(openssl dgst -sha512 -binary "$STUB/tgz/${base}-$2.tgz" | base64 -w0)" \
        '.versions[$v] = {dist: {tarball: $t, integrity: $i,
            signatures: [{keyid: "SHA256:jl3bwswu80PjjokCgh0o2w5c2U4LhQAE57gj9cz1kzA", sig: "MEUCIQ=="}]}}' \
        "$doc" >"$doc.new" && mv "$doc.new" "$doc"
}

reset() {
    rm -rf "${STUB:?}"/att/* "$STUB"/doc/* "$STUB"/tgz/* "$STUB/gh.fail" "$STUB/gh-bundle.json"
    : >"$WORK/calls.log"
}

# 使い方: run <ecosystem> <名前> <前の版> <新しい版>。出力を $WORK/out.txt に、終了コードを $RC に入れる
run() {
    PATH="$WORK/bin:$PATH" STUB_DIR="$STUB" STUB_NPM="$NPM" STUB_CALLS="$WORK/calls.log" \
        NPM_REGISTRY_BASE="$NPM" \
        bash "$SCRIPT" "$@" >"$WORK/out.txt" 2>"$WORK/err.log"
    RC=$?
}

pass() { echo "PASS: $1"; }
fail() {
    echo "FAIL: $1 ($2)"
    FAILED=1
}

# 使い方: expect_result <説明> <結果>。1行目が result=<結果>、2行目が空でない detail= で、終了コードが 0
expect_result() {
    local first second
    first=$(sed -n 1p "$WORK/out.txt")
    second=$(sed -n 2p "$WORK/out.txt")
    if [ "$RC" -eq 0 ] && [ "$first" = "result=$2" ] && [ "${second#detail=}" != "$second" ] &&
        [ -n "${second#detail=}" ]; then
        pass "$1"
    else
        fail "$1" "終了コード ${RC} / 出力: $(head -c 500 "$WORK/out.txt") / 標準エラー: $(head -c 300 "$WORK/err.log")"
    fi
}

# 使い方: expect_calls <説明> <grep の式> <回数>。スタブの記録に当たる行の数を比べる
expect_calls() {
    local n
    n=$(grep -c -- "$2" "$WORK/calls.log")
    if [ "$n" -eq "$3" ]; then pass "$1"; else fail "$1" "「$2」が ${n} 回(期待は $3 回)"; fi
}

expect_rc() {
    if [ "$RC" -eq "$2" ]; then pass "$1"; else fail "$1" "expected exit $2, got $RC"; fi
}

RAN=0
want() {
    if [ -z "$CASE" ] || [ "$CASE" = "$1" ]; then
        RAN=$((RAN + 1))
        return 0
    fi
    return 1
}

# --- 場合 ------------------------------------------------------------------------

if want real_same; then
    reset
    att sigstore 3.0.0 "$(tr -d '\n' <"$WORK/real-3.0.0.b64")"
    att sigstore 3.1.0 "$(tr -d '\n' <"$WORK/real-3.1.0.b64")"
    pkg sigstore 3.1.0
    run npm sigstore 3.0.0 3.1.0
    expect_result "3つの欄が同じなら same になる" same
    expect_calls "3つの欄が同じなら same になる(新しい版の来歴を、前の版の元のリポジトリで sha512 として検証する)" \
        "^GH attestation verify .*/pkg.tgz --bundle .* --digest-alg sha512 --repo sigstore/sigstore-js$" 1
    if jq -e --slurpfile a "$STUB/att/sigstore@3.1.0" \
        '. == ($a[0].attestations[] | select(.predicateType == "https://slsa.dev/provenance/v1") | .bundle)' \
        "$STUB/gh-bundle.json" >/dev/null 2>&1; then
        pass "3つの欄が同じなら same になる(検証に渡す bundle は新しい版の SLSA の来歴)"
    else
        fail "3つの欄が同じなら same になる(検証に渡す bundle は新しい版の SLSA の来歴)" "$(head -c 300 "$STUB/gh-bundle.json")"
    fi
    expect_calls "3つの欄が同じなら same になる(来歴と文書の打ち切りは60秒)" \
        "^GET ${NPM}/-/npm/v1/attestations/sigstore@3\.[01]\.0 max-time=60$" 2
    expect_calls "3つの欄が同じなら same になる(tgz の打ち切りは300秒)" \
        "^GET ${NPM}/sigstore/-/sigstore-3\.1\.0\.tgz max-time=300$" 1
fi

if want different_repo_id; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1002 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "元のリポジトリの ID が違えば different になる" different
    expect_calls "元のリポジトリの ID が違えば different になる(検証も tgz の取得もしない)" '^GH \|\.tgz ' 0
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "https://github.com/acme/widget/.github/workflows/other.yml@refs/tags/v1.0.0" "$REPO_URI")"
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "組み立ての設定の URI の @ より前が違えば different になる" different
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "https://gitlab.com" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "OIDC の発行元が違えば different になる" different
fi

if want ref_only; then
    reset
    # スコープ付きの名前と、証明書を verificationMaterial.certificate に置く bundle の版 0.3
    att @acme/widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")" v03
    att @acme/widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")" v03
    pkg @acme/widget 1.1.0
    run npm @acme/widget 1.0.0 1.1.0
    expect_result "組み立ての設定の URI の @ より後ろだけが違えば same になる" same
    expect_calls "組み立ての設定の URI の @ より後ろだけが違えば same になる(スコープ付きの名前の文書は %2f で読む)" \
        "^GET ${NPM}/@acme%2fwidget max-time=60$" 1
    expect_calls "組み立ての設定の URI の @ より後ろだけが違えば same になる(--repo は前の版の元のリポジトリ)" \
        " --repo acme/widget$" 1
fi

if want no_new_signature; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "前の版に来歴があり新しい版に無ければ no-new-signature になる" no-new-signature
    expect_calls "前の版に来歴があり新しい版に無ければ no-new-signature になる(404 は再試行しない)" \
        "attestations/widget@1\.1\.0 " 1
fi

if want registry_only; then
    reset
    # 新しい版には、registry の署名(部品の文書の dist.signatures)と publish attestation だけがある
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 ""
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "registry の署名と publish attestation だけがある版は、署名が無いものとして扱う(新しい版)" no-new-signature
    reset
    att widget 1.0.0 ""
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.0.0
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "registry の署名と publish attestation だけがある版は、署名が無いものとして扱う(前の版)" no-prior-signature
fi

if want no_prior_signature; then
    reset
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "前の版に来歴が無ければ no-prior-signature になる" no-prior-signature
fi

if want gh_fail; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    : >"$STUB/gh.fail"
    run npm widget 1.0.0 1.1.0
    expect_result "gh attestation verify が失敗したら unknown になる" unknown
    expect_calls "gh attestation verify が失敗したら unknown になる(再試行は1回)" '^GH attestation verify ' 2
fi

if want att_fail; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    : >"$STUB/att/widget@1.1.0.fail"
    run npm widget 1.0.0 1.1.0
    expect_result "来歴の取得が失敗したら unknown になる(新しい版)" unknown
    expect_calls "来歴の取得が失敗したら unknown になる(再試行は1回)" "attestations/widget@1\.1\.0 " 2
    rm -f "$STUB/att/widget@1.1.0.fail"
    : >"$STUB/att/widget@1.0.0.fail"
    run npm widget 1.0.0 1.1.0
    expect_result "来歴の取得が失敗したら unknown になる(前の版)" unknown
    rm -f "$STUB/att/widget@1.0.0.fail"
    : >"$STUB/tgz/widget-1.1.0.tgz.fail"
    run npm widget 1.0.0 1.1.0
    expect_result "来歴の取得が失敗したら unknown になる(tgz)" unknown
fi

if want retry; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    : >"$STUB/att/widget@1.1.0.fail-once"
    : >"$STUB/doc/widget.fail-once"
    run npm widget 1.0.0 1.1.0
    expect_result "1回目の取得が失敗しても、再試行で取れれば判定する" same
fi

if want integrity_mismatch; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    printf 'tampered\n' | gzip -c >"$STUB/tgz/widget-1.1.0.tgz"
    run npm widget 1.0.0 1.1.0
    expect_result "tgz が dist.integrity と合わなければ unknown になる" unknown
    expect_calls "tgz が dist.integrity と合わなければ unknown になる(検証に進まない)" '^GH ' 0
fi

if want bad_cert; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "bm90IGEgY2VydGlmaWNhdGU="
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "来歴の証明書を読めなければ unknown になる" unknown
fi

if want bad_prev_cert; then
    reset
    att widget 1.0.0 "bm90IGEgY2VydGlmaWNhdGU="
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    run npm widget 1.0.0 1.1.0
    expect_result "前の版の来歴の証明書を読めなければ unknown になる" unknown
    expect_calls "前の版の来歴の証明書を読めなければ unknown になる(検証も tgz の取得もしない)" '^GH \|\.tgz ' 0
fi

if want doc_fail; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    : >"$STUB/doc/widget.fail"
    run npm widget 1.0.0 1.1.0
    expect_result "部品の文書を読めなければ unknown になる" unknown
    expect_calls "部品の文書を読めなければ unknown になる(再試行は1回)" "^GET ${NPM}/widget max-time=60$" 2
fi

if want no_tarball; then
    reset
    att widget 1.0.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.0.0" "$REPO_URI")"
    att widget 1.1.0 "$(mkcert "$ISS" 1001 "$WF@refs/tags/v1.1.0" "$REPO_URI")"
    pkg widget 1.1.0
    jq 'del(.versions["1.1.0"].dist.tarball)' "$STUB/doc/widget" >"$STUB/doc/widget.new" && mv "$STUB/doc/widget.new" "$STUB/doc/widget"
    run npm widget 1.0.0 1.1.0
    expect_result "部品の文書に tgz の URL が無ければ unknown になる" unknown
    pkg widget 1.1.0
    jq '.versions["1.1.0"].dist.integrity = "sha1-AAAA"' "$STUB/doc/widget" >"$STUB/doc/widget.new" && mv "$STUB/doc/widget.new" "$STUB/doc/widget"
    run npm widget 1.0.0 1.1.0
    expect_result "部品の文書に sha512 の dist.integrity が無ければ unknown になる" unknown
    expect_calls "部品の文書に tgz の URL か sha512 の dist.integrity が無ければ unknown になる(検証に進まない)" '^GH ' 0
fi

if want gomod_no_signature; then
    reset
    run gomod github.com/Example/Tool 1.1.0 1.2.0
    expect_result "gomod の部品は、署名の仕組みが無いので no-prior-signature になる" no-prior-signature
    if [ -s "$WORK/calls.log" ]; then
        fail "gomod の部品は、外部に問い合わせない" "$(head -c 300 "$WORK/calls.log")"
    else
        pass "gomod の部品は、外部に問い合わせない"
    fi
fi

if want bad_args; then
    reset
    run npm widget 1.0.0
    expect_rc "引数が4つでなければ終了コード 2 になる" 2
    run pypi widget 1.0.0 1.1.0
    expect_rc "知らない ecosystem なら終了コード 2 になる" 2
fi

if [ "$RAN" -eq 0 ]; then
    echo "FAIL: KP_TEST_CASE=${CASE} に当たる場合がありません"
    FAILED=1
fi

exit "$FAILED"
