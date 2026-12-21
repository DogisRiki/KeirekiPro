#!/bin/bash
# =====================================================================
# Stop hook: 所有者への同じ依頼と、答えを待っている同じ問いを、もう一度書かないようにする
#
# 返答を終えるとき、Claude の最後の返事(入力の last_assistant_message)を、前の返答の最後の返事と比べる。
# 同じ依頼か同じ問いがあれば、停止を止めて書き直させる(exit 2)。
#
# 比べる相手は会話の記録(入力の transcript_path)から読む。
#   - 依頼: 裏で動かしたコマンドや補助役の終わりの通知で始まった返答だけを調べ、所有者の最後の入力より
#     あとの、前の返答ごとの最後の返事と比べる。所有者の入力で始まった返答と、途中で所有者の入力が
#     届いた返答は調べない。所有者が手順を聞き直したときに、同じ手順をもう一度書けるようにするためである。
#   - 問い: 依頼と同じ前の返答の最後の返事に加えて、所有者の入力で始まった返答では、その入力の直前の
#     最後の返事とも比べる。所有者が答えの代わりに別のことを頼んだあとの返事でも、問いを全文で
#     書き直さないようにするためである。途中で所有者の入力が届いた返答は調べない。
#   - 比べるのは、前の返答ごとの最後の返事だけである。所有者の画面に残るのは最後の返事で、
#     途中の文にだけ書いた依頼は、最後の返事に書き直さないと所有者に見えないためである。
#
# 同じ依頼の見分け方: 返事を文ごとに分け、依頼の文(「〜してください」など)と、番号付きの手順と、
# コードブロックの行を取り出す。そのうち前の返事の依頼にもある文が、字数で半分以上なら同じ依頼とみなす。
# 前の依頼にもある文とは、続いた2文字の組の8割以上と、文の中の数字のすべてが、前の依頼に出てくる文である。
# 言い回しを変えた繰り返しと、3つの手順を1文に縮めた繰り返しを見つけ、番号の違う別の依頼
# (別の PR の承認など)を通すためである。
#
# 同じ問いの見分け方: 最後の返事と前の返事がどちらも所有者に決めてもらう問いの返事なら、前の返事から
# 問いのまとまりを取り出す。最後の返事が問いの返事でないときは調べない。所有者が問いに答えたあとに、
# 決まったことを書く返事を止めないためである。
# 問いの返事かどうかは、見出しの語と、最後のまとまりの文の形(「〜ですか」「よければ」「推奨」など)で決める。
# 問いのまとまりは、「問い」か「決めて」を含む最初の見出しから後ろで、その見出しが無ければ最後のまとまりである。
# 最後の返事の文のうち、問いのまとまりにもある文(見分け方は依頼と同じ)が、問いのまとまりの字数の
# 3分の1以上で、40字以上なら同じ問いとみなす。問いが2つあるときに1つだけを書き直す返事も見つけるためである。
# 問いが何についての問いかを書いた1行は、問いの文と言い回しが違うので通る。
# 最後の返事が問いの返事のときは、依頼の繰り返しは調べない。問いの返事の依頼は、答えを求める依頼だからである。
#
# 1つの返答で止めるのは1回だけにする。PR の承認が外れてもう一度頼むときのように、所有者が依頼を
# 済ませたあとで同じ依頼がまた要るときと、所有者が問いをもう一度見せるよう頼んだときと書き直すよう頼んだときに、Claude が
# 理由を添えて書けるようにするためである。
# 記録を読めないときは通す。
#
# 決まりの本文: .kiro/settings/rules/owner-writing.md の
#   「結論を返事の最初に書き、所有者への作業の依頼を返事の一番最後に1回だけ書く」と
#   「問いのあとに返事を続けるときは、最後の返事に、待っている問いが何についての問いかを1行で書く」
# 前提: bash と perl(JSON::PP)。jqには依存しない。
# =====================================================================
set -u

# shellcheck source=.claude/hooks/hook-json.sh
. "$(dirname "$0")/hook-json.sh"

message=$(extract last_assistant_message)
transcript=$(extract transcript_path)
transcript=${transcript//\\//}
[ -n "$message" ] && [ -n "$transcript" ] && [ -f "$transcript" ] || exit 0

report=$(printf '%s' "$message" | perl -CSD -Mutf8 -MJSON::PP -e '
    my ($file) = @ARGV;
    my $message = do { local $/; <STDIN> };
    my $tag = "[repeated-request]";
    my $json = JSON::PP->new->utf8;

    # 記録のうち、入力と Claude の文の行だけを残す。道具の結果の行は読まない
    open my $fh, "<:raw", $file or exit 0;
    my @rows;
    while (my $line = <$fh>) {
        next if index($line, "\"type\":\"api-request-blob\"") >= 0;
        if (index($line, "\"type\":\"user\"") >= 0) {
            next if index($line, "\"type\":\"tool_result\"") >= 0;
        } elsif (index($line, "\"type\":\"assistant\"") >= 0) {
            next if index($line, "\"type\":\"text\"") < 0;
        } elsif (index($line, "\"type\":\"queued_command\"") < 0) {
            next;
        }
        push @rows, $line;
    }
    close $fh;

    sub text_of {
        my ($c) = @_;
        return "" unless defined $c;
        return $c unless ref $c;
        return "" unless ref $c eq "ARRAY";
        return join "\n", map { $_->{text} // "" } grep { ref $_ eq "HASH" && ($_->{type} // "") eq "text" } @$c;
    }

    # 入力が通知かどうか。記録に出どころの欄が無いときは、文の始まりで見分ける
    sub from_owner {
        my ($origin, $text) = @_;
        return ($origin->{kind} // "") eq "human" if ref $origin eq "HASH";
        return $text !~ /\A\s*(?:<task-notification>|(?:Another Claude session sent a message:\s*)?<agent-message from=")/;
    }

    # 記録を後ろから読む。今の返答の始まりまで戻り、続けて所有者の入力まで戻って、
    # 間にある返答ごとの最後の返事を @earlier に集める。今の返答が所有者の入力で始まったときは、
    # その入力の直前の最後の返事を @before_owner に入れる(問いだけと比べる)
    my ($in_current, $blocks, $need_last, $owner_turn, @earlier, @before_owner) = (1, 0, 0, 0);
    while (defined(my $line = pop @rows)) {
        my $d = eval { $json->decode($line) };
        next unless ref $d eq "HASH" && !$d->{isSidechain};
        my $type = $d->{type} // "";
        if ($type eq "assistant") {
            next if $in_current || !$need_last;
            my $text = text_of(ref $d->{message} eq "HASH" ? $d->{message}{content} : undef);
            next unless $text =~ /\S/;
            if ($owner_turn) {
                push @before_owner, $text;
                last;
            }
            push @earlier, $text;
            $need_last = 0;
        } elsif ($type eq "attachment") {
            my $a = $d->{attachment};
            next unless ref $a eq "HASH" && ($a->{type} // "") eq "queued_command";
            next if ($a->{commandMode} // "prompt") ne "prompt";
            last if from_owner($a->{origin}, text_of($a->{prompt}));
        } elsif ($type eq "user") {
            next if $d->{isCompactSummary};
            my $text = text_of(ref $d->{message} eq "HASH" ? $d->{message}{content} : undef);
            if ($d->{isMeta}) {
                # 補助役が仕事を返した報告は、isMeta の行で届く。この行も、通知として返答の始まりに数える
                if ($text =~ /\AAnother Claude session sent a message:\s*<agent-message from="/) {
                    ($in_current, $need_last) = (0, 1);
                    next;
                }
                $blocks++ if $in_current && $text =~ /\AStop hook feedback:/ && index($text, $tag) >= 0;
                next;
            }
            if (from_owner($d->{origin}, $text)) {
                last unless $in_current;
                ($in_current, $need_last, $owner_turn) = (0, 1, 1);
                next;
            }
            ($in_current, $need_last) = (0, 1);
        }
    }
    exit 0 if $blocks || (!@earlier && !@before_owner);

    # 「してほしいことはありません」は依頼ではないので除く
    my $ask = qr/(?:て|で)ください|(?:て|で)ほしい(?!ことは(?:あり|な))|お願い(?:いた)?します/;

    # 返事を文に分ける。文ごとに、比べる文字、数字、種類(依頼の文 ask、手順 step、ほか other)を持つ
    sub units {
        my ($text) = @_;
        $text =~ s/\r\n?/\n/g;
        my (@units, $fence);
        for my $line (split /\n/, $text) {
            if ($line =~ /^\s*(`{3,}|~{3,})/) {
                my $mark = substr($1, 0, 1);
                if (!defined $fence) { $fence = $mark } elsif ($fence eq $mark) { undef $fence }
                next;
            }
            my $numbered = $line =~ s/^[\s>]*\d+[.)]\s+//;
            # 行の頭の記号と、「**お願い**:」のような太字の名札を外す
            $line =~ s/^[\s>]*(?:[-*+]\s+|#+\s+)?(?:\*\*[^*]+\*\*\s*[::]\s*)?// unless defined $fence;
            for my $s (defined $fence ? ($line) : split /(?<=。)/, $line) {
                my @digits = $s =~ /\d+/g;
                $s =~ s/\]\([^)\s]*\)/]/g;
                $s =~ s/[\s*`\[\]「」。、,.!!::]//g;
                next if length($s) < 8;
                my %pairs;
                $pairs{substr $s, $_, 2} = 1 for 0 .. length($s) - 2;
                push @units, {
                    len => length $s, digits => \@digits, pairs => \%pairs,
                    kind => $s =~ $ask ? "ask" : defined $fence || $numbered ? "step" : "other",
                };
            }
        }
        return @units;
    }

    # 文が、前の返事の依頼の中にもあるか。$pairs と $digits は、前の返事の依頼に出てくる2文字の組と数字である
    sub seen {
        my ($u, $pairs, $digits) = @_;
        return 0 if grep { !$digits->{$_} } @{ $u->{digits} };
        my @all = keys %{ $u->{pairs} };
        return 10 * (grep { $pairs->{$_} } @all) >= 8 * @all;
    }

    # 返事の最後のまとまりを返す。最後のまとまりは、最後の見出しか、行の頭の太字から後ろである
    sub last_block {
        my ($text) = @_;
        my $head = qr/^(?:#{1,6}\s+|\*\*[^*\n]+\*\*)/m;
        my $start = 0;
        $start = $-[0] while $text =~ /$head/g;
        return substr($text, $start);
    }

    # 所有者に決めてもらう問いの返事か
    sub is_question {
        my ($text) = @_;
        return 1 if $text =~ /^(?:#{1,6}\s+|\*\*)[^\n]*(?:問い|決めて)/m;
        return last_block($text) =~ /か[。??]|[??]\s*$|よければ|推奨|決めて|選んで/m;
    }

    # 問いの返事から、問いのまとまりを取り出す。「問い」か「決めて」を含む最初の見出しから後ろで、
    # その見出しが無ければ最後のまとまりである
    sub question_part {
        my ($text) = @_;
        return substr($text, $-[0]) if $text =~ /^(?:#{1,6}\s+|\*\*)[^\n]*(?:問い|決めて)/m;
        return last_block($text);
    }

    $message =~ s/\r\n?/\n/g;

    # 答えを待っている問いを、全文でもう一度書いていないか
    my @mine = units($message);
    my @asked = is_question($message) ? grep { is_question($_) } @earlier, @before_owner : ();
    for my $before (@asked) {
        (my $part = $before) =~ s/\r\n?/\n/g;
        my (%pairs, %digits);
        my $size = 0;
        for my $u (units(question_part($part))) {
            $pairs{$_} = 1 for keys %{ $u->{pairs} };
            $digits{$_} = 1 for @{ $u->{digits} };
            $size += $u->{len};
        }
        my $repeated = 0;
        for my $u (@mine) {
            $repeated += $u->{len} if seen($u, \%pairs, \%digits);
        }
        next if $repeated < 40 || $repeated * 3 < $size;
        print "$tag この返事に、前の返事で所有者に出した問いと同じ問いがある。所有者は、その問いにまだ答えていない。\n"
            . "この返事を、問いの全文と選べる答えと推奨を消して書き直す。返事の終わりには、答えを待っている問いが何についての問いかを1行だけ書く。"
            . "たとえば「Issue 1281 の2つの問いへの答えを、上の返事で待っています。1つは起票のあとに画面に出す中身、もう1つはセキュリティの穴を起票するかです。」のように書く。"
            . "書き直したことと、フックのことは書かない。\n"
            . "問いを全文で書いてよいのは、所有者が問いをもう一度見せるよう頼んだときか書き直すよう頼んだときと、問いの中身が変わったときだけである。そのときは、頼まれたことか変わったことを1行添えて書く。所有者が問いについて尋ねただけのときは、尋ねられたことに答え、問いは1行で挙げる。\n"
            . "ほかのフックが返事を全文でもう一度書くよう求めていても、答えを待っている問いは全文で書かない。前の問いが、所有者の画面に残っているためである。\n"
            . "決まりの本文は .kiro/settings/rules/owner-writing.md の"
            . "「問いのあとに返事を続けるときは、最後の返事に、待っている問いが何についての問いかを1行で書く」にある。\n";
        exit 0;
    }

    exit 0 if !@earlier || is_question($message);
    my @request = grep { $_->{kind} ne "other" } units($message);
    exit 0 unless grep { $_->{kind} eq "ask" } @request;
    my $total = 0;
    $total += $_->{len} for @request;

    for my $before (@earlier) {
        my (%pairs, %digits);
        for my $u (grep { $_->{kind} ne "other" } units($before)) {
            $pairs{$_} = 1 for keys %{ $u->{pairs} };
            $digits{$_} = 1 for @{ $u->{digits} };
        }
        my $repeated = 0;
        for my $u (@request) {
            $repeated += $u->{len} if seen($u, \%pairs, \%digits);
        }
        next if $repeated * 2 < $total;
        print "$tag この返事に、前の返事に書いた所有者への依頼と同じ依頼がある。所有者は、前の返事のあとに何も書いていない。\n"
            . "この返事を、依頼と手順を消して書き直す。所有者がすることが変わっていなければ、裏の作業で終わったことだけを1行か2行で書く。書き直したことと、フックのことは書かない。\n"
            . "依頼を書いてよいのは、所有者が前の依頼を済ませたあとで同じ依頼がまた要るようになったときと、所有者がすることが変わったときだけである。そのときは、理由か変わったことを添えて書く。\n"
            . "ほかのフックが返事を全文でもう一度書くよう求めていても、済んでいない依頼は書かない。前の依頼が、所有者の画面に残っているためである。\n"
            . "決まりの本文は .kiro/settings/rules/owner-writing.md の"
            . "「結論を返事の最初に書き、所有者への作業の依頼を返事の一番最後に1回だけ書く」にある。\n";
        last;
    }
' "$transcript")

[ -n "$report" ] || exit 0
printf '%s\n' "$report" >&2
exit 2
