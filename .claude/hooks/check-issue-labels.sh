#!/bin/bash
# =====================================================================
# PreToolUse(Bash と PowerShell) hook: ラベルが足りないか、本文が起票の決まりに合わない Issue の起票を止める
#
# Claude が Bash か PowerShell の道具で打つコマンドの中に Issue を作るコマンドがあれば、
# ラベルの一覧のファイル(.github/labels.json)と照らし、ラベルが足りなければ
# 実行前に止めて(exit 2)理由を返す。続けて本文を読み、AIの提案を所有者が了承しただけの
# 方式が「決定した方式」の節にあれば、同じく止める。ラベルを選ぶことと、
# コマンドを書き換えることはしない。
#
# Issue を作るコマンド(&& || ; | & 改行でつないだものと、sh -c '...' / bash -c '...'
# の中、url=$(gh issue create ...) の形に書いたものも含む):
#   gh issue create / gh issue new(create の別名)。gh と issue の間や、issue と create の
#   間に書いた -R / --repo も読む
#   ヒアドキュメントの本文の行は読まない。ただし、sh か bash が受けるもの
#   (bash <<EOF、sh -s <<EOF など)の本文はコマンドとして読む
#   gh api で Issue を作るもの(repos/<owner>/<repo>/issues に -f / -F / --field /
#   --raw-field / --input か -X POST / --method POST を付けたもの。-X GET などは除く。
#   graphql の createIssue)
#
# PowerShell の道具で打ったコマンドは、判定の前に Bash の書き方に直す。
#
# 止める決まり(この順に見て、最初に当たったもので止める):
#   1. gh api で Issue を作るコマンドである
#   2. (-R / --repo がこのリポジトリでないときは、止めずに通す)
#   3. --template / -T、--recover、--web / -w、--editor / -e のどれかがある
#   4. ラベルの一覧のファイルを読めない、JSON として読めない、group が kind のラベルが無い
#   5. -l / --label の値(重ね書き・カンマ区切り・--label=値。大文字と小文字は区別しない)の
#      うち、group が kind のラベルに当たるものがちょうど1つでない
#   6. 当たった種類のラベルの area_required が true なのに、group が area のラベルが1つも無い
#   7. (--parent があるときは、本文を調べずに通す。分けた部分の Issue は、着手のときに
#      所有者が了承した方式を、元の Issue から写すため)
#   8. 本文を読めない(--body-file のパスに変数がある、ファイルが無い、パイプで渡す、など)
#   9. 本文の「## 決定した方式」か「## 決めた方式」(前の名前)の節に「(AIの提案を了承)」の
#      付く行がある。``` で囲んだ中は見ない
# 本文は、--body の値、--body-file のファイル、同じコマンドのヒアドキュメントから読む。
# フックはラベルの名前を持たない。どのラベルが種類で、どの種類が場所のラベルを要るかは、
# ファイルの group と area_required で決まる。
#
# ファイルを読む場所: 入力の cwd で git rev-parse --show-toplevel を呼び、その下の
# .github/labels.json を読む。cwd が無いかリポジトリの中でなければ、CLAUDE_PROJECT_DIR の下の
# .github/labels.json を読む。フック自身の置き場所からはたどらない(Claude Desktop の
# worktree のセッションが本体の作業フォルダのフックを使ったときに、本体の古いファイルを
# 読まないため)。このリポジトリかどうかは、同じフォルダの git remote get-url origin の
# <owner>/<repo> で決める(https と git@ の形を読む。大文字と小文字は区別しない)。
#
# 入力が JSON でないときと、コマンドの欄が無いときは、止めずに通す。
#
# 前提: bash・perl(JSON::PP・Text::ParseWords)・git。jqには依存しない。
# Windowsでは Git for Windows(Git Bash同梱)がこれらを提供する。macOS/Linuxは標準。
# =====================================================================
set -u

payload=$(cat)

why=$(printf '%s' "$payload" | perl -MJSON::PP -MText::ParseWords -e '
    use strict;
    use warnings;
    use utf8;
    binmode STDOUT, ":encoding(UTF-8)";
    local $/;
    my $d = eval { JSON::PP::decode_json(<STDIN>) };
    exit 0 unless ref $d eq "HASH";
    my $cmd = eval { $d->{tool_input}{command} };
    exit 0 unless defined $cmd && !ref $cmd;
    my $cwd = $d->{cwd};
    $cwd = undef if ref $cwd;

    # 見つけた Issue を作るコマンド: { type => "issue", args => [...], raw => [...], dir => ... }
    # か { type => "api" }。raw は、create より後ろの引数を、括弧を外さずに持つ
    my @found;

    # コマンドとして読まないヒアドキュメント: { line => 書き始めの行, text => 本文 }
    my @docs;

    # cd で移った先(移っていなければ undef)と、( ) を抜けるか popd で戻る先
    my ($dir, @pushed);
    our @outer;

    sub absolute { return $_[0] =~ m{\A(?:[/\\~]|[A-Za-z]:)}; }

    sub base { my $t = shift; $t =~ s{.*[/\\]}{}; $t =~ s/\.exe\z//i; return $t; }

    # コマンドの前に置ける語(環境変数の指定のほかに飛ばすもの)
    my %prefix = map { $_ => 1 }
        qw(env command builtin exec time nohup if then else elif do while until ! {);

    my %api_value = map { $_ => 1 }
        qw(-X --method -f --raw-field -F --field -H --header --input -q --jq -t --template
           --hostname --cache -p --preview);

    sub api_creates {
        my @a = @_;
        my ($method, $body, @pos) = (undef, 0);
        for (my $i = 0; $i < @a; $i++) {
            my $t = $a[$i];
            if ($t eq "--") { push @pos, @a[$i + 1 .. $#a]; last; }
            my ($name, $val);
            if ($t =~ /\A(--[A-Za-z][\w-]*)=(.*)\z/s) {
                ($name, $val) = ($1, $2);
            } elsif ($t =~ /\A(-[A-Za-z])(.+)\z/s && $api_value{$1}) {
                ($name, $val) = ($1, $2);
                $val =~ s/\A=//;
            } elsif ($t =~ /\A-./s) {
                $name = $t;
                $val = $a[++$i] if $api_value{$t};
            } else {
                push @pos, $t;
                next;
            }
            $body = 1 if $name =~ /\A(?:-f|-F|--field|--raw-field|--input)\z/;
            $method = $val if $name =~ /\A(?:-X|--method)\z/ && defined $val;
        }
        return 0 unless @pos;
        return (grep { /createIssue/ } @a) ? 1 : 0 if $pos[0] eq "graphql";
        (my $p = $pos[0]) =~ s/\?.*\z//s;
        return 0 unless $p =~ m{\A/?repos/[^/]+/[^/]+/issues/?\z};
        return uc($method) eq "POST" ? 1 : 0 if defined $method;
        return $body;
    }

    # PowerShell の書き方を Bash の書き方に直す。文字としての ` は、Bash のコマンドの
    # 置き換えと取り違えないように \x01 に替え、本文を調べるときに戻す
    my $ps = text($d->{tool_name}) eq "PowerShell";
    my @here;
    sub from_powershell {
        my $s = shift;
        $s =~ s/\r\n/\n/g;
        # 複数行の文字列(@\x27 から \x27@ まで)は、番号の付いた変数の形に替えて中身を控える
        $s =~ s/@([\x27"])[ \t]*\n(.*?)\n\1@/push @here, $2; "\$HERE_$#here"/gse;
        $s =~ s/`\n/ /g;
        $s =~ s/`r(?=`n)//g;
        $s =~ s/(?<!`)`n(?![a-z`])/\n/g;
        $s =~ tr{`\\}{\x01/};
        $s =~ s/(?<!\$)[{}]/;/g;
        $s =~ s/\$[\w:.]+\s*\+?=(?!=)/;/g;
        $s =~ s/(\b(?:pwsh|powershell)(?:\.exe)?\s[^\n;|]*?)(?<=\s)-c(?:om\w*)?(?=\s)/$1-c/gi;
        return $s;
    }

    # 区切った1つのコマンドを読む。( ) の中の cd は、( ) を抜けると元に戻る
    sub segment {
        my $open = !$ps && @_ && $_[0] =~ /\A(?:[A-Za-z_]\w*=)?((?:\$?\()+)/ ? $1 =~ tr/(// : 0;
        push @outer, ($dir) x $open;
        command(@_);
        return if $ps;
        for my $i (0 .. $#_) {
            my $n = ($_[$i] =~ tr/)//) - ($_[$i] =~ tr/(//) + ($i ? 0 : $open);
            push @outer, ($dir) x -$n if $n < 0;
            while ($n-- > 0 && @outer) { $dir = pop @outer; }
        }
    }

    sub command {
        my (@w, @r);
        for my $t (@_) {
            my $x = $t;
            # NAME=$( の NAME= を外し、語の頭の $( ( ` と末尾の ) ` を外す
            $x =~ s/\A[A-Za-z_][A-Za-z0-9_]*=(?=\$\(|`)//;
            $x =~ s/\A(?:\$\(|\(|`)+//;
            $x =~ s/(?:\)|`)+\z//;
            next unless length $x;
            push @w, $x;
            push @r, $t;
        }
        my $i = 0;
        while ($i < @w) {
            if ($w[$i] =~ /\A[A-Za-z_][A-Za-z0-9_]*=/) { $i++; next; }
            if ($prefix{$w[$i]}) {
                $i++;
                $i++ while $i < @w && $w[$i] =~ /\A-/;
                next;
            }
            last;
        }
        if ($i < @w && $w[$i] =~ /\A(?:popd|Pop-Location)\z/i) {
            $dir = pop @pushed if @pushed;
            return;
        }
        if ($i < @w && $w[$i] =~ /\A(?:cd|chdir|sl|Set-Location|(pushd|Push-Location))\z/i) {
            push @pushed, $dir if defined $1;
            my ($to) = grep { !/\A-/ } @w[$i + 1 .. $#w];
            $dir = !defined $dir || absolute($to) ? $to : "$dir/$to" if defined $to;
            return;
        }
        return if $i >= @w || lc base($w[$i]) ne "gh";
        my @a = @w[$i + 1 .. $#w];
        # gh と issue の間に書いた -R / --repo(--repo=値、-R値 を含む)とその値は、
        # 飛ばして読み、起票の引数に入れる
        my @repo;
        while (@a && $a[0] =~ /\A(?:-R(.*)|--repo(=.*)?)\z/s) {
            my $attached = (defined $1 && length $1) || defined $2;
            push @repo, shift @a;
            push @repo, shift @a if !$attached && @a;
        }
        return unless @a;
        if ($a[0] eq "issue") {
            # issue と create / new の間に書いたフラグ(-R など)も引数に入れる
            my @pre = @repo;
            my $j = 1;
            while ($j < @a && $a[$j] =~ /\A-/) {
                push @pre, $a[$j];
                if ($a[$j] =~ /\A(?:-R|--repo)\z/ && $j + 1 < @a) { push @pre, $a[++$j]; }
                $j++;
            }
            return unless $j < @a && ($a[$j] eq "create" || $a[$j] eq "new");
            my $n = $#a - $j;
            push @found, {
                type => "issue",
                args => [@pre, @a[$j + 1 .. $#a]],
                raw => [@r[@r - $n .. $#r]],
                dir => $dir,
            };
        } elsif ($a[0] eq "api") {
            push @found, { type => "api" } if api_creates(@a[1 .. $#a]);
        }
    }

    # コマンドの区切り(&& || ; | & 改行)。2>&1 の & は区切りにしない
    my $sep = q{\s*(?:&&|\|\||(?<![<>])&(?!>)|[;|\n])\s*};
    # parse_line は区切りの正規表現を括弧でくくらずに埋め込むので、こちらでくくる
    my $delim = q{(?:} . $sep . q{|\s+)};

    # ヒアドキュメントを受けるコマンドが sh か bash(パスと .exe を外した名前)かどうか。
    # $before は、行のうち << より前の文字列。最後の区切りより後ろを、受けるコマンドとして見る
    sub heredoc_to_shell {
        my $s = shift;
        $s =~ s/\A.*(?:&&|\|\||(?<![<>])&(?!>)|[;|(`{]|\$\()//s;
        my @w = shellwords($s);
        @w = split " ", $s unless @w;
        my $i = 0;
        while ($i < @w) {
            if ($w[$i] =~ /\A[A-Za-z_][A-Za-z0-9_]*=/) { $i++; next; }
            if ($prefix{$w[$i]}) {
                $i++;
                $i++ while $i < @w && $w[$i] =~ /\A-/;
                next;
            }
            last;
        }
        return 0 if $i >= @w;
        my $b = base($w[$i]);
        return $b eq "sh" || $b eq "bash";
    }

    # 1行に書かれたヒアドキュメント(<<EOF、<<-EOF、<<\x27EOF\x27 など)を、書かれた順に返す。
    # 要素は [終わりの語, <<- かどうか, 本文をコマンドとして読むかどうか, @docs に入れる要素]
    sub heredoc_ops {
        my $line = shift;
        my @ops;
        while ($line =~ /(?<!<)<<(?!<)(-?)\s*(?:\x27([^\x27\n]*)\x27|"([^"\n]*)"|\\?([A-Za-z_][A-Za-z0-9_]*))/g) {
            my ($tabs, $tag) = ($1 eq "-", defined $2 ? $2 : defined $3 ? $3 : $4);
            push @ops, [$tag, $tabs, heredoc_to_shell(substr($line, 0, $-[0])), { line => $line, text => "" }];
            push @docs, $ops[-1][3] unless $ops[-1][2];
        }
        return @ops;
    }

    # ヒアドキュメントの本文の行を外す。本文の行(Issue の本文に書いた「gh issue create ...」
    # など)をコマンドとして読まないため。ただし、sh か bash が受けるヒアドキュメント
    # (bash <<EOF、sh -s <<EOF など)の本文はコマンドなので、外さずに読む
    sub strip_heredocs {
        my @out;
        my @pending;
        for my $line (split /\n/, shift, -1) {
            if (@pending) {
                my ($tag, $tabs, $keep, $doc) = @{ $pending[0] };
                my $l = $line;
                $l =~ s/\A\t+// if $tabs;
                if ($l eq $tag) {
                    shift @pending;
                    next;
                }
                unless ($keep) {
                    $doc->{text} .= "$l\n";
                    next;
                }
            }
            push @out, $line;
            # 読む本文の中に書いたヒアドキュメントは、外側の本文の続きより先に終わる
            unshift @pending, heredoc_ops($line);
        }
        return join "\n", @out;
    }

    sub scan {
        my ($s, $depth) = @_;
        return if $depth > 4;
        # sh -c と $( ) の中の cd は、外側のコマンドの場所を変えない
        local @outer = ();
        my $back = $dir;
        $s = strip_heredocs($s);
        my @tok = parse_line($delim, "delimiters", $s);
        @tok = split /\s+/, $s unless @tok;
        my @seg;
        for my $w (@tok, ";") {
            next unless defined $w && length $w;
            # 改行も空白なので、区切りかどうかを先に見る
            if ($w =~ /^$sep$/) {
                segment(@seg);
                @seg = ();
                next;
            }
            next if $w =~ /^\s+$/;
            my $t = join " ", shellwords($w);
            $t = $w if $t eq "" && $w !~ /^(""|\x27\x27)$/;
            if ($t =~ /\s/) {
                if (@seg && $seg[-1] =~ /^-[a-z]*c$/) {
                    # sh -c / bash -lc の後ろの語は、それ自体を1つのコマンドとして見る
                    scan($t, $depth + 1);
                } elsif ($t =~ /(?:\$\(|`)(.*)\z/s) {
                    # 引用符でくくった "$(...)" の中も、1つのコマンドとして見る
                    scan($1, $depth + 1);
                }
            }
            push @seg, $t;
        }
        $dir = $back;
    }

    scan($ps ? from_powershell($cmd) : $cmd, 0);
    exit 0 unless @found;

    sub git_out {
        my $fh;
        open($fh, "-|", "git", @_) or return undef;
        my $o = <$fh>;
        close $fh;
        return undef if $? || !defined $o;
        $o =~ s/\s+\z//;
        return length $o ? $o : undef;
    }

    # <owner>/<repo> を小文字で返す(owner/repo、host/owner/repo、https と git@ の URL)
    sub repo_key {
        my $s = shift;
        return undef unless defined $s;
        $s =~ s/\s+\z//;
        $s =~ s{/+\z}{};
        $s =~ s/\.git\z//i;
        my @p = grep { length } split m{[/:]}, $s;
        return undef if @p < 2;
        return lc "$p[-2]/$p[-1]";
    }

    my ($ctx_done, $labels_path, $this_repo);
    sub ctx {
        return if $ctx_done;
        $ctx_done = 1;
        my $dir;
        if (defined $cwd && length $cwd) {
            (my $c = $cwd) =~ tr{\\}{/};
            utf8::encode($c);
            $dir = git_out("-C", $c, "rev-parse", "--show-toplevel") if -d $c;
        }
        unless (defined $dir) {
            my $p = $ENV{CLAUDE_PROJECT_DIR};
            ($dir = $p) =~ tr{\\}{/} if defined $p && length $p;
        }
        return unless defined $dir;
        $labels_path = "$dir/.github/labels.json";
        $this_repo = repo_key(git_out("-C", $dir, "remote", "get-url", "origin"));
    }

    my ($loaded, $lab_err, @kinds, @areas);
    sub load {
        return if $loaded;
        $loaded = 1;
        ctx();
        unless (defined $labels_path) {
            $lab_err = "ファイルの場所が分かりません(作業フォルダがリポジトリの中でなく、CLAUDE_PROJECT_DIR もありません)";
            return;
        }
        my $shown = $labels_path;
        utf8::decode($shown);
        my $fh;
        unless (-f $labels_path && open($fh, "<:raw", $labels_path)) {
            $lab_err = "$shown がありません";
            return;
        }
        my $raw = <$fh>;
        close $fh;
        my $j = eval { JSON::PP::decode_json(defined $raw ? $raw : "") };
        unless (ref $j eq "HASH" && ref $j->{labels} eq "ARRAY") {
            $lab_err = "$shown を JSON として読めません";
            return;
        }
        for my $l (@{ $j->{labels} }) {
            next unless ref $l eq "HASH";
            next unless defined $l->{name} && !ref $l->{name} && length $l->{name};
            next unless defined $l->{group} && !ref $l->{group};
            push @kinds, $l if $l->{group} eq "kind";
            push @areas, $l if $l->{group} eq "area";
        }
        $lab_err = "$shown に group が kind のラベルが1つもありません" unless @kinds;
    }

    # area_required が false と書かれたときだけ、場所のラベルを要らないとする
    sub area_required {
        my $v = shift->{area_required};
        return !(JSON::PP::is_bool($v) && !$v);
    }

    sub text {
        my $v = shift;
        return (defined $v && !ref $v) ? $v : "";
    }

    sub stop {
        my ($reason, $extra) = @_;
        load();
        my $s = "Issue の起票を止めました。\n理由: $reason\n";
        $s .= $extra if defined $extra;
        if (@kinds) {
            $s .= "\n種類のラベル(ちょうど1つを --label で付ける):\n";
            for my $l (@kinds) {
                $s .= "  - $l->{name}: " . text($l->{description})
                    . "(場所のラベル: " . (area_required($l) ? "要る" : "要らない") . ")\n";
                my $rule = text($l->{selection_rule});
                $s .= "      選ぶときの決まり: $rule\n" if length $rule;
            }
        }
        if (@areas) {
            $s .= "\n場所のラベル(種類のラベルが「要る」のとき、Issue が変える場所に当たるものをすべて --label で付ける):\n";
            $s .= "  - $_->{name}: " . text($_->{description}) . "\n" for @areas;
        }
        $s .= "\nラベルは、起票の決まり(.claude/skills/file-issue/SKILL.md の「ラベルの選び方」)に従って選んでください。\n";
        print $s;
        exit 0;
    }

    # $from は cd で移った先
    sub read_body {
        my ($path, $from) = @_;
        my $base = defined $cwd && length $cwd ? $cwd : $ENV{CLAUDE_PROJECT_DIR};
        my $p = $path;
        $p = "$from/$p" if defined $from && !absolute($p);
        unless (absolute($p)) {
            return () unless defined $base;
            $p = "$base/$p";
        }
        $p =~ tr{\\}{/};
        $p =~ s{\A~(?=/)}{$ENV{HOME}} if defined $ENV{HOME};
        utf8::encode($p) if utf8::is_utf8($p);
        my $fh;
        return () unless -f $p && open($fh, "<:raw", $p);
        my $text = <$fh>;
        close $fh;
        $text = "" unless defined $text;
        utf8::decode($text);
        return ($text);
    }

    # --body-file の値から、起票される本文を集める。集められなければ空を返す
    sub body_file_texts {
        my ($path, $from) = @_;
        return map { $_->{text} } @docs if $path eq "-" || $path eq "/dev/stdin";
        $path =~ s{\A(?:\./)+}{};
        if ($ps) {
            # 複数行の文字列があり、起票のほかにもこのファイルを使っていれば、その文字列で
            # 書き換えているとみて、今の中身の代わりに文字列を読む
            (my $c = $cmd) =~ tr{\\}{/};
            my $uses = () = $c =~ /\Q$path\E/g;
            return $uses > 1 && @here ? @here : read_body($path, $from);
        }
        # 同じコマンドの中でこのファイルに書くヒアドキュメントがあれば、今のファイルは
        # 書き換わる前の中身なので読まない(>> で書き足すときは両方を読む)
        my @into = grep { $_->{line} =~ m{(?:>\|?\s*|\btee\s.*?)["\x27]?(?:\./)*\Q$path\E(?=["\x27\s;&|)]|\z)} } @docs;
        my @texts = map { $_->{text} } @into;
        if (!@into || grep { $_->{line} =~ />>|\btee\s.*-a/ } @into) {
            my @now = read_body($path, $from);
            # 変数のパスに書き足すときは、元の中身が分からないので、読めなかったことにする
            return () if !@now && $path =~ /\$/;
            push @texts, @now;
        }
        return @texts;
    }

    # --body の値から、起票される本文を集める。値の全体が置き換えのときは、置き換わる中身を読む
    sub body_texts {
        my ($v, $from) = @_;
        # url=$(gh issue create ... --body "$body") では、外側の ) が値の末尾に付いてくる
        while ($v =~ /\A\s*(?:\$.*|`[^`]*`\)*)\)\s*\z/s && ($v =~ tr/)//) > ($v =~ tr/(//)) {
            $v =~ s/\)\s*\z//;
        }
        if ($ps) {
            return ($here[$1]) if $v =~ /\A\$HERE_(\d+)\z/;
            # --body (Get-Content ...) の形は、最初の語だけが値に見える
            return () if $v =~ /\A\([\w-]+\z/;
        }
        if ($v =~ /\A\s*(?:\$\((.*)\)|`([^`]*)`)\s*\z/s) {
            my $in = defined $1 ? $1 : $2;
            return map { $_->{text} } @docs if $in =~ /<</;
            return () unless $in =~ /\A\s*(?:cat\s|<)\s*["\x27]?([^"\x27|;&<>]+?)["\x27]?\s*\z/;
            return body_file_texts($1, $from);
        }
        return () if $v =~ /\A\s*\$(?:\{\w+\}|\w+)\s*\z/;
        # $\x27...\x27 の形では、改行が \n の2文字で書いてある
        $v =~ s/\A\$(?=#)//;
        $v =~ s/\\n/\n/g;
        return ($v);
    }

    # 「決定した方式」の節(前の名前は「決めた方式」)のうち、「(AIの提案を了承)」の付く行を返す。
    # \x{FF08} は全角の開き括弧
    sub approved_methods {
        my ($in, $fence, @hit) = (0);
        (my $body = shift) =~ tr/\x01/`/;
        for my $line (split /\r?\n/, $body) {
            if (defined $fence) {
                $fence = undef if $line =~ /\A\s*(`{3,}|~{3,})\s*\z/ && index($1, $fence) == 0;
                next;
            }
            if ($line =~ /\A\s*(`{3,}|~{3,})/) { $fence = $1; next; }
            if ($line =~ /\A\s{0,3}#{1,2}\s+(.*)\z/) { $in = $1 =~ /\A(?:決定した|決めた)方式/; next; }
            push @hit, $line if $in && $line =~ /[(\x{FF08}]\s*AI\s*の提案を(?:所有者が)?了承/;
        }
        return @hit;
    }

    sub stop_body {
        print "Issue の起票を止めました。\n理由: " . join("\n", @_) . "\n";
        exit 0;
    }

    my %ic_value_long = map { $_ => 1 }
        qw(assignee body body-file label milestone parent project template title repo recover);
    my %ic_value_short = map { $_ => 1 } qw(a b F l m p T t R);

    for my $f (@found) {
        stop("gh api で Issue を作るコマンドは使えません。Issue は gh issue create で --label を付けて起票してください。")
            if $f->{type} eq "api";

        my @a = @{ $f->{args} };
        my @raw = (@a[0 .. $#a - @{ $f->{raw} }], @{ $f->{raw} });
        my (@labels, $repo, @blk, $help, $parent, @bodies, @files);
        for (my $i = 0; $i < @a; $i++) {
            my $t = $a[$i];
            last if $t eq "--";
            if ($t =~ /\A--([A-Za-z][\w-]*)(?:=(.*))?\z/s) {
                my ($n, $v) = ($1, $2);
                my $own = defined $v;
                $v = $a[++$i] if $ic_value_long{$n} && !defined $v;
                $parent = 1 if $n eq "parent" && defined $v && length $v;
                push @files, $v if $n eq "body-file" && defined $v;
                push @bodies, $own ? substr($raw[$i], length "--body=") : $raw[$i]
                    if $n eq "body" && defined $v;
                push @labels, $v if $n eq "label" && defined $v;
                $repo = $v if $n eq "repo" && defined $v;
                push @blk, "--$n" if $n =~ /\A(?:template|recover|web|editor)\z/;
                $help = 1 if $n eq "help";
            } elsif ($t =~ /\A-([A-Za-z].*)\z/s) {
                my $s = $1;
                while (length $s) {
                    my $c = substr($s, 0, 1, "");
                    if ($ic_value_short{$c}) {
                        $s =~ s/\A=//;
                        my $own = length $s;
                        my $v = $own ? $s : $a[++$i];
                        push @files, $v if $c eq "F" && defined $v;
                        push @bodies, $own ? $v : $raw[$i] if $c eq "b" && defined $v;
                        push @labels, $v if $c eq "l" && defined $v;
                        $repo = $v if $c eq "R" && defined $v;
                        push @blk, "-T" if $c eq "T";
                        last;
                    }
                    push @blk, "-$c" if $c eq "w" || $c eq "e";
                    $help = 1 if $c eq "h";
                }
            }
        }
        # 使い方を出すだけのときは Issue を作らない
        next if $help;

        if (defined $repo) {
            ctx();
            my $k = repo_key($repo);
            next if defined $k && defined $this_repo && $k ne $this_repo;
        }

        if (@blk) {
            my %seen;
            my $flags = join "、", grep { !$seen{$_}++ } @blk;
            stop("$flags が付いています。コマンドに書かれていないラベルが付くか、ラベルを確かめられない形です。"
                . "--title と --body(または --body-file)と --label で起票してください。");
        }

        load();
        stop("ラベルの一覧のファイルを読めません($lab_err)。",
            "ラベルの一覧のファイルが読めるようになるまで起票せずに、このことを所有者に伝えてください。\n")
            if defined $lab_err;

        my %given;
        for my $v (@labels) {
            for my $n (split /,/, $v) {
                $n =~ s/\A\s+//;
                $n =~ s/\s+\z//;
                $given{lc $n} = 1 if length $n;
            }
        }
        my @k = grep { $given{ lc $_->{name} } } @kinds;
        if (@k == 0) {
            stop("種類のラベルが付いていません。種類のラベルをちょうど1つ付けてください。");
        } elsif (@k > 1) {
            stop("種類のラベルが " . scalar(@k) . " 個付いています(" . join("、", map { $_->{name} } @k)
                . ")。種類のラベルをちょうど1つ付けてください。");
        }
        if (area_required($k[0]) && !grep { $given{ lc $_->{name} } } @areas) {
            stop("種類のラベル $k[0]{name} は場所のラベルが要りますが、場所のラベルが付いていません。"
                . "Issue が変える場所に当たる場所のラベルを1つ以上付けてください。");
        }

        next if $parent;
        my @texts;
        for my $got ((map { [$_, body_file_texts($_, $f->{dir})] } @files),
            (map { [$_, body_texts($_, $f->{dir})] } @bodies)) {
            my ($from, @t) = @$got;
            stop_body("起票する本文を読めません(" . substr($from, 0, 80) . ")。",
                "本文をファイルに書き、--body-file に、変数を使わずにファイルのパスをそのまま書いて起票してください。")
                unless @t;
            push @texts, @t;
        }
        my @hit = map { approved_methods($_) } @texts;
        stop_body("本文の「決定した方式」の節に、「(AIの提案を了承)」の付く項目があります。",
            (map { "  $_" } @hit),
            "起票のときにこの節に書くのは、所有者が自分から指定した方式だけです。",
            "上の項目を本文から削除して、再度起票してください。削除した方式は、着手のときに /start が決定します。",
            "「(AIの提案を了承)」の文字だけを削除して、項目を残さないでください。",
            "ルールは、.claude/skills/file-issue/SKILL.md の「本文の書式」にあります。")
            if @hit;
    }
    exit 0;
' 2>/dev/null)

[ -z "$why" ] && exit 0

printf '%s\n' "$why" >&2
exit 2
