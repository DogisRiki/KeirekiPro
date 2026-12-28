#!/bin/bash
# =====================================================================
# /ship-it の手順7の2で、必須の検査の結果を待つ間に裏で動かすスクリプト
#
# 使い方: bash .claude/scripts/ship/wait-checks.sh <PR番号>
# Claude は Bash の run_in_background で動かしてから返答を終える。このスクリプトが終わると Claude が呼び戻され、
# 出力の1行を読んで、手順7の見届けを続ける。所有者がチャットに何も書かなくても続きが始まるようにするためである。
#
# PR と必須の検査を読み直し、次のどれかが起きたら、何が起きたかを1行出して 0 で終わる。
#   - PR がマージされたか、閉じられた
#   - 必須の検査の結果がすべて出た(赤の検査があるときも含む)
#   - ほかの検査がすべて終わって5分たっても、一覧に出ない必須の検査がある(GitHub が検査を起動しなかったときなど)
#   - マージ先のブランチに、必須の検査が1つも設定されていない
# PR がマージされたときにも終わるのは、マージのあとも GitHub に「実行中」のまま残る検査があると、
# 検査の結果だけを待っていては待ちが終わらないためである(gh pr checks --watch はこのときに終わらない)。
# PR か検査か必須の検査の設定を続けて15回読めなかったときは、そのことを1行出して 1 で終わる。
# 検査が動いている間は、待つ時間の上限を設けない。上限を過ぎると、所有者がチャットに書かなければ続きが始まらなくなるためである。
#
# 待っている間は、.claude/.state/ship-watch/checks-wait-<PR番号> に、読み直しのたびにいまの時刻(UNIX 秒)を書き、
# 終わるときに消す。Stop フック check-ship-watch-before-stop.sh は、このファイルの時刻が新しい間は、返答を終えるのを通す。
#
# ほかのジョブを needs で待つジョブの検査は、待つ相手が終わるまで gh pr checks の一覧に出ない。
# そのため、一覧に結果待ちの検査が無いことだけでは、結果がすべて出たと決められない。
# 必須の検査の名前は、GitHub の ruleset から読む。.github/audit/required-checks.json から読むと、
# 必須の検査を足す PR で、ruleset にまだ登録していない検査を待ち続けるためである。
#
# gh pr checks に --json を付けると、結果が出ていない検査があっても JSON を出して 0 で終わる。
# 検査が1つも無いときは、「no checks reported」か「no required checks reported」の文を出して 0 以外で終わる。
# (https://github.com/cli/cli/blob/trunk/pkg/cmd/pr/checks/checks.go の populateStatusChecks と Exporter の扱い)
#
# 前提: bash と perl(JSON::PP)と gh。jqには依存しない。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

pr="${1:-}"
case "$pr" in
    '' | *[!0-9]*)
        echo "使い方: bash .claude/scripts/ship/wait-checks.sh <PR番号>" >&2
        exit 64
        ;;
esac
# 読み直しの間隔(秒)。テストが短くするために変えられる
interval="${SHIP_WAIT_INTERVAL:-20}"
# GitHub の数分の障害では終わらないように、間隔と回数を掛けた時間を5分にする。間隔を変えるときは、回数も合わせて変える
max_fail=15
missing_limit=300

top=$(git rev-parse --show-toplevel 2>/dev/null) || {
    echo "git のリポジトリの外で動かした。作業フォルダの最上位で動かしてください。" >&2
    exit 64
}
state_dir="${top//\\//}/.claude/.state/ship-watch"
beat="$state_dir/checks-wait-$pr"
mkdir -p "$state_dir" || exit 1
trap 'rm -f "$beat" "$beat.tmp"' EXIT
trap 'exit 143' TERM INT HUP

# PR の「状態 マージ先のブランチ」をタブ区切りの1行で出す。ブランチの名前は URL に入れられる形にする。読めなければ 1 で終わる
read_pr() {
    gh pr view "$pr" --json state,baseRefName 2>/dev/null | perl -MJSON::PP -e '
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        exit 1 unless ref $d eq "HASH" && !grep { !defined $d->{$_} || ref $d->{$_} } qw(state baseRefName);
        my $base = $d->{baseRefName};
        utf8::encode($base);
        $base =~ s/([^A-Za-z0-9._~-])/sprintf "%%%02X", ord $1/ge;
        print "$d->{state}\t$base\n";
    ' 2>/dev/null
}

# PR の検査を「bucket 名前」のタブ区切りで1行ずつ出す。--required を渡すと必須の検査だけを出す。
# 検査が1つも無ければ何も出さずに 0 で終わる。読めなければ 1 で終わる
list_checks() { # [--required]
    local out err rc
    err=$(mktemp) || return 1
    out=$(gh pr checks "$pr" "$@" --json name,bucket 2>"$err")
    rc=$?
    if [ "$rc" -ne 0 ]; then
        grep -qE 'no (required )?checks reported' "$err" 2>/dev/null
        rc=$?
        rm -f "$err"
        return "$rc"
    fi
    rm -f "$err"
    printf '%s' "$out" | perl -MJSON::PP -e '
        binmode STDOUT, ":encoding(UTF-8)";
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        exit 1 unless ref $d eq "ARRAY";
        for (@$d) {
            exit 1 unless ref $_ eq "HASH" && defined $_->{name};
            print $_->{bucket} // "", "\t$_->{name}\n";
        }
    ' 2>/dev/null
}

# ブランチの必須の検査の名前を1行ずつ出す。読めなければ 1 で終わる
list_required_names() { # <URL に入れられる形のブランチの名前>
    gh api "repos/{owner}/{repo}/rules/branches/$1?per_page=100" 2>/dev/null | perl -MJSON::PP -e '
        binmode STDOUT, ":encoding(UTF-8)";
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        exit 1 unless ref $d eq "ARRAY";
        my %seen;
        for my $rule (grep { ref $_ eq "HASH" && ($_->{type} // "") eq "required_status_checks" } @$d) {
            my $list = ref $rule->{parameters} eq "HASH" ? $rule->{parameters}{required_status_checks} : undef;
            exit 1 unless ref $list eq "ARRAY";
            for (@$list) {
                exit 1 unless ref $_ eq "HASH" && defined $_->{context};
                print "$_->{context}\n" unless $seen{$_->{context}}++;
            }
        }
    ' 2>/dev/null
}

# 必須の検査を読み、次のどれか1行を出す。読めなければ 1 で終わる
#   pending: 結果が出ていない検査がある
#   done: 結果がすべて出た
#   unset: 必須の検査が1つも設定されていない
#   missing<タブ><名前を「、」でつないだもの>: 動いている検査は無いが、一覧に出ていない必須の検査がある
read_checks() { # <URL に入れられる形のマージ先のブランチの名前>
    local listed required missing all
    listed=$(list_checks --required) || return 1
    if grep -q $'^pending\t' <<<"$listed"; then
        echo pending
        return 0
    fi
    required=$(list_required_names "$1") || return 1
    if [ -z "$listed$required" ]; then
        echo unset
        return 0
    fi
    missing=$(perl -e '
        my %listed = map { (split /\t/, $_, 2)[1] => 1 } split /\n/, $ARGV[0];
        print join "、", grep { !$listed{$_} } split /\n/, $ARGV[1];
    ' -- "$listed" "$required") || return 1
    if [ -z "$missing" ]; then
        echo "done"
        return 0
    fi
    all=$(list_checks) || return 1
    if grep -q $'^pending\t' <<<"$all"; then
        echo pending
    else
        printf 'missing\t%s\n' "$missing"
    fi
}

fails=0
# 動いている検査が無いまま一覧に出ていない必須の検査の名前と、その名前になった時刻
missing_names=""
missing_since=0
while :; do
    date +%s >"$beat.tmp" 2>/dev/null && mv -f "$beat.tmp" "$beat" 2>/dev/null
    if now=$(read_pr); then
        IFS=$'\t' read -r state base <<<"$now"
        case "$state" in
            MERGED) echo "PR #$pr がマージされた。"; exit 0 ;;
            CLOSED) echo "PR #$pr が閉じられた。"; exit 0 ;;
        esac
        if checks=$(read_checks "$base"); then
            fails=0
            case "$checks" in
                done) echo "PR #$pr の必須の検査の結果がすべて出た。"; exit 0 ;;
                unset) echo "PR #$pr のマージ先のブランチに、必須の検査が1つも設定されていない。"; exit 0 ;;
                missing*)
                    names=${checks#*$'\t'}
                    seconds=$(date +%s)
                    if [ "$names" != "$missing_names" ]; then
                        missing_names=$names
                        missing_since=$seconds
                    elif [ $((seconds - missing_since)) -ge "$missing_limit" ]; then
                        echo "PR #$pr のほかの検査がすべて終わって5分たっても、一覧に出ない必須の検査がある: $names"
                        exit 0
                    fi
                    ;;
                *) missing_names="" ;;
            esac
        else
            fails=$((fails + 1))
        fi
    else
        fails=$((fails + 1))
    fi
    if [ "$fails" -ge "$max_fail" ]; then
        echo "PR #$pr の状態か必須の検査を続けて${max_fail}回読めなかった。"
        exit 1
    fi
    sleep "$interval"
done
