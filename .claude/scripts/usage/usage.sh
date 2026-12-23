#!/bin/bash
# =====================================================================
# 集計の入口のコマンド
#
# 使い方: bash .claude/scripts/usage/usage.sh <サブコマンド> [引数] [--session <ID>]
#   mark same-failure [--issue <N>]
#     往復と手戻りの印を marks.jsonl に1行足す。標準出力には何も出さない
#   pending
#     まだ出していない Issue と、一覧か案の索引への書き込みが残った Issue の番号を
#     {"issues":[<番号>, ...]} の1行で出す
#   draft <N>
#     Issue N の錠の中で、Issue N が集計の対象かを確かめる。対象でなければ、集計しない印を
#     issues/<N>.json に書いて(書かないこともある)2 で終わる。出し済みなら、一覧の行と案の索引を足し直して 2 で終わる。
#     対象なら、会話の記録を抜き出し、集計の下書きを drafts/<N>/ に作り、下書きの場所と比べの要約と見分けられなかった
#     再開の回数を {"draft":<場所>,"compare":{...},"unknown":{...}} の1行で出す。この PC に作業の記録が無ければ、
#     標準エラーに理由を日本語の1文で出し、集計しない印を書いて 2 で終わる。
#   publish <N> --findings <所見のファイル>
#     Issue N の錠の中で、所見のファイルに手元の場所・PC のユーザー名・git の user.email の値が無いことと、出し済みでないことと、
#     drafts/<N>/ の下書きを作ってから60分以内であることを確かめ、Issue N に集計のコメントを書く。出し済みなら、draft と同じく
#     一覧の行と案の索引を足し直して 2 で終わる。集計のコメントを書けたら、一覧か案の索引に書けなくても 0 で終わり、
#     {"failed":[書けなかった書き込み],"owner":"yes|no|unknown","proposals":[案の ID],"url":<集計のコメントの URL>} の1行を出す
#   proposals
#     まだ起票していない案を、github.pl proposals-open の JSON の1行で出す
#   proposal <案の ID> filed|declined
#     案を、案の索引と issues/<N>.json の proposals_pending から外す
#   owner yes|no
#     state.json の owner を真か偽にする
#   session-context
#     会話の始めのフックが Claude の文脈に入れる、まだ出していない集計と、まだ起票していない案を知らせる文を、1行ずつ出す。
#     gh は読むだけに使う。gh が失敗するか25秒を超えたときと、仕組みが main に入った時刻を取れないときは、何も出さずに 0 で終わる
# GitHub からの読み取りが通信の失敗で失敗したら、session-context のほかは、5秒、10秒、20秒と待って3回まで読み直す(read-retry.pl)。
# GitHub への書き込みはやり直さない
# --session <ID> は、並行作業の仕組みが会話の始めに渡す、その会話の ID である。どのサブコマンドも受ける。
# 手元の記録の置き場所は <git の共通ディレクトリ>/keirekipro-usage/ である。
# 終了コード: 成功は 0、何もしなかったときは 2、失敗は 1(標準エラーに理由を日本語の1文で出す)
# 前提: bash 3.2 以上・perl(JSON::PP)・git・gh。macOS で動く書き方だけを使う
# =====================================================================
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
GITHUB="$HERE/github.pl"
# GitHub から読むコマンドを、通信の失敗のときに読み直す部品。github.pl と report.pl は、自分の中でこの部品を使う
RETRY="$HERE/read-retry.pl"
CONFIG_PATH=.claude/scripts/usage/usage-config.json
# PR の一覧の本文を、行の頭の Closes #<N> と Refs: #<N> の行だけに絞る gh の --jq の式(report.pl の PR_BODY_JQ と同じ)。
# 本文の全部を受けると約2.7MB になり、JSON::PP で読むのに2分を超えるためである。集計が本文から読むのはこの2つの行だけである
PR_BODY_JQ='map(.body = ([(.body // "") | scan("(?m)^(?:Closes|Refs:) #[0-9]+")] | join("\n")))'

fail() {
    printf 'usage.sh: %s\n' "$1" >&2
    exit 1
}

SESSION=
ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
    --session)
        [ $# -ge 2 ] && [ -n "$2" ] || fail "--session のあとに会話の ID が無い。"
        SESSION=$2
        shift 2
        ;;
    *)
        ARGS+=("$1")
        shift
        ;;
    esac
done
[ ${#ARGS[@]} -gt 0 ] || fail "サブコマンドを mark・pending・draft・publish・proposals・proposal・owner・session-context のどれかにする。"

# Claude が Bash で cd したままでも同じ記録の置き場所を使うように、git を作業フォルダの最上位で動かす
TOP=$(git rev-parse --show-toplevel 2>/dev/null) || fail "git のリポジトリの作業フォルダの中で呼ぶ。"
COMMON=$(git -C "$TOP" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || fail "git の共通ディレクトリを求められなかった。"
STATE="$COMMON/keirekipro-usage"

ensure_state() {
    mkdir -p "$STATE/issues" || fail "手元の記録の置き場所 $STATE を作れなかった。"
}

github() { (cd "$TOP" && perl "$GITHUB" "$@"); }

# 仕組みが main に入った時刻(データのファイルを足したコミットの時刻)を出す。origin/main かそのコミットが無ければ何も出さない
system_time() {
    git -C "$TOP" rev-parse -q --verify refs/remotes/origin/main >/dev/null || return 0
    git -C "$TOP" log origin/main --first-parent --diff-filter=A --format=%cI -1 -- "$CONFIG_PATH" 2>/dev/null ||
        fail "origin/main の履歴を読めなかった。"
}

# Issue の錠 locks/issue-<N> を mkdir で取り、終わるときに外す。錠が古いとみなす時間(600秒)より古ければ、
# 錠の持ち主が止まったとみなして取り直す。テストだけが KP_USAGE_TEST_ISSUE_LOCK_STALE で短くする
ISSUE_LOCK=
lock_issue() {
    local dir="$STATE/locks/issue-$1" stale=600
    case "${KP_USAGE_TEST_ISSUE_LOCK_STALE-}" in '' | *[!0-9]*) ;; *) stale=$KP_USAGE_TEST_ISSUE_LOCK_STALE ;; esac
    mkdir -p "$STATE/locks" || fail "錠の置き場所 $STATE/locks を作れなかった。"
    # 錠は perl の mkdir で作る。Ubuntu 26.04 の mkdir のコマンド(uutils coreutils 0.10.0)は、2つのプロセスが
    # 同時に同じディレクトリを作ると、両方に成功を返すことがあり、2つのプロセスが同じ錠を取ってしまうため
    until perl -e 'mkdir $ARGV[0] or exit 1' -- "$dir"; do
        # 錠の持ち主がちょうど外したときは、すぐに取り直す
        [ -d "$dir" ] || { perl -e 'mkdir $ARGV[0] or exit 1' -- "$dir" && break; fail "Issue の錠 $dir を作れなかった。"; }
        # 待っている間に止められても錠を残さないように、待つ繰り返しは bash で回す
        if perl -e 'my @s = stat $ARGV[0]; exit(@s && time - $s[9] > $ARGV[1] ? 0 : 1)' "$dir" "$stale"; then
            rmdir "$dir" 2>/dev/null || sleep 1
        else
            sleep 1
        fi
    done
    ISSUE_LOCK=$dir
    trap 'rmdir "$ISSUE_LOCK" 2>/dev/null' EXIT
}

# 標準エラーを一時ファイルに受けてコマンドを動かし、失敗したら最後の1行を理由に添えて 1 で終わる: checked <失敗の文> <コマンド>...
# 標準出力はそのまま出す
checked() {
    local what=$1 why
    shift
    if "$@" 2>"$STATE/.err.$$"; then
        rm -f "$STATE/.err.$$"
        return 0
    fi
    why=$(tail -n 1 "$STATE/.err.$$" 2>/dev/null)
    rm -f "$STATE/.err.$$"
    fail "${what}(${why:-理由の出力なし})。"
}

# issues/<N>.json の欄を書く: edit_issue <N> skip <印> <closedAt か -> | edit_issue <N> reported|published <集計のコメントの URL>
# skip は集計しない印を書く。reported は、まだ出し済みと書かれていなければ、出した時刻と URL を書いて出し済みにする。
# published は、publish が集計のコメントを書いたときに、出した時刻と URL と、出した時刻の7日後の list_checked_until を書く。
# ほかの欄は残す。ファイルがあるのに JSON のオブジェクトとして読めないときは、ほかの欄を失わないように書かない
edit_issue() {
    perl -MJSON::PP -MPOSIX -e '
        my ($f, $mode, @v) = @ARGV;
        my $J = JSON::PP->new->utf8->canonical;
        my $d = {};
        if (-e $f) {
            open(my $in, "<:raw", $f) or exit 1;
            local $/;
            my $x = eval { $J->decode(<$in> // "") };
            close $in;
            exit 1 unless ref $x eq "HASH";
            $d = $x;
        }
        if ($mode eq "skip") {
            $d->{skip} = $v[0];
            $d->{closed_at} = $v[1] eq "-" ? undef : $v[1];
        } elsif ($mode eq "published") {
            my $t = time;
            $d->{reported_at} = POSIX::strftime("%Y-%m-%dT%H:%M:%SZ", gmtime $t);
            $d->{list_checked_until} = POSIX::strftime("%Y-%m-%dT%H:%M:%SZ", gmtime($t + 7 * 86400));
            $d->{report_url} = $v[0];
        } else {
            exit 0 if defined $d->{reported_at};
            $d->{reported_at} = POSIX::strftime("%Y-%m-%dT%H:%M:%SZ", gmtime);
            $d->{report_url} = $v[0];
        }
        my $tmp = "$f.tmp.$$";
        open(my $o, ">:raw", $tmp) or exit 1;
        my $ok = print $o $J->encode($d), "\n";
        $ok = close($o) && $ok;
        exit 0 if $ok && rename($tmp, $f);
        unlink $tmp;
        exit 1;
    ' "$STATE/issues/$1.json" "${@:2}" || fail "$STATE/issues/$1.json に書けなかった。"
}

cmd_mark() {
    local kind=${1-} issue='' branch
    [ "$kind" = same-failure ] || fail "mark の種類を same-failure にする。"
    shift
    while [ $# -gt 0 ]; do
        case "$1" in
        --issue)
            [ $# -ge 2 ] || fail "--issue のあとに Issue の番号が無い。"
            # report.pl の issue_no と同じく、0で始まらない10桁までの数だけを受ける
            case "$2" in '' | 0* | *[!0-9]* | ???????????*) fail "--issue のあとに Issue の番号を書く。" ;; esac
            issue=$2
            shift 2
            ;;
        *) fail "mark が知らない引数 $1 を受けた。" ;;
        esac
    done
    # 会話の設定とフックを変えている間、会話の作業フォルダはブランチを取り出していないので、外の作業フォルダのブランチを書く
    branch=$(git -C "$TOP" symbolic-ref -q --short HEAD) ||
        branch=$(cd "$TOP" && bash "$HERE/../gate-work/gate-work.sh" git rev-parse --abbrev-ref HEAD 2>/dev/null) || branch=
    ensure_state
    perl -MJSON::PP -e '
        my ($f, $session, $kind, $issue, $branch) = @ARGV;
        my $row = { ts => time, session => length $session ? $session : undef, kind => $kind,
            issue => length $issue ? $issue + 0 : undef, branch => length $branch ? $branch : undef };
        open(my $fh, ">>:raw", $f) or exit 1;
        my $ok = print $fh JSON::PP->new->canonical->encode($row), "\n";
        close($fh) && $ok or exit 1;
    ' "$STATE/marks.jsonl" "$SESSION" "$kind" "$issue" "$branch" || fail "$STATE/marks.jsonl に印を書けなかった。"
}

cmd_pending() {
    [ $# -eq 0 ] || fail "pending は引数を受けない。"
    local sys
    sys=$(system_time) || exit 1
    if [ -z "$sys" ]; then
        printf '{"issues":[]}\n'
        return 0
    fi
    pending_select "$sys" pending
}

# 仕組みが main に入った時刻の、協定世界時の日付の前の日を出す: search_since <仕組みが main に入った時刻>
# GitHub の検索がどの時間帯で日付を読んでも落とさないように、前の日から探す
search_since() {
    perl -MTime::Local=timegm -MPOSIX=strftime -e '
        my ($y, $mo, $d, $h, $mi, $s, $z, $sg, $oh, $om) = $ARGV[0] =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(Z|([+-])(\d\d):(\d\d))\z/ or exit 1;
        my $t = timegm($s, $mi, $h, $d, $mo - 1, $y);
        $t -= ($sg eq "+" ? 1 : -1) * ($oh * 3600 + $om * 60) if $z ne "Z";
        print strftime("%Y-%m-%d", gmtime($t - 86400));
    ' "$1" || fail "仕組みが main に入った時刻 $1 を読めなかった。"
}

# 指定した日からあとにマージされた PR の本文とブランチを、JSON の配列で出す: merged_prs <日付>
merged_prs() {
    perl "$RETRY" gh pr list --state merged --base main --search "merged:>=$1" --limit 1000 --json body,headRefName --jq "$PR_BODY_JQ"
}

# 手元の集計の記録から、受け持ちの出来事がある Issue の番号と、会話が動いたブランチの名前を、
# 「issue タブ 番号」か「branch タブ 名前」の行で出す。
# report.pl の recv_issue と同じく、recv の行と、Issue の番号がある start の段階の印を数える
local_work() {
    perl -MJSON::PP -e '
        my $dir = "$ARGV[0]/extract";
        my $J = JSON::PP->new->utf8;
        # glob はパスの空白で区切るので、extract.pl と report.pl と同じく opendir で読む
        my (@files, %recv, %branch);
        if (opendir(my $dh, $dir)) {
            @files = grep { /\.jsonl\z/ } readdir $dh;
            closedir $dh;
        }
        for my $f (@files) {
            open(my $fh, "<:raw", "$dir/$f") or next;
            while (my $l = <$fh>) {
                next if index($l, "\"recv\"") < 0 && index($l, "\"start\"") < 0
                    && index($l, "\"k\":\"branch\"") < 0 && index($l, "\"k\":\"gate\"") < 0;
                my $r = eval { $J->decode($l) };
                next unless ref $r eq "HASH";
                my $k = $r->{k} // "";
                if ($k eq "branch" || $k eq "gate") {
                    $branch{ $r->{name} } = 1 if defined $r->{name} && !ref $r->{name};
                    next;
                }
                next unless $k eq "recv" || ($k eq "stage" && ($r->{name} // "") eq "start");
                next unless defined $r->{issue} && !ref $r->{issue} && $r->{issue} =~ /\A[1-9][0-9]{0,9}\z/;
                $recv{ $r->{issue} + 0 } = 1;
            }
            close $fh;
        }
        binmode STDOUT, ":encoding(UTF-8)";
        print map({ "issue\t$_\n" } sort { $a <=> $b } keys %recv), map({ "branch\t$_\n" } sort keys %branch) or exit 1;
        close(STDOUT) or exit 1;
    ' "$STATE"
}

# まだ出していない Issue と、一覧か案の索引への書き込みが残った Issue を、{"issues":[...]} の1行で出す: pending_select <仕組みが main に入った時刻> pending|context
# context のときは、ほかの Issue のうち、出してから7日の間(list_checked_until がいまより後)の Issue を recent に足す。
# 出していない Issue は、この PC で作業し、閉じる PR がマージされた Issue だけを出す。受け持ちの出来事が無くても、
# 閉じる PR のブランチで会話が動いていれば、この PC で作業したとみなす。
# 受け持ちの出来事があり、閉じる PR が無い Issue には、集計しない印を書く
pending_select() {
    local sys=$1 mode=$2 since list recv_pid
    since=$(search_since "$sys") || exit 1
    ensure_state
    # 記録が増えるほど時間がかかるので、GitHub から読む間に、手元の記録を読んでおく
    local_work >"$STATE/.recv.$$" 2>/dev/null &
    recv_pid=$!
    # --search を付けると、GitHub の検索は1000件までしか返さないので、閉じた Issue を全部読み、閉じた時刻は下の perl で絞る
    list=$(perl "$RETRY" gh issue list --state closed --limit 100000 --json number,closedAt 2>"$STATE/.gh-err.$$") || {
        local why
        why=$(tail -n 1 "$STATE/.gh-err.$$" 2>/dev/null)
        wait "$recv_pid"
        rm -f "$STATE/.gh-err.$$" "$STATE/.recv.$$"
        fail "閉じた Issue を gh issue list で読めなかった(${why:-理由の出力なし})。"
    }
    rm -f "$STATE/.gh-err.$$"
    wait "$recv_pid" || {
        rm -f "$STATE/.recv.$$"
        fail "この PC で作業した Issue を、集計の記録から探せなかった。"
    }
    printf '%s' "$list" | perl -MJSON::PP -MTime::Local=timegm -e '
        my ($state, $sys, $mode, $workf) = @ARGV;
        my $J = JSON::PP->new->utf8->canonical;
        sub epoch {
            my ($v) = @_;
            return undef unless defined $v && !ref $v;
            my ($y, $mo, $d, $h, $mi, $s, $z, $sg, $oh, $om) = $v =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d+)?(Z|([+-])(\d\d):(\d\d))\z/ or return undef;
            my $t = timegm($s, $mi, $h, $d, $mo - 1, $y);
            $t -= ($sg eq "+" ? 1 : -1) * ($oh * 3600 + $om * 60) if $z ne "Z";
            return $t;
        }
        sub read_json {
            open(my $fh, "<:raw", $_[0]) or return {};
            local $/;
            my $d = eval { $J->decode(<$fh> // "") };
            return ref $d eq "HASH" ? $d : {};
        }
        # list_pending は真、proposals_pending は空でない配列のときに、書き込みが残っている
        sub has { my ($v) = @_; return ref $v eq "ARRAY" ? scalar @$v : $v ? 1 : 0 }
        my $issues = eval { $J->decode(do { local $/; <STDIN> }) };
        die "gh issue list の出力を JSON の配列として読めなかった\n" unless ref $issues eq "ARRAY";
        my $from = epoch($sys);
        # 手元の記録に、受け持ちの出来事も会話が動いたブランチも無ければ、マージされた PR を読まずに済ませる
        open(my $wh, "<", $workf) or die "この PC で作業した Issue を読めなかった\n";
        my ($any_branch, %recv);
        while (my $l = <$wh>) {
            $any_branch = 1 if $l =~ /\Abranch\t/;
            $recv{$1} = 1 if $l =~ /\Aissue\t([0-9]+)\n\z/;
        }
        my (%out, %recent, %check);
        for my $i (@$issues) {
            next unless ref $i eq "HASH" && defined $i->{number} && !ref $i->{number} && $i->{number} =~ /\A[1-9][0-9]{0,9}\z/;
            my $n = $i->{number} + 0;
            my $at = epoch($i->{closedAt});
            next unless defined $at && $at >= $from;
            my $st = read_json("$state/issues/$n.json");
            next if defined $st->{skip} && defined $st->{closed_at} && !ref $st->{closed_at} && $st->{closed_at} eq $i->{closedAt};
            if (defined $st->{reported_at}) {
                if (has($st->{list_pending}) || has($st->{proposals_pending})) {
                    $out{$n} = 1;
                } else {
                    my $until = epoch($st->{list_checked_until});
                    $recent{$n} = 1 if defined $until && $until > time;
                }
            } elsif ($recv{$n} || $any_branch) {
                # この PC で作業したかと、閉じる PR がマージされたかは、次の perl で確かめる。集計しない印に書くため、closedAt を添える
                $check{$n} = $i->{closedAt};
            }
        }
        my $o = { issues => [ map { $_ + 0 } sort { $a <=> $b } keys %out ], check => \%check };
        $o->{recent} = [ map { $_ + 0 } sort { $a <=> $b } keys %recent ] if $mode eq "context";
        print $J->encode($o), "\n";
    ' "$STATE" "$sys" "$mode" "$STATE/.recv.$$" >"$STATE/.sel.$$" 2>"$STATE/.perl-err.$$" || {
        local why
        why=$(tail -n 1 "$STATE/.perl-err.$$" 2>/dev/null)
        rm -f "$STATE/.perl-err.$$" "$STATE/.sel.$$" "$STATE/.recv.$$"
        fail "まだ出していない Issue を決められなかった(${why:-理由の出力なし})。"
    }
    rm -f "$STATE/.perl-err.$$"
    # まだ出していない Issue があるときだけ、仕組みが入った日の前の日からマージされた PR を読む。
    # PR を通らずに閉じた Issue を、閉じる PR がマージされたと知らせないためである
    printf '[]\n' >"$STATE/.prs.$$"
    # context のときは、context_body が先に動かした読み取り(prs_pid)が書き終えるのを待って使う
    if ! grep -q '"check":{}' "$STATE/.sel.$$"; then
        if [ "$mode" = context ]; then
            wait "$prs_pid" && cat "$STATE/.ctx-prs.$$" >"$STATE/.prs.$$"
        else
            merged_prs "$since" >"$STATE/.prs.$$" 2>"$STATE/.gh-err.$$"
        fi || {
            local why
            why=$(tail -n 1 "$STATE/.gh-err.$$" 2>/dev/null)
            rm -f "$STATE/.gh-err.$$" "$STATE/.sel.$$" "$STATE/.prs.$$" "$STATE/.recv.$$"
            fail "マージされた PR を gh pr list で読めなかった(${why:-理由の出力なし})。"
        }
        rm -f "$STATE/.gh-err.$$"
    fi
    perl -MJSON::PP -MTime::Local=timegm -e '
        my ($state, $self, $prsf, $mode, $workf) = @ARGV;
        my $J = JSON::PP->new->utf8->canonical;
        sub read_json {
            open(my $fh, "<:raw", $_[0]) or return undef;
            local $/;
            return eval { $J->decode(<$fh> // "") };
        }
        my ($sel, $prs) = (read_json($self), read_json($prsf));
        die "選んだ Issue を読み直せなかった\n" unless ref $sel eq "HASH" && ref $sel->{check} eq "HASH";
        die "gh pr list の出力を JSON の配列として読めなかった\n" unless ref $prs eq "ARRAY";
        open(my $wh, "<:encoding(UTF-8)", $workf) or die "この PC で作業した Issue を読めなかった\n";
        my %work;
        while (my $l = <$wh>) { $work{$1}{$2} = 1 if $l =~ /\A(issue|branch)\t(.+)\n\z/ }
        # draft と同じく、本文の行の頭に Closes #<N> を書いた、マージされた PR を、Issue を閉じる PR とする
        my (%closed, %on_branch);
        for my $p (@$prs) {
            next unless ref $p eq "HASH" && defined $p->{body} && !ref $p->{body};
            my $head = defined $p->{headRefName} && !ref $p->{headRefName} ? $p->{headRefName} : "";
            while ($p->{body} =~ /^Closes #([0-9]+)(?![0-9])/mg) {
                $closed{ $1 + 0 } = 1;
                $on_branch{ $1 + 0 } = 1 if $work{branch}{$head};
            }
        }
        # 上限まで読めたときは、読めなかった PR がありうるので、閉じる PR が無いと決めない
        my $cut = @$prs >= 1000;
        my %out = map { $_ => 1 } @{ $sel->{issues} };
        for my $n (keys %{ $sel->{check} }) {
            next unless $work{issue}{$n} || $on_branch{$n};
            if ($cut || $closed{$n}) {
                $out{$n} = 1;
                next;
            }
            # 閉じてから1時間の中は、GitHub の検索にマージされた PR がまだ載っていないことがあるので、集計しない印を書かない
            my $at = $sel->{check}{$n};
            my ($y, $mo, $d, $h, $mi, $s) = (defined $at && !ref $at ? $at : "") =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d+)?Z\z/ or next;
            next if time - timegm($s, $mi, $h, $d, $mo - 1, $y) < 3600;
            # draft と同じ no-merged-pr の印を書く。draft が錠を持っている Issue には書かない
            my $lock = "$state/locks/issue-$n";
            mkdir "$state/locks";
            mkdir $lock or next;
            my $f = "$state/issues/$n.json";
            my $dd = {};
            if (-e $f) {
                $dd = read_json($f);
                if (ref $dd ne "HASH") { rmdir $lock; next }
            }
            $dd->{skip} = "no-merged-pr";
            $dd->{closed_at} = $at;
            my $tmp = "$f.tmp.$$";
            my $ok = open(my $o, ">:raw", $tmp);
            $ok = print $o $J->encode($dd), "\n" if $ok;
            $ok = close($o) && $ok if $o;
            unlink $tmp unless $ok && rename($tmp, $f);
            rmdir $lock;
        }
        my $o = { issues => [ map { $_ + 0 } sort { $a <=> $b } keys %out ] };
        $o->{recent} = $sel->{recent} if $mode eq "context";
        print $J->encode($o), "\n";
    ' "$STATE" "$STATE/.sel.$$" "$STATE/.prs.$$" "$mode" "$STATE/.recv.$$" 2>"$STATE/.perl-err.$$" || {
        local why
        why=$(tail -n 1 "$STATE/.perl-err.$$" 2>/dev/null)
        rm -f "$STATE/.perl-err.$$" "$STATE/.sel.$$" "$STATE/.prs.$$" "$STATE/.recv.$$"
        fail "まだ出していない Issue を決められなかった(${why:-理由の出力なし})。"
    }
    rm -f "$STATE/.perl-err.$$" "$STATE/.sel.$$" "$STATE/.prs.$$" "$STATE/.recv.$$"
}

cmd_draft() {
    [ $# -eq 1 ] || fail "draft には Issue の番号を1つ渡す。"
    printf '%s' "$1" | grep -Eq '^[1-9][0-9]{0,9}$' && [ "$(printf '%s' "$1" | wc -l | tr -d ' ')" = 0 ] ||
        fail "draft の Issue の番号を、0で始まらない10桁までの数にする。"
    local n=$1 sysc decision kind mc at rc why jobs
    ensure_state
    lock_issue "$n"

    # 1. データのファイルを足したコミットを origin/main から求める。無ければ仕組みが main に入る前なので何もしない
    checked "origin の main を取り込めなかった" perl "$RETRY" git -C "$TOP" fetch -q origin main
    sysc=$(git -C "$TOP" log origin/main --first-parent --diff-filter=A --format=%H -1 -- "$CONFIG_PATH" 2>/dev/null) ||
        fail "origin/main の履歴を読めなかった。"
    [ -n "$sysc" ] || exit 2

    # 一時ファイルの名前は、終わるときの trap から見えるように関数の外の変数に置く
    prs="$STATE/.draft-prs.$$"
    issue="$STATE/.draft-issue.$$"
    list="$STATE/.draft-list.$$"
    trap 'rm -f "$prs" "$issue" "$list"; rmdir "$ISSUE_LOCK" 2>/dev/null' EXIT

    # 出し済みなら、出し済みと書き、一覧の行と案の索引を足し直して終わる。ほかの PC で出した Issue もここで見つかる
    if find_report "$n"; then
        already_reported "$n" "$REPORTED_URL"
        exit 2
    fi

    # 2〜3. PR と Issue を、report.pl の collect_prs と同じ gh のコマンドで読む
    checked "gh で PR の一覧を読めなかった" \
        perl "$RETRY" gh pr list --state all --base main --limit 100000 --json number,state,body,headRefName,mergedAt,mergeCommit --jq "$PR_BODY_JQ" >"$prs"
    checked "gh で Issue $n を読めなかった" perl "$RETRY" gh issue view "$n" --json state,closedAt >"$issue"
    # report.pl の collect_prs と同じ決まりで Issue の PR を選び、判定を「種類 タブ 閉じる PR の mergeCommit タブ closedAt」の1行で出す。
    # 空の欄は - にする(read がタブの続きを1つにまとめるため)
    decision=$(perl -MJSON::PP -e '
        my ($n, $sysc, $pf, $if) = @ARGV;
        my $J = JSON::PP->new->utf8;
        my $load = sub {
            open(my $in, "<:raw", $_[0]) or die "gh の出力を受けたファイルを開けなかった\n";
            local $/;
            my $x = eval { $J->decode(<$in> // "") };
            close $in;
            die "gh の出力を JSON として読めなかった\n" unless ref $x eq $_[1];
            return $x;
        };
        my ($prs, $iss) = ($load->($pf, "ARRAY"), $load->($if, "HASH"));
        my $at = defined $iss->{closedAt} && !ref $iss->{closedAt} && $iss->{closedAt} ne "" ? $iss->{closedAt} : "-";
        my ($system, $last) = (0, undef);
        for my $p (sort { $a->{number} <=> $b->{number} } grep { ref $_ eq "HASH" && defined $_->{number} } @$prs) {
            my $st = $p->{state} // "";
            next unless $st eq "MERGED" || $st eq "CLOSED";
            my $body = defined $p->{body} && !ref $p->{body} ? $p->{body} : "";
            my $closes = $body =~ /^Closes #$n(?![0-9])/m;
            next unless $closes || $body =~ /^Refs: #$n(?![0-9])/m;
            my $mc = ref $p->{mergeCommit} eq "HASH" ? $p->{mergeCommit}{oid} : undef;
            $system = 1 if defined $mc && !ref $mc && $mc eq $sysc;
            next unless $closes && $st eq "MERGED";
            # report.pl と同じく、閉じる PR のマージの時刻を読めなければ先へ進まない。GitHub の時刻は UTC の Z で終わる形なので、
            # report.pl の iso_epoch より狭い形だけを受けて文字列で比べる。違う形が来たら、選び違えないように 1 で終わる
            my $m = $p->{mergedAt};
            die "PR #$p->{number} のマージの時刻を読めなかった\n"
                unless defined $m && !ref $m && $m =~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z/;
            $last = { number => $p->{number}, at => $m, mc => $mc } if !defined $last || $m gt $last->{at};
        }
        die "PR #$last->{number} のマージのコミットを読めなかった\n"
            if defined $last && !(defined $last->{mc} && !ref $last->{mc} && $last->{mc} =~ /\A[0-9a-f]{7,64}\z/);
        my $closed = ($iss->{state} // "") eq "CLOSED";
        if ($system) { print "system-pr\t", (defined $last ? $last->{mc} : "-"), "\t$at\n" }
        elsif (defined $last) { print "ancestor\t$last->{mc}\t$at\n" }
        elsif ($closed) { print "no-merged-pr\t-\t$at\n" }
        else { print "open\t-\t-\n" }
    ' "$n" "$sysc" "$prs" "$issue" 2>"$STATE/.err.$$") || {
        why=$(tail -n 1 "$STATE/.err.$$" 2>/dev/null)
        rm -f "$STATE/.err.$$"
        fail "Issue $n が集計の対象かを、gh から読んだ PR の一覧と Issue で決められなかった(${why:-理由の出力なし})。"
    }
    rm -f "$STATE/.err.$$"
    IFS="$(printf '\t')" read -r kind mc at <<EOF
$decision
EOF
    # 仕組みを入れた Issue と仕組みが入る前の Issue には、集計しない印を書いて終わる。
    # 印があれば pending がその Issue を出さないので、次の会話で集計し直さない
    case "$kind" in
    system-pr)
        edit_issue "$n" skip system-pr "$at"
        exit 2
        ;;
    no-merged-pr)
        edit_issue "$n" skip no-merged-pr "$at"
        exit 2
        ;;
    open) exit 2 ;;
    ancestor)
        # 4. 閉じる PR のうち最後にマージされた PR が、データのファイルを足したコミットの祖先なら、仕組みが入る前の Issue である
        rc=0
        git -C "$TOP" merge-base --is-ancestor "$mc" "$sysc" 2>/dev/null || rc=$?
        case "$rc" in
        0)
            edit_issue "$n" skip before-system "$at"
            exit 2
            ;;
        1) ;;
        *) fail "Issue $n の閉じる PR のコミット $mc が手元に無く、仕組みが入る前の PR かを確かめられなかった。" ;;
        esac
        ;;
    *) fail "Issue $n が集計の対象かを決められなかった。" ;;
    esac

    # 5. ほかの呼び出しが読んでいる記録は、読み終わるのを待ってから続きを読む。
    # 消した worktree の会話も読むように、--repo には worktree でなく本体の作業フォルダ(共通ディレクトリの親)を渡す。
    # 途中までしか抜き出していない記録で集計を作らないように、抜き出しに失敗したら集計を作らない。
    # 抜き出し方の版が上がると全部の記録を読み直すので、同時に読み分けさせる。同時に動く数の上限は extract.pl が決める
    jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null)
    case "$jobs" in '' | *[!0-9]* | 0) jobs=1 ;; esac
    checked "会話の記録を抜き出せなかった" \
        perl "$HERE/extract.pl" --state "$STATE" --all --wait --jobs "$jobs" --repo "$(dirname "$COMMON")"

    # 6. 一覧の過去の行を読み、集計を作って drafts/<N>/ に書く。report.pl は、記録が無ければ 2 で終わる
    checked "gh で一覧の行を読めなかった" github list-read >"$list"
    rc=0
    (cd "$TOP" && perl "$HERE/report.pl" --state "$STATE" --config "$HERE/usage-config.json" --issue "$n" \
        --out "$STATE/drafts/$n" --list "$list") 2>"$STATE/.err.$$" || rc=$?
    why=$(tail -n 1 "$STATE/.err.$$" 2>/dev/null)
    rm -f "$STATE/.err.$$"
    case "$rc" in
    0) ;;
    2)
        # 印を書かないと、会話の始めのたびに知らされ、draft をやり直し続ける
        edit_issue "$n" skip no-records "$at"
        printf 'usage.sh: この PC に Issue #%s の作業の記録が無いので、集計を作らなかった。\n' "$n" >&2
        exit 2
        ;;
    *) fail "Issue $n の集計を作れなかった(${why:-理由の出力なし})。" ;;
    esac

    # 7. 下書きの場所と、過去の行との比べの要約と、見分けられなかった再開の値ごとの回数を1行の JSON で出す
    perl -MJSON::PP -e '
        my ($dir) = @ARGV;
        my $J = JSON::PP->new->utf8->canonical;
        my $load = sub {
            open(my $in, "<:raw", "$dir/$_[0]") or die "下書きの $_[0] を読めなかった\n";
            local $/;
            my $x = eval { $J->decode(<$in> // "") };
            die "下書きの $_[0] を JSON として読めなかった\n" unless ref $x eq "HASH";
            return $x;
        };
        my ($cmp, $unk) = ($load->("compare.json"), $load->("unknown.json"));
        my @values = map { my $v = $_; +{ map { ($_ => $v->{$_}) } qw(name value_text median_text ratio rows) } }
            grep { ref $_ eq "HASH" } @{ ref $cmp->{values} eq "ARRAY" ? $cmp->{values} : [] };
        print $J->encode({ draft => $dir, compare => { past_rows => $cmp->{past_rows}, values => \@values }, unknown => $unk }), "\n";
    ' "$STATE/drafts/$n" 2>"$STATE/.err.$$" || {
        why=$(tail -n 1 "$STATE/.err.$$" 2>/dev/null)
        rm -f "$STATE/.err.$$"
        fail "Issue $n の下書きの要約を出せなかった(${why:-理由の出力なし})。"
    }
    rm -f "$STATE/.err.$$"
}

# GitHub に集計のコメントがあった Issue を手元でも出し済みにし、一覧の行と、まだ索引に無い案を足し直す:
# already_reported <N> <集計のコメントの URL>
# 一覧と案の索引の両方を試してから、どちらかに書けなかったら 1 で終わる。書けなかった印は github.pl が issues/<N>.json に残す
already_reported() {
    local n=$1 bad=''
    edit_issue "$n" reported "$2"
    github list-ensure "$n" >/dev/null 2>"$STATE/.err.$$" || bad="一覧の行($(tail -n 1 "$STATE/.err.$$" 2>/dev/null))"
    if perl -MJSON::PP -e '
        open(my $in, "<:raw", $ARGV[0]) or exit 1;
        local $/;
        my $d = eval { JSON::PP->new->utf8->decode(<$in> // "") };
        exit(ref $d eq "HASH" && ref $d->{proposals_pending} eq "ARRAY" && @{ $d->{proposals_pending} } ? 0 : 1);
    ' "$STATE/issues/$n.json"; then
        github proposals-ensure "$n" >/dev/null 2>"$STATE/.err.$$" ||
            bad="${bad:+$bad、}案の索引($(tail -n 1 "$STATE/.err.$$" 2>/dev/null))"
    fi
    rm -f "$STATE/.err.$$"
    [ -z "$bad" ] || fail "出し済みの Issue $n の、${bad}を GitHub に書けなかった。"
}

# Issue N に集計のコメントがあれば、その URL を REPORTED_URL に置いて 0 を返し、無ければ 1 を返す。確かめられなければ 1 で終わる
REPORTED_URL=
find_report() {
    local rc=0 why
    REPORTED_URL=$(github reported "$1" 2>"$STATE/.err.$$") || rc=$?
    why=$(tail -n 1 "$STATE/.err.$$" 2>/dev/null)
    rm -f "$STATE/.err.$$"
    case "$rc" in
    0) return 0 ;;
    3) return 1 ;;
    *) fail "Issue $1 に集計のコメントがあるかを確かめられなかった(${why:-理由の出力なし})。" ;;
    esac
}

# 所見のファイルに、手元の場所(ホームディレクトリと、C:/Users/ C:\Users\ /Users/ /home/ を含む場所)と、PC のユーザー名と、
# git の user.email の値のどれかがあれば 1 を返す: private_in <所見のファイル>
# \ と / を同じとみなし、大文字と小文字を区別せずに比べる。1文字の値はどの文にも当たるので比べない
private_in() {
    local email
    email=$(git -C "$TOP" config user.email 2>/dev/null) || email=
    perl -e '
        my ($f, @needles) = @ARGV;
        open(my $in, "<:raw", $f) or exit 1;
        local $/;
        (my $t = lc(<$in> // "")) =~ tr{\\}{/};
        exit 1 if $t =~ m{/users/|/home/};
        for my $s (@needles) {
            (my $x = lc $s) =~ tr{\\}{/};
            exit 1 if length $x > 1 && index($t, $x) >= 0;
        }
        exit 0;
    ' "$1" "${HOME-}" "${USERPROFILE-}" "${USER-}" "${USERNAME-}" "${LOGNAME-}" "$(id -un 2>/dev/null)" "$email"
}

cmd_publish() {
    [ $# -eq 3 ] && [ "$2" = --findings ] && [ -n "$3" ] || fail "publish には Issue の番号と、--findings <所見のファイル> を渡す。"
    printf '%s' "$1" | grep -Eq '^[1-9][0-9]{0,9}$' && [ "$(printf '%s' "$1" | wc -l | tr -d ' ')" = 0 ] ||
        fail "publish の Issue の番号を、0で始まらない10桁までの数にする。"
    local n=$1 findings=$3 dir max=3600 limit rc out why result url
    [ -f "$findings" ] && [ -r "$findings" ] || fail "所見のファイル $findings を読めなかった。"
    # github.pl は作業フォルダの最上位で動くので、相対の場所を、呼ばれた場所からの場所にする
    case "$findings" in /* | [A-Za-z]:[\\/]*) ;; *) findings="$PWD/$findings" ;; esac
    private_in "$findings" ||
        fail "所見のファイルに、手元の場所か、PC のユーザー名か、git の user.email の値があるので、GitHub に書かなかった。"
    ensure_state
    lock_issue "$n"

    if find_report "$n"; then
        already_reported "$n" "$REPORTED_URL"
        exit 2
    fi

    # draft は Issue ごとに drafts/<N>/ の1つだけに下書きを書き、Issue を閉じる PR が無ければ書かない。
    # 作ってから上限の時間(60分)を過ぎた下書きは、そのあとの作業を数えていないので出さない。テストだけが KP_USAGE_TEST_DRAFT_MAX_AGE で短くする
    case "${KP_USAGE_TEST_DRAFT_MAX_AGE-}" in '' | *[!0-9]*) ;; *) max=$KP_USAGE_TEST_DRAFT_MAX_AGE ;; esac
    dir="$STATE/drafts/$n"
    rc=0
    perl -e '
        open(my $in, "<", $ARGV[0]) or exit 3;
        my $t = <$in>;
        exit 3 unless defined $t && $t =~ /\A([0-9]{1,12})\n?\z/;
        my $age = time - $1;
        exit($age >= 0 && $age <= $ARGV[1] ? 0 : 4);
    ' "$dir/created_at" "$max" || rc=$?
    if [ $((max % 60)) -eq 0 ]; then limit="$((max / 60))分"; else limit="${max}秒"; fi
    case "$rc" in
    0) ;;
    3) fail "Issue $n の下書きが無い。draft を先に呼ぶ。" ;;
    *) fail "Issue $n の下書きは、作ってから${limit}を過ぎている。draft からやり直す。" ;;
    esac

    rc=0
    out=$(github publish "$n" --draft "$dir" --findings "$findings" 2>"$STATE/.err.$$") || rc=$?
    why=$(tail -n 1 "$STATE/.err.$$" 2>/dev/null)
    rm -f "$STATE/.err.$$"
    [ "$rc" -eq 0 ] || fail "Issue $n に集計のコメントを書けなかった(${why:-理由の出力なし})。"

    # github.pl の出力に、state.json の owner(真なら yes、偽なら no、無ければ unknown)を足す
    result=$(perl -MJSON::PP -e '
        my ($out, $sf) = @ARGV;
        my $J = JSON::PP->new->utf8->canonical;
        my $o = eval { $J->decode($out) };
        die "github.pl の出力を JSON のオブジェクトとして読めなかった\n" unless ref $o eq "HASH";
        my $owner = "unknown";
        if (open(my $in, "<:raw", $sf)) {
            local $/;
            my $s = eval { $J->decode(<$in> // "") };
            $owner = $s->{owner} ? "yes" : "no" if ref $s eq "HASH" && ref $s->{owner} eq "JSON::PP::Boolean";
        }
        print $J->encode({ url => $o->{url}, proposals => $o->{proposals}, owner => $owner, failed => $o->{failed} }), "\n";
    ' "$out" "$STATE/state.json" 2>"$STATE/.err.$$") || {
        why=$(tail -n 1 "$STATE/.err.$$" 2>/dev/null)
        rm -f "$STATE/.err.$$"
        fail "Issue $n に集計のコメントを書いたが、結果を読めなかった(${why:-理由の出力なし})。次の draft が出し済みと書き直す。"
    }
    rm -f "$STATE/.err.$$"
    # 集計のコメントの URL を読めなかったときは出し済みと書かない。次の draft が、GitHub の集計のコメントから URL を書く
    url=$(printf '%s' "$result" | perl -MJSON::PP -e 'local $/; my $u = JSON::PP->new->utf8->decode(<STDIN>)->{url}; print $u if defined $u && !ref $u')
    [ -z "$url" ] || edit_issue "$n" published "$url"
    printf '%s\n' "$result"
}

# 会話の始めのフックが文脈に入れる文の行を出す。gh が失敗するか待つ上限(25秒)を超えたら、何も出さずに 0 で終わる。
# 待つ上限は、.claude/settings.json の SessionStart の usage-hook.sh の timeout(30秒)より短くする。
# 本体を別のプロセスのグループで動かし、上限を超えたら、本体が呼んだ gh ごと止める。テストだけが KP_USAGE_TEST_CONTEXT_TIMEOUT で上限を短くする
cmd_session_context() {
    [ $# -eq 0 ] || fail "session-context は引数を受けない。"
    local sys limit=25
    # 仕組みが main に入った時刻を取れないときは、gh を呼ばずに終わる
    sys=$(system_time 2>/dev/null) || return 0
    [ -n "$sys" ] || return 0
    case "${KP_USAGE_TEST_CONTEXT_TIMEOUT-}" in '' | *[!0-9]*) ;; *) limit=$KP_USAGE_TEST_CONTEXT_TIMEOUT ;; esac
    perl -e '
        my ($limit, @cmd) = @ARGV;
        my $pid = open(my $ph, "-|") // exit 0;
        if (!$pid) {
            setpgrp(0, 0);
            open(STDERR, ">", "/dev/null");
            exec @cmd or exit 1;
        }
        my $out = eval {
            local $SIG{ALRM} = sub { die "timeout\n" };
            alarm $limit;
            my $o = do { local $/; <$ph> };
            my $ok = close $ph;
            alarm 0;
            $ok ? $o : undef;
        };
        if (!defined $out) {
            kill "KILL", -$pid, $pid;
            exit 0;
        }
        # 本体が終わりを待たなかった読み取りが残っていれば止める
        kill "KILL", -$pid;
        print $out;
    ' "$limit" env KP_USAGE_CONTEXT_BODY=1 bash "$HERE/usage.sh" session-context
}

# state.json の owner を、真なら yes、偽なら no、無ければ unknown で出す
owner_state() {
    perl -MJSON::PP -e '
        my $s;
        if (open(my $fh, "<:raw", $ARGV[0])) {
            local $/;
            $s = eval { JSON::PP->new->decode(<$fh> // "") };
        }
        print ref $s eq "HASH" && ref $s->{owner} eq "JSON::PP::Boolean" ? ($s->{owner} ? "yes" : "no") : "unknown";
    ' "$STATE/state.json"
}

# list_checked_until がいまより後の Issue の記録が、1つでもあるかを返す(0 = ある)
has_recent_issue() {
    perl -MJSON::PP -MPOSIX=strftime -e '
        my $dir = "$ARGV[0]/issues";
        my $now = strftime("%Y-%m-%dT%H:%M:%SZ", gmtime);
        opendir(my $dh, $dir) or exit 1;
        for my $f (grep { /\A[0-9]+\.json\z/ } readdir $dh) {
            open(my $fh, "<:raw", "$dir/$f") or next;
            local $/;
            my $t = <$fh> // "";
            next if index($t, "\"list_checked_until\"") < 0;
            my $d = eval { JSON::PP->new->utf8->decode($t) };
            my $u = ref $d eq "HASH" ? $d->{list_checked_until} : undef;
            next unless defined $u && !ref $u;
            # 協定世界時の Z の形でなければ、読む側に倒す
            exit 0 if $u !~ /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/ || $u gt $now;
        }
        exit 1;
    ' "$STATE"
}

# session-context の本体。失敗したら 1 で終わり、cmd_session_context が何も出さない。
# 記録と閉じた Issue が増えても上限に届かないように、GitHub からの読み取りと手元の記録の読み取りを同時に動かし、使うときにだけ終わりを待つ。
# 使わなかった読み取りの失敗は、知らせを止めない
context_body() {
    local sys owner since rows props prs_pid rows_pid="" props_pid=""
    sys=$(system_time) || exit 1
    [ -n "$sys" ] || exit 0
    ensure_state
    # 上限を超えて止められた本体が残した一時ファイルを、ほかの会話の本体が使い終えたころに消す
    find "$STATE" -maxdepth 1 -name '.ctx-*' -mmin +10 -exec rm -f {} + 2>/dev/null
    # 止められた本体の pending_select と、止められた draft と publish が残した一時ファイルも消す。
    # draft は会話の記録を抜き出す間も一時ファイルを持つので、使い終えたとみなすまでを長めの60分にする
    find "$STATE" -maxdepth 1 \( -name '.sel.*' -o -name '.recv.*' -o -name '.prs.*' -o -name '.perl-err.*' -o -name '.gh-err.*' \
        -o -name '.err.*' -o -name '.draft-*' \) -mmin +60 -exec rm -f {} + 2>/dev/null
    trap 'rm -f "$STATE/.ctx-sel.$$" "$STATE/.ctx-none.$$" "$STATE/.ctx-prs.$$" "$STATE/.ctx-rows.$$" "$STATE/.ctx-props.$$"' EXIT
    # 読まなかった一覧と案の代わりに渡す、空の配列
    rows="$STATE/.ctx-none.$$"
    props="$rows"
    printf '[]\n' >"$rows"
    since=$(search_since "$sys") || exit 1
    merged_prs "$since" >"$STATE/.ctx-prs.$$" 2>/dev/null &
    prs_pid=$!
    if has_recent_issue; then
        github list-read >"$STATE/.ctx-rows.$$" 2>/dev/null &
        rows_pid=$!
    fi
    owner=$(owner_state)
    if [ "$owner" != no ]; then
        github proposals-open >"$STATE/.ctx-props.$$" 2>/dev/null &
        props_pid=$!
    fi
    pending_select "$sys" context >"$STATE/.ctx-sel.$$" || exit 1
    if ! grep -q '"recent":\[\]' "$STATE/.ctx-sel.$$"; then
        rows="$STATE/.ctx-rows.$$"
        if [ -n "$rows_pid" ]; then
            wait "$rows_pid" || exit 1
        else
            # 調べたあとに、ほかの会話が集計を出した
            github list-read >"$rows" || exit 1
        fi
    fi
    if [ -n "$props_pid" ]; then
        props="$STATE/.ctx-props.$$"
        wait "$props_pid" || exit 1
    fi
    perl -MJSON::PP -e '
        my ($state, $self, $rowsf, $owner, $propsf) = @ARGV;
        my $J = JSON::PP->new->utf8->canonical;
        sub read_json {
            open(my $fh, "<:raw", $_[0]) or return undef;
            local $/;
            return eval { $J->decode(<$fh> // "") };
        }
        my ($sel, $rows, $props) = map { read_json($_) } $self, $rowsf, $propsf;
        exit 1 unless ref $sel eq "HASH" && ref $rows eq "ARRAY" && ref $props eq "ARRAY";
        my %listed = map { ref $_ eq "HASH" && defined $_->{issue} ? ($_->{issue} => 1) : () } @$rows;
        my %issues = map { $_ => 1 } @{ $sel->{issues} };
        # 一覧に行が無い、出してから7日の間の Issue に、list_pending を書き直す
        for my $n (@{ $sel->{recent} }) {
            next if $listed{$n};
            my $f = "$state/issues/$n.json";
            my $d = read_json($f);
            exit 1 unless ref $d eq "HASH";
            $d->{list_pending} = JSON::PP::true;
            my $tmp = "$f.tmp.$$";
            open(my $o, ">:raw", $tmp) or exit 1;
            my $ok = print $o $J->encode($d), "\n";
            $ok = close($o) && $ok;
            if (!($ok && rename($tmp, $f))) { unlink $tmp; exit 1 }
            $issues{$n} = 1;
        }
        for my $n (sort { $a <=> $b } keys %issues) {
            my $st = read_json("$state/issues/$n.json");
            if (ref $st eq "HASH" && defined $st->{reported_at}) {
                print "[usage] Issue #$n の集計は GitHub に出したが、一覧か案の索引への書き込みが残っている。usage-report のスキルの『次の会話で出すとき』の手順で書き足す。\n";
            } else {
                print "[usage] Issue #$n を閉じる PR がマージされ、集計がまだ GitHub に出ていない。usage-report のスキルの『次の会話で出すとき』の手順で出す。\n";
            }
        }
        my @open = grep { ref $_ eq "HASH" && defined $_->{id} && defined $_->{issue} } @$props;
        if ($owner eq "yes") {
            print "[usage] 会話の相手: 所有者\n";
            print "[usage] まだ起票していない直す案がある: ", join("、", map { "$_->{id}（Issue #$_->{issue}）" } @open),
                "。usage-report のスキルの『案を起票するとき』の手順で、所有者に尋ねずに案ごとに起票する。\n" if @open;
        } elsif ($owner eq "unknown" && @open) {
            print "[usage] この PC で Claude と話す人が所有者かどうかが、まだ決まっていない。usage-report のスキルの『所有者かを尋ねるとき』の手順で尋ねる。\n";
        }
    ' "$STATE" "$STATE/.ctx-sel.$$" "$rows" "$owner" "$props" || exit 1
}

cmd_proposals() {
    [ $# -eq 0 ] || fail "proposals は引数を受けない。"
    github proposals-open
}

cmd_proposal() {
    [ $# -eq 2 ] || fail "proposal には案の ID と、filed か declined を渡す。"
    # github.pl の proposal_id と同じ形(0で始まらない10桁までの数と、0で始まらない6桁までの数を - でつなぐ)だけを受ける
    printf '%s' "$1" | grep -Eq '^[1-9][0-9]{0,9}-[1-9][0-9]{0,5}$' && [ "$(printf '%s' "$1" | wc -l | tr -d ' ')" = 0 ] ||
        fail "proposal の案の ID を <Issue の番号>-<番号> の形にする。"
    case "$2" in filed | declined) ;; *) fail "proposal の答えを filed か declined にする。" ;; esac
    # github.pl proposal-remove は、案の索引と、その Issue の issues/<N>.json の proposals_pending の両方から外す
    github proposal-remove "$1"
}

cmd_owner() {
    [ $# -eq 1 ] || fail "owner には yes か no を渡す。"
    case "$1" in yes | no) ;; *) fail "owner の答えを yes か no にする。" ;; esac
    ensure_state
    # 読み直してから owner の欄だけを替え、一時ファイルに書いてから名前を替えて置き換える
    perl -MJSON::PP -e '
        my ($f, $v) = @ARGV;
        my $J = JSON::PP->new->utf8->canonical;
        my $d = {};
        # ファイルがあるのに開けないときと、JSON のオブジェクトとして読めないときは、ほかの欄(list_issue)を失わないように書かない
        if (-e $f) {
            open(my $in, "<:raw", $f) or exit 1;
            local $/;
            my $x = eval { $J->decode(<$in> // "") };
            close $in;
            exit 1 unless ref $x eq "HASH";
            $d = $x;
        }
        $d->{owner} = $v eq "yes" ? JSON::PP::true : JSON::PP::false;
        my $tmp = "$f.tmp.$$";
        open(my $o, ">:raw", $tmp) or exit 1;
        my $ok = print $o $J->encode($d), "\n";
        $ok = close($o) && $ok;
        exit 0 if $ok && rename($tmp, $f);
        unlink $tmp;
        exit 1;
    ' "$STATE/state.json" "$1" || fail "$STATE/state.json に owner を書けなかった。"
}

set -- "${ARGS[@]}"
cmd=$1
shift
case "$cmd" in
mark) cmd_mark "$@" ;;
pending) cmd_pending "$@" ;;
draft) cmd_draft "$@" ;;
publish) cmd_publish "$@" ;;
proposals) cmd_proposals "$@" ;;
proposal) cmd_proposal "$@" ;;
owner) cmd_owner "$@" ;;
session-context) if [ -n "${KP_USAGE_CONTEXT_BODY-}" ]; then context_body "$@"; else cmd_session_context "$@"; fi ;;
*) fail "知らないサブコマンド $cmd を受けた。サブコマンドを mark・pending・draft・publish・proposals・proposal・owner・session-context のどれかにする。" ;;
esac
