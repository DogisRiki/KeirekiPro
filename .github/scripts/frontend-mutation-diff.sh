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
#   report
#     環境変数 FMD_LINES(変えた行の JSON)FMD_MUTATION(Stryker の mutation.json)FMD_OUT(書く先のフォルダ)
#     FMD_PR FMD_HEAD_SHA FMD_MEASURED_SHA と、ステップの結果 FMD_LINES_OUTCOME FMD_SETUP_OUTCOME
#     FMD_CONFIG_OUTCOME(success など)、Stryker の終了コード FMD_STRYKER_EXIT を読み、
#     $FMD_OUT/result.json と $FMD_OUT/summary.md(ジョブの要約に足す Markdown)を書く。mutation.json があれば $FMD_OUT/ に写す。
#     status は design.md の10の判断を上から順に当てはめて決める(measured / no-lines / failed)。
#     failed でも、書けたら終了コード0で終わる。合否はワークフローが status を見て決める。
#
# 終了コード: 0 = 書けた / 1 = 失敗(git の失敗、引用符で囲まれたパス、読めない入力) / 2 = 引数の誤り
#
# GitHub の API は呼ばない。渡されたコミットとファイルだけを読み書きする。
# =====================================================================
set -euo pipefail

# shellcheck source=.github/scripts/lib-frontend-mutation-diff.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib-frontend-mutation-diff.sh"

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
  frontend-mutation-diff.sh report(入力は環境変数 FMD_*)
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

cmd_report() {
    [ "$#" -eq 0 ] || usage
    local name
    for name in FMD_LINES FMD_MUTATION FMD_OUT FMD_PR FMD_HEAD_SHA FMD_MEASURED_SHA \
        FMD_LINES_OUTCOME FMD_SETUP_OUTCOME FMD_CONFIG_OUTCOME; do
        if [ -z "${!name:-}" ]; then
            echo "frontend-mutation-diff.sh: report には環境変数 $name が要ります" >&2
            exit 2
        fi
    done
    if [[ ! $FMD_PR =~ ^[1-9][0-9]*$ ]]; then
        echo "frontend-mutation-diff.sh: FMD_PR が PR の番号ではありません: $FMD_PR" >&2
        exit 2
    fi
    local status reason="" exit_code=${FMD_STRYKER_EXIT:-} mutation_ok=0
    mkdir -p "$FMD_OUT"
    if [ -f "$FMD_MUTATION" ]; then
        cp "$FMD_MUTATION" "$FMD_OUT/mutation.json"
        if jq -e '.files | type == "object"' "$FMD_MUTATION" >/dev/null 2>&1; then
            mutation_ok=1
        fi
    fi

    # status を、design.md の10の判断を上から順に当てはめて決める
    if [ "$FMD_LINES_OUTCOME" != success ]; then
        status=failed reason="変えた行を求めるステップが失敗した($FMD_LINES_OUTCOME)"
    elif ! jq -e 'type == "object"' "$FMD_LINES" >/dev/null 2>&1; then
        status=failed reason="変えた行の JSON を読めない"
    elif [ "$(jq 'length' "$FMD_LINES")" -eq 0 ]; then
        status=no-lines
    elif [ "$FMD_SETUP_OUTCOME" != success ]; then
        status=failed reason="準備のステップが失敗した($FMD_SETUP_OUTCOME)"
    elif [ "$FMD_CONFIG_OUTCOME" != success ]; then
        status=failed reason="設定を作るステップが失敗した($FMD_CONFIG_OUTCOME)"
    elif [ "$exit_code" = 124 ]; then
        status=failed reason="時間の上限(105分)に達した"
    elif [ "$exit_code" != 0 ]; then
        status=failed reason="Stryker がエラーで止まった(終了コード ${exit_code:-不明})"
    elif [ "$mutation_ok" -eq 0 ]; then
        status=failed reason="mutation.json が無いか読めない"
    else
        # 7〜9の判断。当たった判断の理由を1行で出す。どれにも当たらなければ何も出さない
        reason=$(jq -r --slurpfile lines "$FMD_LINES" '
            $lines[0] as $l
            | [.files | to_entries[] | .key as $f | .value.mutants[]? | . + {file: $f}] as $all
            | if any($all[]; .status == "Pending") then "測り終えていない変異(Pending)がある"
              else
                ([$all[] | select(.status != "Ignored" and ($l[.file] != null))
                  | select(.location.start.line as $s | .location.end.line as $e
                           | any($l[.file][]; .[0] <= $e and $s <= .[1]) | not)][0]) as $out
                | if $out != null then "変えた行に重ならない変異がある(frontend/\($out.file):\($out.location.start.line))"
                  else
                    ([.files | keys[] | select($l[.] == null)][0]) as $extra
                    | if $extra != null then "変えた行の一覧に無いファイルが mutation.json にある(frontend/\($extra))"
                      else empty end
                  end
              end
        ' "$FMD_MUTATION") || reason="mutation.json が無いか読めない"
        if [ -n "$reason" ]; then status=failed; else status=measured; fi
    fi

    # 数え方は週に1回の台帳(record-mutation-metrics.sh)と同じにする。
    # 生き残った変異は、ファイルの名前と行の順で最初の5000件だけを書き、コードは20行と3900文字で切る
    jq -n --slurpfile m <(if [ "$status" = measured ]; then cat "$FMD_MUTATION"; else echo '{"files":{}}'; fi) \
        --arg status "$status" --arg reason "$reason" --argjson pr "$FMD_PR" \
        --arg head_sha "$FMD_HEAD_SHA" --arg measured_sha "$FMD_MEASURED_SHA" '
        def cut_lines: split("\n") as $l
            | if ($l | length) > 20 then $l[:20] + ["(以下 \(($l | length) - 20) 行を省いた)"] | join("\n") else . end;
        def cut_chars: if length > 3900 then .[:3900] + "\n(以下 \(length - 3900) 文字を省いた)" else . end;
        def cut: cut_lines | cut_chars;
        # source から location の範囲(行と列は1始まり、start を含み end を含まない)を切り出す
        def slice($src; $loc):
            ($src | split("\n")) as $l
            | $loc.start.line as $sl | $loc.end.line as $el
            | if $sl == $el then $l[$sl - 1][$loc.start.column - 1:$loc.end.column - 1]
              else ([$l[$sl - 1][$loc.start.column - 1:]] + $l[$sl:$el - 1] + [$l[$el - 1][:$loc.end.column - 1]]) | join("\n")
              end;
        ($m[0].files // {}) as $files
        | [$files | to_entries[] | .key as $f | .value.source as $src | .value.mutants[]? | . + {file: $f, src: $src}] as $all
        | ([$all[] | select(.status == "Killed" or .status == "Timeout")] | length) as $det
        | ([$all[] | select(.status == "Survived" or .status == "NoCoverage")]
           | sort_by(.file, .location.start.line, .location.start.column, .id)) as $surv
        | {
            schema_version: 1,
            pr: $pr,
            head_sha: $head_sha,
            measured_sha: $measured_sha,
            status: $status
          }
        + (if $status == "failed" then {failure_reason: $reason} else {} end)
        + {
            counts: {
              measured: ($det + ($surv | length)),
              detected: $det,
              survived: ($surv | length),
              excluded: ([$all[] | select(.status == "CompileError" or .status == "RuntimeError")] | length),
              ignored: ([$all[] | select(.status == "Ignored")] | length)
            },
            survivors_omitted: ([($surv | length) - 5000, 0] | max),
            survivors: [$surv[:5000][] | {
              file,
              line: .location.start.line,
              end_line: .location.end.line,
              mutator: .mutatorName,
              status,
              original: (slice(.src // ""; .location) // "" | cut),
              replacement: ((.replacement // "") | cut)
            }]
          }
    ' >"$FMD_OUT/result.json" || {
        echo "frontend-mutation-diff.sh: result.json を書けません" >&2
        exit 1
    }

    fmd_write_summary "$FMD_OUT/result.json" "$FMD_OUT/summary.md" || {
        echo "frontend-mutation-diff.sh: summary.md を書けません" >&2
        exit 1
    }
}

# 要約の上限のバイト数。GitHub のジョブの要約は1つの手順で1024KiBまでなので、余裕を残す
FMD_SUMMARY_LIMIT=900000

# 使い方: fmd_write_summary <result.json> <summary.md>
# 見出し、状態の1文、数の表、生き残った変異の一覧の順に書く。上限を超えるときは、超える前の変異で一覧を切る
fmd_write_summary() {
    local result=$1 out=$2 status survivors omitted list written head_bytes tail_reserve=2000
    status=$(jq -r .status "$result") || return 1
    {
        echo "## Frontend Mutation Diff"
        echo
        case $status in
        measured)
            echo "PR の変えた行に重なる変異を測りました(測ったコミット: $(jq -r .measured_sha "$result"))。生き残った変異があっても、この検査は失敗にしません。"
            echo
            jq -r '.counts | "| 数えたもの | 数 |\n|---|---:|\n"
                + "| 測った変異 | \(.measured) |\n"
                + "| テストが気づいた変異 | \(.detected) |\n"
                + "| 生き残った変異 | \(.survived) |\n"
                + "| 測った数に入れない変異(CompileError と RuntimeError) | \(.excluded) |"' "$result"
            ;;
        no-lines)
            echo "測る行がありません。この PR は、変異テストの対象のファイル(frontend/src の .ts と .tsx。テストと生成したファイルを除く)の行を足しも書き換えもしていません。"
            ;;
        *)
            echo "測り終えられませんでした。理由: $(jq -r '.failure_reason // "不明"' "$result")"
            ;;
        esac
    } >"$out" || return 1
    [ "$status" = measured ] || return 0
    survivors=$(jq '.survivors | length' "$result") || return 1
    omitted=$(jq '.survivors_omitted' "$result") || return 1
    [ "$survivors" -gt 0 ] || return 0

    list=$(mktemp) || return 1
    fmd_survivor_markdown "$result" >"$list" || { rm -f "$list"; return 1; }
    head_bytes=$(wc -c <"$out")
    {
        echo
        echo "### 生き残った変異"
        echo
    } >>"$out"
    # 一覧を、変異の見出しの行で区切って、上限を超える前の変異までを書く。
    # フェンスの中の行は見出しとして数えない。フェンスは中身に続くバッククォートより長いので、中身の行がフェンスを閉じることはない
    written=$(LC_ALL=C awk -v limit=$((FMD_SUMMARY_LIMIT - head_bytes - tail_reserve)) -v out="$out" '
        function flush() {
            if (entry == "") return
            if (stop || used + length(entry) > limit) { stop = 1; return }
            printf "%s", entry >> out
            used += length(entry); count++
        }
        fence == "" && /^### [0-9]+\. / { flush(); entry = "" }
        { entry = entry $0 "\n" }
        /^```+$/ { if (fence == "") fence = $0; else if ($0 == fence) fence = "" }
        END { flush(); print count + 0 }
    ' "$list") || { rm -f "$list"; return 1; }
    rm -f "$list"
    {
        if [ "$written" -lt "$survivors" ]; then
            echo "要約の大きさの上限のため、一覧は $written 件目までです。残りの $((survivors - written)) 件は、成果物の result.json の survivors にあります。"
            echo
        fi
        if [ "$omitted" -gt 0 ]; then
            echo "result.json には、生き残った変異のうち $survivors 件だけを書きました。書かなかった $omitted 件は、成果物の mutation.json にあります。"
        fi
    } >>"$out"
}

main() {
    [ "$#" -ge 1 ] || usage
    local sub=$1
    shift
    case $sub in
    lines) cmd_lines "$@" ;;
    config) cmd_config "$@" ;;
    report) cmd_report "$@" ;;
    *) usage ;;
    esac
}

# テストは、このファイルを読み込んで FMD_MUTATE_GLOBS を読む。読み込んだときは main を動かさない
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
