#!/bin/bash
# =====================================================================
# Stop hook: /ship-it の見届けを、終えてはいけない状態で終えないようにする
#
# いまのブランチのPRが、/ship-it の手順7で見届けを続ける状態にあるときに、停止をブロックする(exit 2)。
# 止める状態は次の5つ。どれも .claude/skills/ship-it/SKILL.md の手順7の判定で「見届けを続ける」側に当たる。
#   - PRが開いていて、main と衝突している(mergeStateStatus が DIRTY)
#   - PRが開いていて、必須の検査に結果が出ていないもの(bucket が pending)がある
#   - PRが開いていて、必須の検査がすべて通り、自動マージの予約があり、承認待ち(REVIEW_REQUIRED)でない
#     (マージの途中か、main の取り込みが要る)
#   - PRが開いていて、所有者の承認を待っているのに、承認を待つスクリプト(.claude/scripts/ship/wait-approval.sh)が
#     動いていない。承認を待っているとは、承認待ち(REVIEW_REQUIRED)か、承認待ちのゲートの検査
#     (.github/audit/required-checks.json の approval_gated が true の検査)が赤で、ほかの必須の検査に赤が無いことをいう。
#     スクリプトが動いているかは、スクリプトが読み直しのたびに書く .claude/.state/ship-watch/approval-wait-<PR番号> の
#     時刻が5分以内かで見分ける
#   - PRがマージされ、本文の行頭の Closes #<N> の Issue の集計がまだ出ていない
# 承認待ちのゲートのほかの赤の検査・提案の答え待ちなど、手順7が見届けを終えてよいとする状態では止めない。
# 検査の結果を待つスクリプト(.claude/scripts/ship/wait-checks.sh)が動いているときは、どの状態でも止めない。
# スクリプトは、結果がそろったとき、検査が一覧に出ないままのとき、PRがマージされたときに終わって Claude を呼び戻すので、
# 返答を終えても見届けは途切れない。スクリプトが動いているかは、スクリプトが読み直しのたびに書く
# .claude/.state/ship-watch/checks-wait-<PR番号> の時刻が5分以内かで見分ける。
#
# 同じ状態では1回だけ止める。開いているPRの状態は prompt_id・PRの番号・head・止めた理由の組で、
# マージ後の集計は session_id・PRの番号の組で見分け、止めた組を .claude/.state/ship-watch/blocked.txt に残す。
# 所有者がチャットで見届けをやめるよう書いたときに、2回目の停止で止まれるようにするためである。
# マージ後の集計を session_id で見分けるのは、集計を出せなかったときに、返答のたびに止めないためである。
#
# 会話の作業フォルダから開いた外の作業フォルダ(gate-work.sh が作る worktree。work-folder.sh で決める)があるときは、
# 外の作業フォルダのブランチで PR を探す。見届けのスクリプトは gate-work.sh run が外の作業フォルダで動かすので、
# スクリプトが時刻を書くファイルも外の作業フォルダから読む。承認待ちのゲートの一覧 required-checks.json は、
# 承認された中身である会話の作業フォルダのファイルから読む。止めた組も、会話の作業フォルダに残す。
#
# PRが無いとき、gh で状態を読めないとき、作業フォルダが決まらないときは通す。
# 前提: bash と perl(JSON::PP)と gh。jqには依存しない。
# Windowsでは Git for Windows(Git Bash同梱)が bash と perl を提供する。macOS/Linuxは標準。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

# shellcheck source=.claude/hooks/hook-json.sh
. "$(dirname "$0")/hook-json.sh"
# shellcheck source=.claude/hooks/work-folder.sh
. "$(dirname "$0")/work-folder.sh"

# 与えたディレクトリの git の最上位を出す。決まらなければ終了コード1
toplevel_of() {
    local dir="${1//\\//}" top
    [ -n "$dir" ] && [ -d "$dir" ] || return 1
    top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || return 1
    top=${top//\\//}
    [ -n "$top" ] || return 1
    printf '%s' "$top"
}

project_dir=$(toplevel_of "$(extract_bool cwd)") \
    || project_dir=$(toplevel_of "${CLAUDE_PROJECT_DIR:-}") \
    || exit 0
cd "$project_dir" || exit 0

# PR のブランチを取り出している作業フォルダと、見届けのスクリプトの動かし方
work_dir="$project_dir"
run_script="bash"
outside=$(kp_gate_work_folder "$project_dir")
if [ -n "$outside" ]; then
    work_dir="$outside"
    run_script="bash .claude/scripts/gate-work/gate-work.sh run"
fi

branch=$(git -C "$work_dir" branch --show-current 2>/dev/null)
case "$branch" in
    '' | main) exit 0 ;;
esac

pr_json=$(gh pr view "$branch" --json number,state,headRefName,headRefOid,mergeStateStatus,reviewDecision,autoMergeRequest,body 2>/dev/null) || exit 0
[ -n "$pr_json" ] || exit 0

pr_state=$(printf '%s' "$pr_json" | perl -MJSON::PP -e '
    local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
    exit 0 unless ref $d eq "HASH";
    exit 0 unless ($d->{headRefName} // "") eq $ARGV[0];
    print $d->{state} // "";
' -- "$branch" 2>/dev/null)

checks_json=""
if [ "$pr_state" = "OPEN" ]; then
    # 結果が出ていない検査があると gh は 0 以外で終わるので、終了コードではなく出力の JSON で読む
    checks_json=$(gh pr checks "$branch" --required --json name,bucket 2>/dev/null)
elif [ "$pr_state" != "MERGED" ]; then
    exit 0
fi

usage_dir=""
common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && usage_dir="${common//\\//}/keirekipro-usage/issues"
state_dir="$project_dir/.claude/.state/ship-watch"

# 止める理由を「<見分ける組>\t<Claude への文>」の1行で出す。止めないときは何も出さない
verdict=$(perl -MJSON::PP -e '
    my ($pr_json, $checks_json, $usage_dir, $expected, $beat_dir, $run_script) = @ARGV;
    my $pr = eval { JSON::PP::decode_json($pr_json) };
    exit 0 unless ref $pr eq "HASH";
    my $n = $pr->{number} // "";
    my $sha = $pr->{headRefOid} // "";
    # 検査の結果を待つスクリプトは、一覧に出ていない必須の検査も待ち、マージにも気づいて Claude を呼び戻す。
    # 一覧に結果待ちの検査が無いことも、マージの直後のこともあるので、PR の状態を見る前に通す
    my $wait;
    if (open my $fh, "<", "$beat_dir/checks-wait-$n") { $wait = <$fh>; close $fh; }
    exit 0 if defined $wait && $wait =~ /\A([0-9]+)\s*\z/ && abs(time - $1) <= 300;
    if (($pr->{state} // "") eq "MERGED") {
        my @missing;
        for my $issue ((($pr->{body} // "") =~ /^Closes #([0-9]+)/mg)) {
            my $st;
            if (open my $fh, "<", "$usage_dir/$issue.json") {
                local $/; $st = eval { JSON::PP::decode_json(<$fh>) }; close $fh;
            }
            next if ref $st eq "HASH" && (defined $st->{reported_at} || defined $st->{skip});
            push @missing, "#$issue";
        }
        exit 0 unless @missing;
        my $list = join("、", @missing);
        print "merged|$n\tPR #$n はマージされましたが、Issue $list の集計がまだ GitHub に出ていません。/ship-it の手順7の判定のとおり、usage-report のスキルの『マージを見届けたとき』の手順で集計を出してから、見届けを終えてください。\n";
        exit 0;
    }
    if (($pr->{mergeStateStatus} // "") eq "DIRTY") {
        print "dirty|$n|$sha\tPR #$n は main と衝突しています。/ship-it の手順7の判定のとおり、手元で main を取り込んでから見届けを続けてください。\n";
        exit 0;
    }
    my $checks = eval { JSON::PP::decode_json($checks_json) };
    exit 0 unless ref $checks eq "ARRAY" && @$checks;
    my @pending = map { $_->{name} // "" } grep { ref $_ eq "HASH" && ($_->{bucket} // "") eq "pending" } @$checks;
    if (@pending) {
        my %seen; my $names = join("、", grep { !$seen{$_}++ } @pending);
        print "pending|$n|$sha\tPR #$n の必須の検査に、結果がまだ出ていないものがあります($names)が、検査の結果を待つコマンドが動いていません。/ship-it の手順7の2のとおり、$run_script .claude/scripts/ship/wait-checks.sh $n を Bash の run_in_background で動かしてから返答を終えてください。\n";
        exit 0;
    }
    my $all_pass = !grep { !(ref $_ eq "HASH" && ($_->{bucket} // "") =~ /\A(?:pass|skipping)\z/) } @$checks;
    my $review_required = ($pr->{reviewDecision} // "") eq "REVIEW_REQUIRED";
    if ($all_pass && defined $pr->{autoMergeRequest} && !$review_required) {
        print "merging|$n|$sha\tPR #$n は必須の検査がすべて通り、自動マージの予約があります。/ship-it の手順7の判定のとおり、マージされるまで見届けを続けてください。\n";
        exit 0;
    }
    my %gated;
    if (open my $fh, "<", $expected) {
        local $/; my $e = eval { JSON::PP::decode_json(<$fh>) }; close $fh;
        if (ref $e eq "HASH" && ref $e->{checks} eq "ARRAY") {
            $gated{$_->{context}} = 1 for grep { ref $_ eq "HASH" && $_->{approval_gated} && defined $_->{context} } @{ $e->{checks} };
        }
    }
    my @red = map { $_->{name} // "" } grep { ref $_ eq "HASH" && ($_->{bucket} // "") =~ /\A(?:fail|cancel)\z/ } @$checks;
    exit 0 if grep { !$gated{$_} } @red;
    exit 0 unless $review_required || @red;
    my $beat;
    if (open my $fh, "<", "$beat_dir/approval-wait-$n") { $beat = <$fh>; close $fh; }
    exit 0 if defined $beat && $beat =~ /\A([0-9]+)\s*\z/ && abs(time - $1) <= 300;
    print "approval|$n|$sha\tPR #$n は所有者の承認を待っていますが、承認を待つコマンドが動いていません。/ship-it の手順7の判定のとおり、$run_script .claude/scripts/ship/wait-approval.sh $n を Bash の run_in_background で動かしてから返答を終えてください。手順7の判定で承認待ちに当たらないと分かったとき(dependency-cooldown に記録のコメントが無いときなど)は、そのことを書いて返答を終えてください。\n";
' -- "$pr_json" "$checks_json" "$usage_dir" "$project_dir/.github/audit/required-checks.json" \
    "$work_dir/.claude/.state/ship-watch" "$run_script" 2>/dev/null)

[ -n "$verdict" ] || exit 0

key=${verdict%%$'\t'*}
message=${verdict#*$'\t'}
case "$key" in
    merged\|*) scope=$(extract_bool session_id) ;;
    *) scope=$(extract_bool prompt_id); [ -n "$scope" ] || scope=$(extract_bool session_id) ;;
esac
key="${scope:-unknown}|$key"

record="$state_dir/blocked.txt"
if [ -f "$record" ] && grep -qxF -- "$key" "$record"; then
    # 同じ状態ではすでに1回止めた。所有者の指示で止まるときのために通す
    exit 0
fi
# 止めた組を残せないときは、同じ状態で止め続けないように通す
mkdir -p "$state_dir" 2>/dev/null || exit 0
if ! {
    [ -f "$record" ] && tail -n 49 "$record"
    printf '%s\n' "$key"
} >"$record.tmp.$$" 2>/dev/null; then
    rm -f "$record.tmp.$$"
    exit 0
fi
if ! mv -f "$record.tmp.$$" "$record" 2>/dev/null; then
    rm -f "$record.tmp.$$"
    exit 0
fi

cat >&2 <<MSG
${message}
所有者がチャットで見届けをやめるよう書いたときは、そのことを書いて返答を終えてください。このフックは、同じ状態では1回だけ止めます。
所有者に問いを出して答えを待っているときは、問いを全文で書き直さず、この返事の最後に、答えを待っている問いが何についての問いかを1行で書いてください。「お返事をお待ちしています」のように答えを促すだけの文で済ませないでください。
MSG
exit 2
