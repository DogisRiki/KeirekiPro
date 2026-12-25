#!/bin/bash
# =====================================================================
# Stop hook: 所有者に打ってもらうコマンドの書き方を確かめる
#
# Claude の最後の返事(入力の last_assistant_message)のうち、シェルの言語の名前を付けた
# コードブロックを調べ、次のどちらかを見つけたら停止を止めて書き直させる(exit 2)。
#   1. 場所を移したままにするコマンド: cd・chdir・Set-Location・sl・pushd・Push-Location で、
#      コマンドが終わったあとも所有者のシェルの今の場所を変えたままにするもの。
#      PowerShell のブロックは「finally { Pop-Location }」があれば通す。
#      bash の仲間のブロックは、丸括弧の中の cd(別のシェルで動く)を通す。
#      PowerShell の丸括弧と & { } は場所を戻さないので、PowerShell のブロックでは通さない。
#   2. シェルのコードブロックが2つ以上ある: 続けて打つコマンドを分けて書いたおそれがある。
#      所有者が前の出力を見て次を打つかを決めるときは分けてよいので、
#      Stop フックからの続き(stop_hook_active)のときは、この検査をしない。
# 決まりの本文: .kiro/settings/rules/owner-writing.md の
#   「所有者に実行してもらうコマンドは、コードブロックに書き、続けて実行するシェルのコマンドは1つにつなぐ」と
#   「所有者に実行してもらうコマンドで、シェルの現在の場所を変更したままにしない」
# 引用(行の頭が「>」)の中のコードブロックは、決まりの例として見ないので調べない。
# 前提: bash と perl(JSON::PP)。jqには依存しない。
# =====================================================================
set -u

# shellcheck source=.claude/hooks/hook-json.sh
. "$(dirname "$0")/hook-json.sh"

message=$(extract last_assistant_message)
[ -n "$message" ] || exit 0

check_split=1
case "$(extract_bool stop_hook_active)" in
    true | 1) check_split=0 ;;
esac

report=$(printf '%s' "$message" | perl -CSD -Mutf8 -e '
    my $check_split = shift;
    local $/;
    my $text = <STDIN>;
    $text =~ s/\r\n?/\n/g;

    my %pwsh = map { $_ => 1 } qw(powershell pwsh ps1 ps);
    my %posix = map { $_ => 1 } qw(bash sh shell zsh console);
    my %cmd = map { $_ => 1 } qw(cmd bat batch);

    # コードブロックを取り出す。開きの柵と同じ文字で、同じ長さ以上の柵で閉じる
    my @blocks;
    my ($fence, $lang, $body);
    for my $line (split /\n/, $text, -1) {
        if (!defined $fence) {
            if ($line =~ /^ {0,3}(`{3,}|~{3,})\s*([^\s`]*)/) {
                ($fence, $lang, $body) = ($1, lc $2, "");
            }
            next;
        }
        my $c = substr($fence, 0, 1);
        if ($line =~ /^ {0,3}(\Q$c\E{3,})\s*$/ && length($1) >= length($fence)) {
            push @blocks, [$lang, $body];
            undef $fence;
            next;
        }
        $body .= "$line\n";
    }

    my @shell = grep { $pwsh{$_->[0]} || $posix{$_->[0]} || $cmd{$_->[0]} } @blocks;
    my @out;

    my $moves = 0;
    for my $b (@shell) {
        my ($l, $s) = @$b;
        next if $pwsh{$l} && $s =~ /finally\s*\{\s*Pop-Location\b/i;
        while ($s =~ /(^|[;&|({\n])[ \t]*(cd|chdir|set-location|sl|pushd|push-location)(?=[ \t;]|$)/gim) {
            next if $posix{$l} && $1 eq "(";
            $moves++;
        }
    }
    if ($moves) {
        push @out, "所有者に打ってもらうコマンドに、所有者のシェルの今の場所を変えたままにするコマンド(cd・Set-Location・Push-Location など)がある。"
            . "フォルダを受け取るコマンドにはフォルダを渡し(git -C <フォルダ> など)、場所を移さずに書き直す。"
            . "場所を移すしかないときは、PowerShell では「Push-Location <フォルダ>; try { <コマンド> } finally { Pop-Location }」、"
            . "bash では「( cd <フォルダ> && <コマンド> )」の形にする。"
            . "PowerShell の丸括弧と & { } は場所を戻さない。最後に cd で戻る形は、途中で失敗すると戻らないので使わない。";
    }

    if ($check_split && @shell >= 2) {
        push @out, "シェルの言語の名前を付けたコードブロックが " . scalar(@shell) . " 個ある。"
            . "所有者に続けて打ってもらうコマンドなら、&& でつないで1つのコードブロックに書き直す。"
            . "Claude デスクトップアプリの指示がブロックを分けるよう書いていても、この決まりに従う。"
            . "所有者が前のコマンドの出力を見て次を打つかを決めるときと、所有者に打ってもらうコマンドではないときは、分けたままでよい。";
    }

    exit 0 unless @out;
    print join("\n", @out), "\n";
    print "所有者は最後の返事しか見ないことがあるので、書き直しが要らないときも、返事を全文でもう一度書く。"
        . "決まりの本文は .kiro/settings/rules/owner-writing.md にある。\n";
' "$check_split")

[ -n "$report" ] || exit 0
printf '%s\n' "$report" >&2
exit 2
