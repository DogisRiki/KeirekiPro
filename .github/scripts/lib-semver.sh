# shellcheck shell=bash
# =====================================================================
# バージョンを SemVer 2.0.0 の優先順位(https://semver.org/spec/v2.0.0.html の 11)で比べる関数。source して使う。
# sort -V は 1.0.0-beta.2 を 1.0.0 より大きいと並べるので、プレリリース版が混ざる比較には使えない。
#
#   semver_cmp <A> <B>
#     A が B より小さければ -1、同じなら 0、大きければ 1 を標準出力に書く。
#     どちらかが下の「読める形」でなければ、何も書かずに 2 を返す。
#   semver_max
#     標準入力の1行に1つのバージョンのうち、最も大きいものを書く。読める形でない行は読み飛ばす。
#     読める形の行が無ければ、何も書かない。
#
# 読める形:
#   先頭の v は無視する。+ より後ろ(ビルドの情報)は比べない。
#   数の部分は . で区切った1つ以上の数で、先頭の桁から順に数として比べる。桁の数が違い、共通の桁がすべて同じなら、
#   桁の少ないほうを小さいとする(7 < 7.0 < 7.0.0)。SemVer が決めていない形なので、sort -V と同じ並びにして、
#   プレリリース版でないバージョンの順を sort -V から変えない。
#   数の部分の後ろに文字が続けば、先頭の - を1つ除いた残りをプレリリースの部分とする。- の無い 2.0.0beta も
#   プレリリース版として読むのは、GitHub の勧告の範囲が、数の後ろの文字をプレリリースとして扱うためである
#   (https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/best-practices-for-writing-repository-security-advisories の Version syntax)。
#
# テスト: .github/scripts/tests/test-lib-semver.sh
# =====================================================================

# 使い方: _semver_split <バージョン>
# 数の部分を _semver_core に、プレリリースの部分(無ければ空)を _semver_pre に入れる。読める形でなければ 1 を返す
_semver_split() {
    local LC_ALL=C v="${1#[vV]}" rest
    v="${v%%+*}"
    _semver_core="${v%%[!0-9.]*}"
    rest="${v#"$_semver_core"}"
    _semver_pre="${rest#-}"
    [[ "$_semver_core" =~ ^[0-9]+(\.[0-9]+)*$ ]] || return 1
    [ -z "$rest" ] || [[ "$_semver_pre" =~ ^[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*$ ]]
}

# 使い方: _semver_num <数字だけの文字列> <数字だけの文字列>
# 数として比べた結果(-1・0・1)を _semver_r に入れる。Go の擬似バージョンの日時のように桁の多い数でも
# 桁あふれしないように、先頭の 0 を除いてから、桁の数と文字の順で比べる
_semver_num() {
    local LC_ALL=C x="${1#"${1%%[!0]*}"}" y="${2#"${2%%[!0]*}"}"
    if [ "${#x}" -lt "${#y}" ]; then _semver_r=-1
    elif [ "${#x}" -gt "${#y}" ]; then _semver_r=1
    elif [[ "$x" < "$y" ]]; then _semver_r=-1
    elif [[ "$x" > "$y" ]]; then _semver_r=1
    else _semver_r=0; fi
}

semver_cmp() {
    # 英字の識別子を ASCII の順で比べるために、ロケールを C にする(SemVer の 11.4.2)
    local LC_ALL=C ap bp i x y
    local -a a b
    _semver_split "$1" || return 2
    IFS=. read -ra a <<<"$_semver_core"
    ap="$_semver_pre"
    _semver_split "$2" || return 2
    IFS=. read -ra b <<<"$_semver_core"
    bp="$_semver_pre"
    for ((i = 0; i < ${#a[@]} && i < ${#b[@]}; i++)); do
        _semver_num "${a[i]}" "${b[i]}"
        [ "$_semver_r" -eq 0 ] || { printf '%s\n' "$_semver_r"; return 0; }
    done
    if [ "${#a[@]}" -ne "${#b[@]}" ]; then
        if [ "${#a[@]}" -lt "${#b[@]}" ]; then echo -1; else echo 1; fi
        return 0
    fi
    # 数の部分が同じなら、プレリリースの部分を持つほうが小さい
    if [ -z "$ap" ] || [ -z "$bp" ]; then
        if [ -n "$ap" ]; then echo -1; elif [ -n "$bp" ]; then echo 1; else echo 0; fi
        return 0
    fi
    IFS=. read -ra a <<<"$ap"
    IFS=. read -ra b <<<"$bp"
    for ((i = 0; i < ${#a[@]} && i < ${#b[@]}; i++)); do
        x="${a[i]}" y="${b[i]}"
        # 数字だけの識別子は数として比べ、英字を含む識別子より小さい
        if [[ "$x" =~ ^[0-9]+$ ]]; then
            if [[ "$y" =~ ^[0-9]+$ ]]; then _semver_num "$x" "$y"; else _semver_r=-1; fi
        elif [[ "$y" =~ ^[0-9]+$ ]]; then _semver_r=1
        elif [[ "$x" < "$y" ]]; then _semver_r=-1
        elif [[ "$x" > "$y" ]]; then _semver_r=1
        else _semver_r=0; fi
        [ "$_semver_r" -eq 0 ] || { printf '%s\n' "$_semver_r"; return 0; }
    done
    # ここまでの識別子が同じなら、識別子の少ないほうが小さい
    if [ "${#a[@]}" -lt "${#b[@]}" ]; then echo -1
    elif [ "${#a[@]}" -gt "${#b[@]}" ]; then echo 1
    else echo 0; fi
}

semver_max() {
    local line best="" r
    while IFS= read -r line; do
        _semver_split "$line" || continue
        if [ -z "$best" ]; then best="$line"; continue; fi
        r=$(semver_cmp "$line" "$best") || continue
        [ "$r" -le 0 ] || best="$line"
    done
    [ -z "$best" ] || printf '%s\n' "$best"
}
