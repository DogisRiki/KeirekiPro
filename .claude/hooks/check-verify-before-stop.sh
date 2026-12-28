#!/bin/bash
# =====================================================================
# Stop hook: 品質ゲート未実行の注意喚起
#
# 未コミットの変更がある領域(frontend/backend/terraform)について、
# いまの中身が品質ゲートのコマンドのすべてに通っていなければ、
# 停止をブロックして注意喚起する(exit 2)。
# 未コミットの変更が無い領域でも、検査を始めたときからコミットが変わらないまま中身だけが変わっていれば、
# 同じようにブロックする(検査のあとに、ただ1つの変更だった新しいファイルを消したときなど)。
# 検査のあとにコミットか取り込みをして、未コミットの変更が無い領域は、調べない。
# 領域の場所と、通すコマンドと、中身の比べ方は、
# .claude/scripts/parallel/lib.sh の「品質チェックが通った記録」の関数が決める。
# 変更は git status --untracked-files=all --no-renames で見つける
# (git が追っていない新しいファイルも見つけるため。また、別の領域へ移したファイルを、
# 移す前の領域で消えたファイルとしても見つけるため)。
# 作業フォルダは入力の cwd の git の最上位(git -C <cwd> rev-parse --show-toplevel)で決め、
# cwd が無いとき、または cwd から決まらない(git のリポジトリの外、無いディレクトリ)ときは、
# CLAUDE_PROJECT_DIR の git の最上位を使う。CLAUDE_PROJECT_DIR はセッションを始めた場所のまま
# 変わらないので、worktree で作業するセッションはそれぞれの作業フォルダの変更と記録を見る。
# その作業フォルダの会話から開いた外の作業フォルダ(gate-work.sh が作る worktree。work-folder.sh で決める)があるときは、
# 外の作業フォルダの変更と記録も、同じ決まりで調べる。
# 品質ゲートが通った記録(その作業フォルダの .claude/.state/gate-run-<領域>-<コマンド>.txt)は
# .claude/scripts/parallel/run-check.sh だけが書く。
# Claude が品質チェックをバックグラウンドで動かしている間は、記録が無くても通す。品質チェックが終わると
# Claude Code が Claude を呼び戻し、次に返答を終えるときにこのフックが記録を調べ直すので、見逃すものは増えない。
# 品質チェックは順に1つずつ動かす決まりなので、どの領域の品質チェックが動いていても、すべての領域を通す。
# 動いているかは入力の background_tasks で決め、この欄が無ければ動いていないものとして扱う。
# このほかに通すのは、cwd からも CLAUDE_PROJECT_DIR からも作業フォルダが決まらないときだけである。
# 無限ループ防止のため stop_hook_active のときは常に通す。
# 前提: bash と perl(JSON::PP)。jqには依存しない。
# Windowsでは Git for Windows(Git Bash同梱)がこれらを提供する。macOS/Linuxは標準。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

# shellcheck source=.claude/hooks/hook-json.sh
. "$(dirname "$0")/hook-json.sh"
# shellcheck source=.claude/hooks/work-folder.sh
. "$(dirname "$0")/work-folder.sh"
# shellcheck source=.claude/scripts/parallel/lib.sh
. "$(dirname "$0")/../scripts/parallel/lib.sh"

# Stop hookからの継続中は再ブロックしない(無限ループ防止)
stop_active=$(extract_bool stop_hook_active)
case "$stop_active" in
    true | 1) exit 0 ;;
esac

# Claude が run-check.sh をバックグラウンドで動かしているか。
# run-check.sh を bash か gate-work.sh run に渡す形だけを数える。変数に入れた場所や gate-work.sh も数える。
# ファイルを読むだけのコマンドと、名前の似たスクリプト(test-run-check.sh)を、品質チェックと取り違えないためである。
# 引用符の中は、変数への代入か bash -c の引数のときだけコマンドとして読む。検索の文字列などを数えないためで、
# そのほかの引用符の中は空白を _ に置き換え、bash とファイルの場所が並んだ形に見えないようにする
check_running() {
    printf '%s' "$hook_json_payload" | perl -MJSON::PP -e '
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        my $tasks = ref $d eq "HASH" ? $d->{background_tasks} : undef;
        exit 1 unless ref $tasks eq "ARRAY";
        my $check = qr{(?:[^\s;&|]*/)?run-check\.sh(?![^\s;&|)])};
        for my $t (@$tasks) {
            next unless ref $t eq "HASH" && ($t->{type} // "") eq "shell" && ($t->{status} // "") eq "running";
            my $c = $t->{command} // "";
            $c =~ s{((?:\A|[\s;&|(])\w+=|\bbash\s+-\w*c\s+|)("(?:[^"\\]|\\.)*"|\x27[^\x27]*\x27)}{
                my ($before, $inside) = ($1, substr($2, 1, -1));
                $inside =~ s/\s/_/g if $before eq "";
                "$before$inside";
            }gse;
            exit 0 if $c =~ m{(?:\bbash|(?:\bgate-work\.sh|\$\{?\w+\}?)\s+run)\s+$check};
            exit 0 if $c =~ m{(?:\A|[\s;&|(])(\w+)=$check.*\bbash\s+\$\{?\1\b}s;
        }
        exit 1;
    ' 2>/dev/null
}

check_running && exit 0

# 与えたディレクトリの git の最上位を出す。決まらなければ終了コード1
toplevel_of() {
    local dir="${1//\\//}" top
    [ -n "$dir" ] && [ -d "$dir" ] || return 1
    top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || return 1
    top=${top//\\//}
    [ -n "$top" ] || return 1
    printf '%s' "$top"
}

# 作業フォルダ: 入力の cwd の git の最上位。cwd が無いときと、cwd から決まらないとき
# (Claude が作業フォルダの外へ cd したままなど)は、CLAUDE_PROJECT_DIR の git の最上位を使う
project_dir=$(toplevel_of "$(extract_bool cwd)") \
    || project_dir=$(toplevel_of "${CLAUDE_PROJECT_DIR:-}") \
    || exit 0

# 作業フォルダの、品質ゲートを済ませていない変更のある領域を「, 」で区切って出す。無ければ何も出さない
pending_areas_of() { # <作業フォルダ>
    local area changes pending=""
    local -a paths
    for area in frontend backend terraform; do
        IFS=' ' read -r -a paths <<<"$(kp_area_paths "$area")"
        # 変更を調べられないときは、変更があるものとして記録を確かめる
        changes=$(git -C "$1" status --porcelain --untracked-files=all --no-renames -- "${paths[@]}" 2>/dev/null) || changes=unknown
        if [ -n "$changes" ]; then
            kp_area_verified "$1" "$area" && continue
        else
            kp_area_moved_since_check "$1" "$area" || continue
        fi
        pending+="${pending:+, }$area"
    done
    printf '%s' "$pending"
}

areas=$(pending_areas_of "$project_dir")
outside=$(kp_gate_work_folder "$project_dir")
outside_areas=""
[ -z "$outside" ] || outside_areas=$(pending_areas_of "$outside")

if [ -n "$areas$outside_areas" ]; then
    {
        [ -z "$areas" ] || echo "品質ゲート未実行の変更があります: $areas"
        if [ -n "$outside_areas" ]; then
            echo "外の作業フォルダ $outside に、品質ゲート未実行の変更があります: $outside_areas"
            echo "外の作業フォルダの検査は、bash .claude/scripts/gate-work/gate-work.sh run .claude/scripts/parallel/run-check.sh <領域> <コマンド> の形で動かしてください。"
        fi
        echo "検査の途中か検査のあとにファイルが変わった領域も、未実行になります。"
        echo "完了報告の前に、該当領域の verify(/verify-all)を実行してください。実行不要な理由がある場合はその旨を報告に含めてください。"
        echo "所有者に問いを出して答えを待っているときは、問いを全文で書き直さず、この返事の最後に、答えを待っている問いが何についての問いかを1行で書いてください。「お返事をお待ちしています」のように答えを促すだけの文で済ませないでください。"
    } >&2
    exit 2
fi

exit 0
