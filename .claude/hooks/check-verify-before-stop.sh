#!/bin/bash
# =====================================================================
# Stop hook: 品質ゲート未実行の注意喚起
#
# 未コミットの変更がある領域(frontend/backend/terraform)について、
# 最終変更(epoch秒)より後に品質ゲートの完了コマンドが実行されて
# いなければ停止をブロックして注意喚起する(exit 2)。
# backend の領域には、backend/ の下のファイルと、開発と本番のイメージの Dockerfile がある
# docker/backend/ の下のファイルを当てる。
# ファイル一覧は git status --porcelain -z --untracked-files=all で取得する
# (日本語ファイル名が引用符でエスケープされ、更新時刻の比較が
# スキップされる問題を避けるため。また、git が追っていない新しいフォルダを
# フォルダの名前1つにまとめず、中のファイルごとに見分けるため)。
# 作業フォルダは入力の cwd の git の最上位(git -C <cwd> rev-parse --show-toplevel)で決め、
# cwd が無いとき、または cwd から決まらない(git のリポジトリの外、無いディレクトリ)ときは、
# CLAUDE_PROJECT_DIR の git の最上位を使う。CLAUDE_PROJECT_DIR はセッションを始めた場所のまま
# 変わらないので、worktree で作業するセッションはそれぞれの作業フォルダの変更と記録を見る。
# その作業フォルダの会話から開いた外の作業フォルダ(gate-work.sh が作る worktree。work-folder.sh で決める)があるときは、
# 外の作業フォルダの変更と記録も、同じ決まりで調べる。
# 品質ゲートが通った記録(その作業フォルダの .claude/.state/gate-run-<領域>.txt)は
# .claude/scripts/parallel/run-check.sh だけが書く。
# cwd からも CLAUDE_PROJECT_DIR からも作業フォルダが決まらないときだけ通す。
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

# Stop hookからの継続中は再ブロックしない(無限ループ防止)
stop_active=$(extract_bool stop_hook_active)
case "$stop_active" in
    true | 1) exit 0 ;;
esac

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

# ファイルの更新時刻(epoch秒)を出す。取れなければ何も出さない
file_mtime() {
    local f="$1" mtime
    [ -e "$f" ] || return 0
    # 更新時刻の取得。GNU coreutils は -c %Y、BSD(macOS)は -f %m。
    # 取れなかったファイルを黙って飛ばすと、品質ゲート未実行の検知が
    # 無言で通るため、両方を試す。
    # GNUの -f は --file-system の意味になり数字以外を返すため、
    # epoch秒として使える値かを必ず確かめる
    mtime=$(stat -c %Y "$f" 2>/dev/null)
    case "$mtime" in
        '' | *[!0-9]*) mtime=$(stat -f %m "$f" 2>/dev/null) ;;
    esac
    case "$mtime" in
        '' | *[!0-9]*) return 0 ;;
    esac
    printf '%s' "$mtime"
}

# 作業フォルダの、品質ゲートを済ませていない変更のある領域を「, 」で区切って出す。無ければ何も出さない。
# 今の場所を作業フォルダに移すので、$(...) の中で呼ぶ
pending_areas_of() { # <作業フォルダ>
    local changed_paths skip_next entry status path v p hit mtime latest_var touched_var area pending stamp_file gate_run_at
    cd "$1" || return 0

    # NUL区切りで変更ファイル一覧を取得する(リネームは新パスの直後に旧パスが続くため読み飛ばす)
    changed_paths=()
    skip_next=0
    while IFS= read -r -d '' entry; do
        if [ "$skip_next" = 1 ]; then
            skip_next=0
            continue
        fi
        status=${entry:0:2}
        path=${entry:3}
        case "$status" in
            R* | C*) skip_next=1 ;;
        esac
        [ -n "$path" ] && changed_paths+=("$path")
    done < <(git status --porcelain -z --untracked-files=all 2>/dev/null)

    [ "${#changed_paths[@]}" -eq 0 ] && return 0

    # 領域ごとに、変わったファイルがあるか(touched_*)と、いちばん新しい更新時刻(latest_*)を求める。
    # 変数は名前を組み立てて読み書きするので、初めの値も printf -v で入れる
    for v in frontend backend terraform; do
        printf -v "touched_$v" 0
        printf -v "latest_$v" 0
    done
    for p in "${changed_paths[@]}"; do
        hit=""
        case "$p" in
            frontend/*) hit="$hit frontend" ;;
            backend/* | docker/backend/*) hit="$hit backend" ;;
            terraform/*) hit="$hit terraform" ;;
        esac
        [ -n "$hit" ] || continue
        mtime=$(file_mtime "$p")
        for v in $hit; do
            printf -v "touched_$v" 1
            [ -n "$mtime" ] || continue
            latest_var="latest_$v"
            if [ "$mtime" -gt "${!latest_var}" ]; then
                printf -v "latest_$v" '%s' "$mtime"
            fi
        done
    done

    pending=""
    for area in frontend backend terraform; do
        touched_var="touched_$area"
        latest_var="latest_$area"
        [ "${!touched_var}" = 1 ] || continue

        stamp_file=".claude/.state/gate-run-$area.txt"
        if [ ! -f "$stamp_file" ]; then
            pending="$pending $area"
            continue
        fi

        gate_run_at=$(cat "$stamp_file" 2>/dev/null)
        case "$gate_run_at" in
            '' | *[!0-9]*)
                # epoch秒として読めない(旧形式・破損)場合はスタンプ無し扱い
                pending="$pending $area"
                continue
                ;;
        esac

        if [ "${!latest_var}" -gt "$gate_run_at" ]; then
            pending="$pending $area"
        fi
    done
    printf '%s' "${pending# }" | sed 's/ /, /g'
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
        echo "完了報告の前に、該当領域の verify(/verify-all)を実行してください。実行不要な理由がある場合はその旨を報告に含めてください。"
        echo "所有者に問いを出して答えを待っているときは、問いを全文で書き直さず、この返事の最後に、答えを待っている問いが何についての問いかを1行で書いてください。「お返事をお待ちしています」のように答えを促すだけの文で済ませないでください。"
    } >&2
    exit 2
fi

exit 0
