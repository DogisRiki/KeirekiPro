#!/usr/bin/env bash
# =====================================================================
# frontend の PR ごとの変異テストの検査のスクリプト(frontend-mutation-diff.yaml から実行)
#
# サブコマンド:
#   lines <base> <head> <out>
#     <base> から <head> までに frontend/src で変えた行の範囲を、JSON で <out> に書く。
#     形は {"src/a.ts":[[3,5],[10,10]]}。キーは frontend/ からの相対のパスで、
#     範囲は昇順に並べ、隣り合う範囲と重なる範囲をまとめる。変えた行が無ければ {} を書く。
#     足した行と書き換えた行を集め、消しただけの行は集めない。-M を付けるので、
#     名前だけを変えたファイルの行は入らない。
#     対象は frontend/stryker.config.json の mutate と同じファイル(下の FMD_MUTATE_GLOBS)。
#   config <base-config> <changed-lines> <ignorer> <out>
#     <base-config>(frontend/stryker.config.json)を写し、mutate plugins ignorers reporters の
#     4つだけを差し替えた検査の設定を <out> に書く。mutate は変えた行のファイルの一覧に元の除外を足したもの、
#     plugins は元の一覧に <ignorer> の絶対パスを足したもの。incremental は書かない。
#
# 終了コード: 0 = 書けた / 1 = 失敗(git の失敗、引用符で囲まれたパス、読めない入力) / 2 = 引数の誤り
#
# GitHub の API は呼ばない。渡されたコミットとファイルだけを読み書きする。
# =====================================================================
set -euo pipefail

# frontend/stryker.config.json の mutate の文字列をそのまま並べた配列と、それぞれに当たる正規表現。
# ! で始まる文字列は除外で、ほかは対象である。パスは frontend/ からの相対で比べる。
# mutate を変えたときは、この2つの配列を合わせる。食い違いは test-frontend-mutation-diff.sh が見つける
FMD_MUTATE_GLOBS=(
    'src/**/*.{ts,tsx}'
    '!src/**/*.test.{ts,tsx}'
    '!src/**/__tests__/**'
    '!src/test/**'
    '!src/lib/api/generated/**'
)
FMD_MUTATE_REGEXES=(
    '^src/.+\.tsx?$'
    '^src/(.+/)?[^/]+\.test\.tsx?$'
    '^src/(.+/)?__tests__/'
    '^src/test/'
    '^src/lib/api/generated/'
)

usage() {
    cat >&2 <<'EOF'
使い方:
  frontend-mutation-diff.sh lines <base> <head> <out>
  frontend-mutation-diff.sh config <base-config> <changed-lines> <ignorer> <out>
EOF
    exit 2
}

# 使い方: fmd_is_target <frontend からの相対パス>
# 変異テストの対象のファイルなら 0 を返す
fmd_is_target() {
    local path=$1 i included=1
    for i in "${!FMD_MUTATE_GLOBS[@]}"; do
        if [[ $path =~ ${FMD_MUTATE_REGEXES[$i]} ]]; then
            case ${FMD_MUTATE_GLOBS[$i]} in
            '!'*) return 1 ;;
            *) included=0 ;;
            esac
        fi
    done
    return "$included"
}

cmd_lines() {
    [ "$#" -eq 3 ] || usage
    local base=$1 head=$2 out=$3 tmp
    FMD_TMP=$(mktemp -d)
    trap 'rm -rf "$FMD_TMP"' EXIT
    tmp=$FMD_TMP

    if ! git -c core.quotePath=false diff --no-color --no-ext-diff -M -U0 "$base" "$head" -- frontend/src >"$tmp/diff"; then
        echo "frontend-mutation-diff.sh: git diff が失敗しました($base $head)" >&2
        exit 1
    fi

    # hunk の見出しの数で、hunk の中の行を数えながら読む。中身の行が「+++ 」で始まっても見出しと取り違えない
    local line file="" old=0 new=0 start rel
    : >"$tmp/ranges"
    while IFS= read -r line || [ -n "$line" ]; do
        if ((old > 0 || new > 0)); then
            case $line in
            -*) old=$((old - 1)) ;;
            +*) new=$((new - 1)) ;;
            \\*) ;;
            *)
                echo "frontend-mutation-diff.sh: hunk の行を読めません: $line" >&2
                exit 1
                ;;
            esac
            continue
        fi
        case $line in
        'diff --git '*)
            file=""
            if [[ $line == *'"'* ]]; then
                echo "frontend-mutation-diff.sh: git が引用符で囲んだパスがあります。引用符、バックスラッシュ、制御文字を含むファイルの名前は扱えません: $line" >&2
                exit 1
            fi
            ;;
        '+++ /dev/null') file="" ;;
        '+++ b/'*)
            # 空白を含むパスでは、git は行の末尾にタブを1つ付ける。タブを含むパスは引用符で囲まれるので、
            # 末尾のタブを1つ外しても名前を取り違えない
            file=${line#'+++ b/'}
            file=${file%$'\t'}
            ;;
        '@@ '*)
            if [[ ! $line =~ ^@@\ -[0-9]+(,([0-9]+))?\ \+([0-9]+)(,([0-9]+))?\ @@ ]]; then
                echo "frontend-mutation-diff.sh: hunk の見出しを読めません: $line" >&2
                exit 1
            fi
            old=${BASH_REMATCH[2]:-1}
            start=${BASH_REMATCH[3]}
            new=${BASH_REMATCH[5]:-1}
            if ((new > 0)) && [ -n "$file" ]; then
                rel=${file#frontend/}
                if fmd_is_target "$rel"; then
                    printf '%s\t%d\t%d\n' "$rel" "$start" "$((start + new - 1))" >>"$tmp/ranges"
                fi
            fi
            ;;
        esac
    done <"$tmp/diff"
    if ((old > 0 || new > 0)); then
        echo "frontend-mutation-diff.sh: git diff の出力が hunk の途中で終わりました" >&2
        exit 1
    fi

    mkdir -p "$(dirname "$out")"
    jq -R -n '
        [inputs | split("\t") | {file: .[0], s: (.[1] | tonumber), e: (.[2] | tonumber)}]
        | group_by(.file)
        | map({
            key: .[0].file,
            value: (sort_by(.s) | reduce .[] as $r ([];
                if length > 0 and $r.s <= (.[-1][1] + 1)
                then .[-1][1] = ([.[-1][1], $r.e] | max)
                else . + [[$r.s, $r.e]]
                end))
          })
        | from_entries
    ' "$tmp/ranges" >"$out"
}

cmd_config() {
    [ "$#" -eq 4 ] || usage
    local base=$1 lines=$2 ignorer=$3 out=$4 ignorer_abs
    if [ ! -f "$ignorer" ]; then
        echo "frontend-mutation-diff.sh: Ignorer のファイルがありません: $ignorer" >&2
        exit 1
    fi
    ignorer_abs="$(cd "$(dirname "$ignorer")" && pwd)/$(basename "$ignorer")"
    mkdir -p "$(dirname "$out")"
    # mutate: 変えた行のファイルの一覧に、元の mutate の ! で始まる除外を足す
    # plugins: 元の一覧に Ignorer の絶対パスを足す。ignorers と reporters は決めた値にする。
    # ほかの値は元のまま写す。incremental は書かない(前回の結果を使わずに、変えた行を毎回測る)
    jq --slurpfile lines "$lines" --arg ignorer "$ignorer_abs" '
        .mutate = (($lines[0] | keys) + [.mutate[] | select(startswith("!"))])
        | .plugins = ((.plugins // []) + [$ignorer])
        | .ignorers = ["kp-changed-lines"]
        | .reporters = ["clear-text", "json"]
        | del(.incremental)
    ' "$base" >"$out" || {
        echo "frontend-mutation-diff.sh: 設定を作れません。元の設定か変えた行の JSON を読めません($base $lines)" >&2
        exit 1
    }
}

main() {
    [ "$#" -ge 1 ] || usage
    local sub=$1
    shift
    case $sub in
    lines) cmd_lines "$@" ;;
    config) cmd_config "$@" ;;
    *) usage ;;
    esac
}

# テストは、このファイルを読み込んで FMD_MUTATE_GLOBS を読む。読み込んだときは main を動かさない
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
