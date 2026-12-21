#!/bin/bash
# =====================================================================
# UserPromptSubmit hook: 所有者に送る文の書き方の決まりの要点を渡す
#
# 所有者が入力するたびに、.kiro/settings/rules/owner-writing.md の「## 決まり」の節から、
# 「### 」の見出しと、見出しの直後の段落の1文目(最初の「。」まで)を抜き出して標準出力に書く。
# 標準出力は、Claude が読める文脈として追加される。決まりの本文と例はファイルを開いて読む。
#
# 補助役の報告や、裏で動かしたコマンドの終了のような通知が会話に届いたときは、決まりの要点の代わりに、
# 前の返事と同じ依頼をもう一度書かないことだけを書く。このフックは通知でも動き、通知のたびに
# すべての決まりを書くと、Claude が読み込む量が増えるためである。同じ依頼を書いた返事は、
# check-repeated-request-before-stop.sh が返答の終わりに見つける。
# 通知は、入力の文の始まりで見分ける。見分けられないときは、所有者の入力とみなして決まりを書く。
#
# 出力は1万字までのため、抜き出した文が9千字を超えたら、超えた分の行を書かず、
# 残りをファイルで読むよう促す1行を最後に書く。字数はバイトではなく文字で数える。
#
# 決まりのファイルが無いとき、「## 決まり」の節が無いとき、節に見出しが1つも無いときは、
# 読めないことの1行だけを書く。どの場合も0で終わり、所有者の入力を止めない。
#
# 前提: bash と perl(JSON::PP)。jqには依存しない。
# =====================================================================
set -u

# 入力が通知なら、同じ依頼を書かないことだけを書いて終わる。通知の始まりは次の3つである(会話の記録で確かめた)
#   <task-notification>                                     裏で動かしたコマンドや補助役の終了
#   <agent-message from="...">                              補助役やほかの会話からの文
#   Another Claude session sent a message: の次の行に上の形  同上
if perl -MJSON::PP -e '
    local $/;
    my $in = eval { JSON::PP->new->utf8->decode(scalar <STDIN>) };
    my $prompt = ref $in eq "HASH" ? $in->{prompt} : undef;
    exit 1 if !defined $prompt || ref $prompt;
    exit($prompt =~ /\A\s*(?:<task-notification>|(?:Another Claude session sent a message:\s*)?<agent-message from=")/ ? 0 : 1);
' 2>/dev/null; then
    cat <<'EOF'
[writing] この入力は、所有者の文ではなく、裏の作業の通知である。前の返事に書いた所有者への依頼と手順を、もう一度書かない。
- 所有者がすることが変わっていないとき: 裏の作業で終わったことだけを、1行か2行で書く。
- 所有者がすることが変わったとき: 変わったあとの依頼だけを書く。
- 所有者に決めてもらう問いの答えを待っているとき: 問いを全文で書き直さず、返事の最後に、答えを待っている問いが何についての問いかを1行で書く。
EOF
    exit 0
fi

project_dir="${CLAUDE_PROJECT_DIR:-$(pwd)}"
rules="$project_dir/.kiro/settings/rules/owner-writing.md"
unreadable='[writing] 書き方の決まりのファイル .kiro/settings/rules/owner-writing.md を読めない'

if [ ! -f "$rules" ]; then
    printf '%s\n' "$unreadable"
    exit 0
fi

perl -CSD -Mutf8 -e '
    my ($file) = @ARGV;
    my $limit = 9000;
    open my $fh, "<:encoding(UTF-8)", $file or exit 1;
    my @lines = map { s/\r?\n\z//r } <$fh>;
    close $fh;

    # 「## 決まり」の節の行だけを取り出す
    my ($in, $found, @section) = (0, 0);
    for (@lines) {
        if (/^## /) {
            last if $in;
            if ($_ eq "## 決まり") { $in = 1; $found = 1; next; }
        }
        push @section, $_ if $in;
    }
    exit 1 unless $found;

    # 見出しごとに、直後の段落の1文目を取り出す
    my @rules;
    for (my $i = 0; $i < @section; $i++) {
        next unless $section[$i] =~ /^### (.+)$/;
        my $name = $1;
        my $j = $i + 1;
        $j++ while $j < @section && $section[$j] =~ /^\s*$/;
        my $para = "";
        while ($j < @section && $section[$j] !~ /^\s*$/ && $section[$j] !~ /^#/) {
            $para .= $section[$j];
            $j++;
        }
        my ($first) = $para =~ /^(.*?。)/;
        $first = $para unless defined $first;
        push @rules, "- $name: $first";
    }
    exit 1 unless @rules;

    my $out = "[writing] 所有者に送る文は、次の決まりで書き、送る前に自分で読み直す。例は .kiro/settings/rules/owner-writing.md にある。\n";
    for my $line (@rules) {
        if (length($out) + length($line) + 1 > $limit) {
            $out .= "残りの決まりは owner-writing.md を開いて読む\n";
            last;
        }
        $out .= "$line\n";
    }
    print $out;
' "$rules" || printf '%s\n' "$unreadable"

exit 0
