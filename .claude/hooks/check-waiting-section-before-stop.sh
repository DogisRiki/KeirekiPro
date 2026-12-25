#!/bin/bash
# =====================================================================
# Stop hook: 所有者を待っているセッションが、サイドバーのセクションに入っているかを確認する
#
# Claude は、所有者の回答か画面の確認を待って返答を終了する前に、自分のセッションを、サイドバーの
# 「回答待ち」か「画面の確認待ち」のセクションに移動する。待つことが無くなったら、元の一覧に移動する。
# このフックは、移動を忘れたときに、返答の終了を1回だけブロックする(exit 2)。ブロックするのは次の2つである。
#   - 最後の返事が所有者への質問で終わっているか、wrap_up の質問を表示したのに、セクションに入っていない
#   - 最後の返事が所有者に何も求めていないのに、2つのセクションのどちらかに入ったままである
#
# セクションに入っているかは、会話の記録(入力の transcript_path)に残る、Claude が自分のセッションを
# 移動したツールの呼び出しで判定する。セッションの現在の場所を返すツールは Claude だけが呼べて、
# フックからは呼べないためである。所有者がサイドバーで移動したことは、記録に残らないので分からない。
#
# 質問の判定は、ブロックする条件ごとに広さを変える。
#   - セクションに入っていないとき: 回答を求める文だけを質問とする。「着手するときは次のコマンドを実行して
#     ください」や「PR を承認してください」で終わる返事は、セッションが回答を待っていないので含めない。
#     承認を待っている PR は、/waiting の一覧に PR として表示される
#   - セクションに入ったままのとき: 作業の依頼と承認の依頼も、待っていることに含める
#
# 1つの返答でブロックするのは1回だけにする。質問の判定が誤っていたときに、Claude が返答を終了できるようにする
# ためである。
# デスクトップアプリ以外で開いたセッション(ターミナルなど)と、記録を読めないときは通す。
#
# 移動の手順: .claude/skills/waiting/move-session.md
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
    my $tag = "[waiting-section]";
    my $json = JSON::PP->new->utf8;
    my %names = map { $_ => 1 } "回答待ち", "画面の確認待ち";

    # waiting_ids: 2つのセクションの id。place: 自分のセッションの移動先(元の一覧なら空)
    my ($desktop, $place, $blocked, $asked, %waiting_ids, %creating, %moving) = (0, "", 0, 0);

    # 記録は100MBを超えることがあるので、JSON として読む行を、文字列の検索で先に絞る
    open my $fh, "<:raw", $file or exit 0;
    while (my $line = <$fh>) {
        next if index($line, "\"type\":\"api-request-") >= 0 && $line =~ /\A\{"type":"api-request-/;
        my $user = index($line, "\"type\":\"user\"") >= 0;
        next unless $user || index($line, "\"type\":\"assistant\"") >= 0;
        $desktop = index($line, "\"entrypoint\":\"claude-desktop\"") >= 0 if index($line, "\"entrypoint\":\"") >= 0;
        if ($user && index($line, "\"type\":\"tool_result\"") >= 0) {
            next unless grep { index($line, $_) >= 0 } keys %creating, keys %moving;
        } elsif (!$user) {
            next unless $line =~ /"name":"mcp__ccd_(?:sidebar__(?:create_section|move_sessions)|turn__wrap_up)"/;
        }
        my $d = eval { $json->decode($line) };
        next unless ref $d eq "HASH" && !$d->{isSidechain};
        my $content = ref $d->{message} eq "HASH" ? $d->{message}{content} : undef;
        my @parts = ref $content eq "ARRAY" ? grep { ref $_ eq "HASH" } @$content : ();

        if (($d->{type} // "") eq "assistant") {
            for my $p (grep { ($_->{type} // "") eq "tool_use" && ref $_->{input} eq "HASH" } @parts) {
                my ($name, $id, $in) = ($p->{name} // "", $p->{id} // "", $p->{input});
                if ($name eq "mcp__ccd_sidebar__create_section") {
                    $creating{$id} = 1 if $names{ $in->{name} // "" };
                } elsif ($name eq "mcp__ccd_sidebar__move_sessions") {
                    next unless ref $in->{session_ids} eq "ARRAY" && grep { ($_ // "") eq "self" } @{ $in->{session_ids} };
                    my $to = $in->{section_id} // $in->{group_id} // "";
                    $moving{$id} = $place;
                    $place = $to eq "sessions" ? "" : $to;
                } elsif ($name eq "mcp__ccd_turn__wrap_up") {
                    # アーカイブするかの質問は、作業が完了したセッションに表示されるので、待っていることに含めない
                    my @actions = ref $in->{actions} eq "ARRAY" ? grep { ref $_ eq "HASH" } @{ $in->{actions} } : ();
                    $asked = ($in->{ask} // "") =~ /\S/ && !grep { ($_->{action} // "") eq "archive" } @actions;
                }
            }
            next;
        }
        next unless ($d->{type} // "") eq "user";

        my @results = grep { ($_->{type} // "") eq "tool_result" } @parts;
        for my $r (@results) {
            my $id = $r->{tool_use_id} // "";
            if (exists $moving{$id}) {
                my $before = delete $moving{$id};
                $place = $before if $r->{is_error};
            } elsif (delete $creating{$id}) {
                my $text = ref $r->{content} eq "ARRAY"
                    ? join("", map { ref $_ eq "HASH" ? $_->{text} // "" : "" } @{ $r->{content} })
                    : $r->{content} // "";
                $waiting_ids{$1} = 1 if $text =~ /"id"\s*:\s*"([^"]+)"/;
            }
        }
        next if @results || $d->{isCompactSummary};
        my $text = ref $content ? join("\n", map { $_->{text} // "" } @parts) : $content // "";
        if ($d->{isMeta}) {
            $blocked = 1 if $text =~ /\AStop hook feedback:/ && index($text, $tag) >= 0;
            next;
        }
        ($blocked, $asked) = (0, 0);
    }
    close $fh;
    exit 0 if !$desktop || $blocked;

    $message =~ s/\r\n?/\n/g;
    $message =~ s/^\s*(`{3,}|~{3,}).*?^\s*\1[^\n]*$//gms;

    # 最後のまとまりは、最後の見出しか、行の頭の太字から後ろである。質問は返事の最後に書くルールなので、
    # 途中の説明の文にある「〜か。」を質問と判定しないように、最後のまとまりだけを読む
    my $start = 0;
    $start = $-[0] while $message =~ /^(?:#{1,6}\s+|\*\*[^*\n]+\*\*)/gm;
    my $last = substr($message, $start);

    # \x{FF1F} は全角の疑問符である
    my $question = $asked
        || $message =~ /^(?:#{1,6}\s+|\*\*)[^\n]*(?:質問|ご判断|決めて)/m
        || $last =~ /か[。?\x{FF1F}]|[?\x{FF1F}]\s*$|お待ちして|(?:回答|返事|答え)を[^\n。]*待|ご回答|ご返信|ご返事|お返事|返事(?:を|して)|ご了承|答えてください|(?:ここ|チャット)に[^\n。]*書いてください|と(?:書いて|返して|入力して|返信して)ください/m
        # PR の画面で「Approve」を選ぶ依頼は、承認の依頼なので質問に含めない。
        # 直後が閉じかっこの文は、画面の文言などの引用なので含めない
        || $last =~ /(?:教えて|決めて|知らせて|お知らせ|聞かせて?|伝えて|お選び|(?<!「Approve」を)選んで)(?:ください|いただきたい)(?!。?」)/;
    my $request = $question
        || $last =~ /(?:ください|お願い(?:いた|)します|いただきたい)(?!。?」)|承認(?:を待|待ち|が必要|をお願い|されたら)|確認待ち/;

    if ($question && !$waiting_ids{$place}) {
        print "$tag この返事は所有者の回答か確認を待っているが、このセッションは、サイドバーの「回答待ち」にも「画面の確認待ち」にも入っていない。\n"
            . ".claude/skills/waiting/move-session.md の「待つ前に移動する」のとおりに、このセッションを移動する。\n"
            . "移動したら、質問を全文で書き直さず、回答を待っている質問が何についての質問かを1行で書いて、返答を終了する。移動したことと、フックのことは書かない。\n"
            . "所有者を待っていないときは、移動せずに、同じ返事の要点を1行か2行で書いて、返答を終了する。\n";
    } elsif (!$request && $waiting_ids{$place}) {
        print "$tag この返事は所有者に何も求めていないが、このセッションは、サイドバーの「回答待ち」か「画面の確認待ち」に入ったままである。\n"
            . "待っていることが無ければ、.claude/skills/waiting/move-session.md の「元の一覧に移動する」のとおりに移動し、同じ返事の要点を1行か2行で書いて、返答を終了する。\n"
            . "まだ待っているときは、移動せずに、何についての回答か確認を待っているかを1行で書いて、返答を終了する。どちらのときも、フックのことは書かない。\n";
    }
' "$transcript")

[ -n "$report" ] || exit 0
printf '%s\n' "$report" >&2
exit 2
