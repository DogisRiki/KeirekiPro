# shellcheck shell=bash
# =====================================================================
# frontend の PR ごとの変異テストの検査が使う共通の関数
# (frontend-mutation-diff.sh と frontend-mutation-issue.sh から source して使う)
#
# 要約と Issue に同じ形の生き残った変異の一覧を書くため、一覧を作る処理をここだけに置く。
# このファイルの関数は、検査の状態(status)を決めず、Issue を作らない。
#
# 関数:
#   fmd_survivor_markdown <result.json>
#     result.json の survivors を、変異ごとの Markdown の一覧にして標準出力に書く。
#     見出し「### <番号>. frontend/<file>:<line>」、書き換えの種類、生き残り方、
#     書き換える前のコード、書き換えたあとのコードの順に書く。コードはフェンスで囲み、
#     フェンスのバッククォートの数は、中身に続けて現れるバッククォートの最も長い数より1つ多くし、
#     3つ以上にする。中身のバッククォートでフェンスが閉じないようにするためである。
#   fmd_validate_result <result.json> <pr> <head_sha>
#     result.json が決まり(design.md の「fmd_validate_result が確かめる決まり」の10の決まり)に
#     合うかを確かめる。合わないか読めないときは、理由を標準エラーに書いて1を返す。
#     Issue に載せる前に、成果物が想定の形であることを確かめるために使う。
#
# jq が要る。
# =====================================================================

fmd_survivor_markdown() {
    jq -r '
        # 中身に続けて現れるバッククォートの最も長い数より1つ多く、3つ以上のフェンス
        def fence: ([scan("`+") | length] | max // 0) as $n | "`" * ([3, $n + 1] | max);
        def block($code): ($code | fence) as $f | "\($f)\n\($code)\n\($f)";
        def how:
            if . == "Survived" then "テストがすべて通った"
            elif . == "NoCoverage" then "この行を通るテストが無い"
            else "不明(\(.))" end;
        (.survivors // []) | to_entries[] | (.key + 1) as $n | .value
        | "### \($n). frontend/\(.file):\(.line)\n\n"
          + "- 書き換えの種類: \(.mutator)\n"
          + "- 生き残り方: \(.status | how)\n\n"
          + "書き換える前のコード:\n\n\(block(.original))\n\n"
          + "書き換えたあとのコード:\n\n\(block(.replacement))\n"
    ' "$1"
}

fmd_validate_result() {
    local file=$1 pr=$2 head_sha=$3 problems
    # 決まりに外れた項目ごとに1行の理由を出す。何も出なければ通す。
    # jq の正規表現の ^ と $ は行の始めと終わりにも合うので、改行を挟んだ値を通さないよう、
    # 文字列の始めと終わりに合う \A と \z を使う。file と mutator は一覧の見出しと本文にそのまま書くためである
    if ! problems=$(jq -r -s --arg pr "$pr" --arg head_sha "$head_sha" '
        def count_ok: type == "number" and . == floor and . >= 0;
        def line_ok: type == "number" and . == floor and . >= 1;
        def text_ok: type == "string" and length <= 4000;
        # -s で読んだ値の配列。空のファイルと、値を2つ以上続けたファイルを通さない
        if length != 1 then "result.json が1つの JSON の値でない" else .[0] |
        if type != "object" then "result.json がオブジェクトでない" else
        (if .schema_version != 1 then "schema_version が1でない" else empty end),
        (if (.pr | type) != "number" or (.pr | tostring) != $pr then "pr が \($pr) でない" else empty end),
        (if .head_sha != $head_sha then "head_sha が \($head_sha) でない" else empty end),
        (if (.status | IN("measured", "no-lines", "failed")) | not then "status が measured no-lines failed のどれでもない" else empty end),
        (.counts as $c
         | if ($c | type) != "object"
              or ([$c.measured, $c.detected, $c.survived, $c.excluded, $c.ignored] | all(count_ok) | not)
           then "counts の値が0以上の整数でない"
           elif $c.measured != $c.detected + $c.survived then "counts の measured が detected と survived の和でない"
           else empty end),
        (if (.survivors_omitted | count_ok | not) then "survivors_omitted が0以上の整数でない"
         elif (.survivors | type) != "array" then "survivors が配列でない"
         elif (.survivors | length) > 5000 then "survivors が5000件を超える"
         elif (.counts | type) != "object" or (.survivors | length) + .survivors_omitted != .counts.survived
           then "survivors の数と survivors_omitted の和が counts の survived と同じでない"
         else empty end),
        (if (.survivors | type) == "array" then
            .survivors | to_entries[] | (.key + 1) as $n | .value
            | if type != "object" then "survivors の \($n) 件目がオブジェクトでない" else
              (if (.file | type) != "string" or (.file | test("\\Asrc/[A-Za-z0-9._@()/\\[\\]+-]+\\.tsx?\\z") | not)
                 then "survivors の \($n) 件目の file の形が違う" else empty end),
              (if (.line | line_ok | not) or (.end_line | line_ok | not) or .line > .end_line
                 then "survivors の \($n) 件目の line と end_line が1以上の整数で line <= end_line でない" else empty end),
              (if (.mutator | type) != "string" or (.mutator | test("\\A[A-Za-z]{1,64}\\z") | not)
                 then "survivors の \($n) 件目の mutator の形が違う" else empty end),
              (if (.status | IN("Survived", "NoCoverage")) | not
                 then "survivors の \($n) 件目の status が Survived と NoCoverage のどちらでもない" else empty end),
              (if (.original | text_ok | not) or (.replacement | text_ok | not)
                 then "survivors の \($n) 件目の original か replacement が4000文字以下の文字列でない" else empty end)
              end
         else empty end)
        end
        end
    ' "$file" 2>&1); then
        echo "fmd_validate_result: result.json を読めません($file): $problems" >&2
        return 1
    fi
    if [[ -n $problems ]]; then
        printf 'fmd_validate_result: result.json が決まりに合いません(%s)\n%s\n' "$file" "$problems" >&2
        return 1
    fi
    return 0
}
