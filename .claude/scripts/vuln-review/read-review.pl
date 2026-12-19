#!/usr/bin/perl
# =====================================================================
# read-review.pl: 補助役の会話の記録から、脆弱性の審査が済んだかと指摘を読む
#
# 使い方:
#   perl read-review.pl --review <reviews/<審査の番号>.json> --session <会話の ID>
#   perl read-review.pl --review <reviews/<審査の番号>.json> --subagents <subagents のフォルダ>
#
# --review: vuln-review.sh の start が書いた審査の状態のファイル。ファイルの名前から .json を外したものを
#   審査の番号とし、欄 request(依頼文)、diff_files(材料のフォルダからの差分のファイルのパス)、
#   materials(材料のフォルダ)を読む。欄 parts(受け持ちごとの request と diff_files の配列)があれば、
#   受け持ちごとに、次の「探し方」と「済んだとする条件」を当てはめる。差分が大きい審査では、start が差分のファイルを
#   受け持ちに分け、受け持ちごとに審査役を動かすためである
# --session: $HOME/.claude/projects と、Windows では $USERPROFILE/.claude/projects と、
#   $CLAUDE_CONFIG_DIR/projects の下の <project>/<会話の ID>/subagents を探す。見つかったフォルダが
#   1つのときだけ読む
# --subagents: 読む subagents のフォルダを直に渡す(テストで使う)
#
# 写された文: Claude Code(2.1.347 から)は、補助役を動かすときと、補助役の会話を要約したときに、本体の会話で
# 会話の相手が打った文などを、attachment の行(attachment.type が queued_command で、attachment.forwardedIntent が
# ある行)として補助役の会話の記録に書く。この行を「写された文」とし、依頼文とは数えない。
#
# 探し方: subagents の agent-*.jsonl のうち、先頭の写された文の行を飛ばした最初の行(依頼文の行)の文が
# request と同じもの(末尾の改行は比べない)を候補にする。報告のある候補が2つ以上あれば、依頼文の行の timestamp が
# いちばん早いもの(同じならファイルの名前の順で先のもの)を使う。報告のある候補が無ければ、いちばん早く始まった
# 候補を使い、報告が無いと答える。候補が無ければ、記録ごとに、候補から外した理由を理由に出す。
#
# 済んだとする条件(すべてに当てはまるとき。design の「審査が済んだかの確認」):
#   - 同じ名前の agent-*.meta.json の agentType が vuln-reviewer である
#   - 審査役の会話が途中で要約されていない(subtype が compact_boundary の行と、isCompactSummary が真の行が無い)。
#     要約されると、審査役は要約の前に読んだファイルの中身を失うためである
#   - あとから足した依頼文が無い。依頼文の行のほかの、type が user の行のうち、isMeta が真の行と、
#     isCompactSummary が真の行と、message.content が tool_result の要素だけの行のほかがあれば、足した依頼文とする。
#     attachment の行のうち、attachment.type が queued_command で、写された文でない行も、足した依頼文とする
#   - diff_files のすべてを、範囲を絞らない Read(input に offset limit pages が無い)で読み、成功している
#   - どの Read も失敗していない(結果が無い、is_error が真、中身が <tool_use_error> で始まる、のどれでもない)
#   - agent-model.pl が読んだモデルの系統が fable か opus である
#   - 報告の REVIEW_ID が審査の番号と同じで、READ_ALL が yes で、FINDINGS の数と指摘の数が同じで、
#     指摘ごとの欄(KIND PLACE SAME_AS と説明)が読み取れる
# 報告は、最後の SubagentHandback の呼び出しの input.message から読み、無ければ、最後の assistant の行の
# text の要素から読む。報告が ``` の囲みに入っていれば、REVIEW_ID のある囲みの中を読む。
#
# 出力(標準出力に JSON を1行。キーの順は固定):
#   済んだとき  : {"status":"complete","transcript":<ファイル>,"model":<ID>,"findings":[{"n":1,"kind":…,
#                 "place":…,"same_as":…,"description":…}, …],"forwarded":[<写された文>, …]}
#   済まないとき: {"status":"incomplete","transcript":<ファイルか null>,"reasons":[<理由>, …],"forwarded":[…]}
#   forwarded は、使った会話の記録の写された文を、同じ文を1つにまとめて、記録の順に並べたもの(無ければ空の配列)
#   受け持ちが2つ以上のとき:
#     - すべての受け持ちが済んだときだけ complete にする。findings は受け持ちの順にまとめ、n を1から振り直す
#     - 1つでも済まなければ incomplete にし、済まなかった受け持ちの理由の頭に「受け持ち <k>/<受け持ちの数>: 」を付ける
#     - transcript は、受け持ちの順の、使った会話の記録(無ければ null)の配列にする。model は、使ったモデルを「, 」でつなぐ
#     - forwarded は、すべての受け持ちの写された文を、同じ文を1つにまとめて並べる
# 終了コード: 判定できたときは0(済んだときも済まないときも)。引数の誤りと、審査の状態のファイルを
#   読めないときは2で、標準エラーに理由を1行出す。
# 会話の記録と審査の状態を書き換えない。前提: perl 5 と標準のモジュール(JSON::PP、File::Spec、File::Basename)。
# =====================================================================
use strict;
use warnings;
use utf8;
use JSON::PP ();
use File::Spec ();
use File::Basename qw(dirname basename);

my @KINDS = qw(authentication authorization injection xss request-forgery data-exposure file-handling
  cryptography resource-exhaustion logic other);
my %KIND_OK = map { $_ => 1 } @KINDS;
my $AGENT_MODEL = File::Spec->catfile( dirname(__FILE__), '..', 'spec-review', 'agent-model.pl' );

binmode STDERR, ":encoding(UTF-8)";

sub usage_error {
    print STDERR "read-review.pl: $_[0]\n";
    exit 2;
}

my $json = JSON::PP->new->utf8->canonical;

sub emit {
    my ($out) = @_;
    print $json->encode($out), "\n";
    exit 0;
}

# 会話の記録を1つも調べられないときに、審査の全体を済まないものとして答える
sub incomplete {
    my ( $transcript, @reasons ) = @_;
    emit( { status => 'incomplete', transcript => $transcript, reasons => \@reasons, forwarded => [] } );
}

sub read_file {
    my ($path) = @_;
    open my $fh, '<:raw', $path or return undef;
    local $/;
    my $s = <$fh>;
    close $fh;
    return $s;
}

# --- 引数 ---
my ( $review_file, $session, $subagents );
my @args = @ARGV;
while (@args) {
    my $a = shift @args;
    if ( $a eq '--review' || $a eq '--session' || $a eq '--subagents' ) {
        usage_error("$a の値が無い") unless @args;
        my $v = shift @args;
        if    ( $a eq '--review' )  { $review_file = $v }
        elsif ( $a eq '--session' ) { $session     = $v }
        else                        { $subagents   = $v }
    }
    else {
        usage_error("知らない引数: $a");
    }
}
usage_error('--review <審査の状態のファイル> を渡す') unless defined $review_file;
usage_error('--session と --subagents のどちらか1つを渡す') unless defined($session) xor defined($subagents);
usage_error("会話の ID の形が違う(英数字と _ と - だけ): $session")
  if defined $session && $session !~ /\A[A-Za-z0-9_-]+\z/;

my $review_id = basename($review_file);
$review_id =~ s/\.json\z// or usage_error("審査の状態のファイルの名前が <審査の番号>.json の形でない: $review_file");
my $review_text = read_file($review_file);
usage_error("審査の状態のファイルを読めない: $review_file") unless defined $review_text;
my $review = eval { JSON::PP->new->utf8->decode($review_text) };
usage_error("審査の状態のファイルが JSON として読めない: $review_file") unless ref $review eq 'HASH';
for my $k (qw(request materials)) {
    usage_error("審査の状態のファイルに欄 $k が無い: $review_file")
      unless defined $review->{$k} && !ref $review->{$k} && length $review->{$k};
}
usage_error("審査の状態のファイルの欄 diff_files が、空でない配列でない: $review_file")
  unless ref $review->{diff_files} eq 'ARRAY' && @{ $review->{diff_files} };

# 受け持ち。欄 parts が無ければ、request と diff_files を1つの受け持ちとする
my @parts;
if ( exists $review->{parts} ) {
    usage_error("審査の状態のファイルの欄 parts が、2つ以上の要素の配列でない: $review_file")
      unless ref $review->{parts} eq 'ARRAY' && @{ $review->{parts} } >= 2;
    for my $i ( 0 .. $#{ $review->{parts} } ) {
        my $p = $review->{parts}[$i];
        usage_error( sprintf '審査の状態のファイルの欄 parts の %d 番目に、request か diff_files が無い: %s', $i + 1, $review_file )
          unless ref $p eq 'HASH'
          && defined $p->{request} && !ref $p->{request} && length $p->{request}
          && ref $p->{diff_files} eq 'ARRAY' && @{ $p->{diff_files} };
        push @parts, $p;
    }
}
else {
    @parts = ( { request => $review->{request}, diff_files => $review->{diff_files} } );
}

# --- subagents のフォルダ ---
sub dir_key {
    my ($dir) = @_;
    my @s = stat $dir;
    return "$s[0]:$s[1]" if @s && $s[1];
    my $k = $dir;
    $k =~ s{\\}{/}g;
    $k =~ s{\A([A-Za-z]):}{'/' . lc($1)}e;
    $k =~ s{/+\z}{};
    return lc $k;
}

sub subdirs {
    my ($dir) = @_;
    opendir my $dh, $dir or return ();
    my @out = map { File::Spec->catdir( $dir, $_ ) } grep { $_ ne '.' && $_ ne '..' } readdir $dh;
    closedir $dh;
    return sort grep { -d $_ } @out;
}

if ( defined $session ) {
    my @bases = ( $ENV{HOME} );
    push @bases, $ENV{USERPROFILE} if $^O eq 'MSWin32' || $^O eq 'cygwin' || $^O eq 'msys';
    my @roots;
    push @roots, File::Spec->catdir( $_, '.claude', 'projects' ) for grep { defined && length } @bases;
    push @roots, File::Spec->catdir( $ENV{CLAUDE_CONFIG_DIR}, 'projects' )
      if defined $ENV{CLAUDE_CONFIG_DIR} && length $ENV{CLAUDE_CONFIG_DIR};
    my ( %seen_root, %seen_dir, @found );
    for my $root ( grep { -d $_ } @roots ) {
        next if $seen_root{ dir_key($root) }++;
        for my $project ( subdirs($root) ) {
            my $d = File::Spec->catdir( $project, $session, 'subagents' );
            push @found, $d if -d $d && !$seen_dir{ dir_key($d) }++;
        }
    }
    incomplete( undef, "会話 $session の補助役の会話の記録のフォルダが見つかりません" ) unless @found;
    incomplete( undef, "会話 $session の補助役の会話の記録のフォルダが2つ以上あります" ) if @found > 1;
    $subagents = $found[0];
}
incomplete( undef, "補助役の会話の記録のフォルダがありません: $subagents" ) unless -d $subagents;

# --- 会話の記録を読む ---
sub content_text {    # message.content を文字にする(文字か、text の要素の配列)
    my ($c) = @_;
    return $c if defined $c && !ref $c;
    return undef unless ref $c eq 'ARRAY';
    my @t = map { $_->{text} } grep { ref $_ eq 'HASH' && ( $_->{type} // '' ) eq 'text' && defined $_->{text} } @$c;
    return @t ? join( '', @t ) : undef;
}

sub load_rows {
    my ($path) = @_;
    open my $fh, '<:raw', $path or return undef;
    my @rows;
    while ( my $line = <$fh> ) {
        next unless $line =~ /\S/;
        my $d = eval { JSON::PP->new->utf8->decode($line) };
        push @rows, ref $d eq 'HASH' ? $d : { type => '<読めない行>' };
    }
    close $fh;
    return \@rows;
}

sub strip_nl { my ($s) = @_; $s =~ s/[\r\n]+\z//; return $s }

# 報告: 最後の SubagentHandback の input.message。無ければ、最後の assistant の行の text の要素
sub find_report {
    my ($rows) = @_;
    my ( $handback, $last_assistant );
    for my $d (@$rows) {
        next unless ( $d->{type} // '' ) eq 'assistant' && ref $d->{message} eq 'HASH';
        $last_assistant = $d;
        my $c = $d->{message}{content};
        next unless ref $c eq 'ARRAY';
        for my $e (@$c) {
            next unless ref $e eq 'HASH' && ( $e->{type} // '' ) eq 'tool_use' && ( $e->{name} // '' ) eq 'SubagentHandback';
            my $m = ref $e->{input} eq 'HASH' ? $e->{input}{message} : undef;
            $handback = $m if defined $m && !ref $m;
        }
    }
    return $handback if defined $handback;
    return undef unless $last_assistant;
    return content_text( $last_assistant->{message}{content} );
}

# Claude Code が本体の会話から写した文の行か
sub is_forwarded {
    my ($d) = @_;
    return 0 unless ( $d->{type} // '' ) eq 'attachment' && ref $d->{attachment} eq 'HASH';
    my $at = $d->{attachment};
    return ( $at->{type} // '' ) eq 'queued_command' && ref $at->{forwardedIntent} eq 'HASH';
}

# 依頼文の行の位置(先頭の写された文の行を飛ばした最初の行)
sub request_index {
    my ($rows) = @_;
    my $k = 0;
    $k++ while $k < @$rows && is_forwarded( $rows->[$k] );
    return $k;
}

sub read_meta {
    my ($jsonl) = @_;
    ( my $meta_path = $jsonl ) =~ s/\.jsonl\z/.meta.json/;
    my $text = read_file($meta_path);
    my $meta = defined $text ? eval { JSON::PP->new->utf8->decode($text) } : undef;
    return ref $meta eq 'HASH' ? $meta : undef;
}

# 会話の記録ごとに、依頼文の行を読み、依頼文が同じ受け持ちの候補にする。どの受け持ちの依頼文とも違う記録は、
# 外した理由を控える。依頼文の違う記録の行は、読み終えたら手放す(ほかの補助役の大きな記録を持ち続けないため)
my %part_of;
for my $i ( reverse 0 .. $#parts ) { $part_of{ strip_nl( $parts[$i]{request} ) } = $i }
my @candidates = map { [] } @parts;
my @skipped;
opendir my $sdh, $subagents or incomplete( undef, "補助役の会話の記録のフォルダを読めません: $subagents" );
my @files = sort grep { /\Aagent-[A-Za-z0-9_-]+\.jsonl\z/ } readdir $sdh;
closedir $sdh;
for my $name (@files) {
    my $path = File::Spec->catfile( $subagents, $name );
    my $meta = read_meta($path);
    my $kind = $meta && defined $meta->{agentType} && !ref $meta->{agentType} ? $meta->{agentType} : '(読めない)';
    my $label = "$name(補助役の種類: $kind)";
    my $rows = load_rows($path);
    if ( !$rows ) { push @skipped, "$label: 読めません"; next }
    my $k     = request_index($rows);
    my $first = $rows->[$k];
    if ( !$first ) { push @skipped, "$label: 依頼文の行がありません"; next }
    my $req = ( $first->{type} // '' ) eq 'user' && ref $first->{message} eq 'HASH' ? content_text( $first->{message}{content} ) : undef;
    if ( !defined $req ) {
        push @skipped, sprintf '%s: %d 行目が依頼文の行ではありません(type: %s)', $label, $k + 1, $first->{type} // '(無い)';
        next;
    }
    my $part = $part_of{ strip_nl($req) };
    if ( !defined $part ) {
        push @skipped, sprintf '%s: %d 行目の依頼文が、審査 %s の依頼文と違います', $label, $k + 1, $review_id;
        next;
    }
    push @{ $candidates[$part] },
      { path => $path, rows => $rows, k => $k, start => ( $first->{timestamp} // '' ), report => find_report($rows) };
}

sub norm_path {
    my ($p) = @_;
    $p =~ s{\\}{/}g;
    $p =~ s{\A/([A-Za-z])/}{$1:/};
    $p =~ s{\A([A-Za-z]):}{lc($1) . ':'}e;
    $p =~ s{/+}{/}g;
    $p =~ s{/\./}{/}g;
    return $p;
}

# 使い方: check_part(<受け持ちの番号(0から)>)
#   その受け持ちの審査が済んだかを調べ、{ status, transcript, model, findings, reasons, forwarded } を返す
sub check_part {
    my ($pi) = @_;
    my $part = $parts[$pi];
    if ( !@{ $candidates[$pi] } ) {
        utf8::decode( my $shown = $subagents );
        return {
            status    => 'incomplete',
            transcript => undef,
            forwarded => [],
            reasons   => [
                "審査 $review_id の依頼文と同じ依頼文を受けた補助役の会話の記録がありません",
                "調べたフォルダ: $shown", @skipped ? @skipped : '会話の記録(agent-*.jsonl)が1つもありません'
            ],
        };
    }
    my @ordered = sort { $a->{start} cmp $b->{start} || $a->{path} cmp $b->{path} } @{ $candidates[$pi] };
    my @with_report = grep { defined $_->{report} && $_->{report} =~ /\S/ } @ordered;
    my $chosen = @with_report ? $with_report[0] : $ordered[0];
    my ( $path, $rows, $req_k ) = @$chosen{qw(path rows k)};

    my ( @reasons, @forwarded );

    # 写された文(同じ文は1つにまとめる)
    {
        my %seen;
        for my $d ( grep { is_forwarded($_) } @$rows ) {
            my $t = content_text( $d->{attachment}{prompt} );
            next unless defined $t && !$seen{$t}++;
            push @forwarded, $t;
        }
    }

    # 補助役の種類
    my $meta = read_meta($path);
    if ( !$meta ) {
        push @reasons, '補助役の種類を読めません(meta.json が無いか、JSON として読めません)';
    }
    elsif ( ( $meta->{agentType} // '' ) ne 'vuln-reviewer' ) {
        push @reasons, '補助役の種類が vuln-reviewer ではありません: ' . ( $meta->{agentType} // '(無い)' );
    }

    # 会話の要約
    my $boundaries = grep { ( $_->{subtype} // '' ) eq 'compact_boundary' } @$rows;
    my $summaries  = grep { $_->{isCompactSummary} } @$rows;
    my $compacted  = $boundaries > $summaries ? $boundaries : $summaries;
    push @reasons, "審査役の会話が途中で要約されました($compacted 回)。審査役は、要約の前に読んだファイルの中身を覚えていません"
      if $compacted;

    # あとから足した依頼文
    my $added = 0;
    for my $i ( 0 .. $#$rows ) {
        next if $i == $req_k;
        my $d    = $rows->[$i];
        my $type = $d->{type} // '';
        if ( $type eq 'attachment' ) {
            $added++ if ref $d->{attachment} eq 'HASH' && ( $d->{attachment}{type} // '' ) eq 'queued_command' && !is_forwarded($d);
            next;
        }
        next unless $type eq 'user';
        next if $d->{isMeta} || $d->{isCompactSummary};
        my $c = ref $d->{message} eq 'HASH' ? $d->{message}{content} : undef;
        next if ref $c eq 'ARRAY' && @$c && !grep { ref $_ ne 'HASH' || ( $_->{type} // '' ) ne 'tool_result' } @$c;
        $added++;
    }
    push @reasons, "あとから足した依頼文があります($added 件)" if $added;

    # Read
    my ( %results, @reads );
    for my $d (@$rows) {
        my $type = $d->{type} // '';
        next unless ( $type eq 'assistant' || $type eq 'user' ) && ref $d->{message} eq 'HASH';
        my $c = $d->{message}{content};
        next unless ref $c eq 'ARRAY';
        for my $e ( grep { ref $_ eq 'HASH' } @$c ) {
            my $et = $e->{type} // '';
            if ( $type eq 'assistant' && $et eq 'tool_use' && ( $e->{name} // '' ) eq 'Read' ) {
                push @reads, $e;
            }
            elsif ( $type eq 'user' && $et eq 'tool_result' && defined $e->{tool_use_id} ) {
                $results{ $e->{tool_use_id} } = $e;
            }
        }
    }
    my %full_ok;
    my $failed = 0;
    for my $e (@reads) {
        my $in = ref $e->{input} eq 'HASH' ? $e->{input} : {};
        my $r  = defined $e->{id} ? $results{ $e->{id} } : undef;
        my $c  = $r ? $r->{content} : undef;
        my $c_text = ref $c eq 'ARRAY' ? content_text($c) : $c;
        my $ok = $r && !$r->{is_error} && !( defined $c_text && $c_text =~ /\A\s*<tool_use_error>/ );
        $failed++ unless $ok;
        next unless defined $in->{file_path} && !ref $in->{file_path};
        my $restricted = grep { defined $in->{$_} } qw(offset limit pages);
        $full_ok{ norm_path( $in->{file_path} ) } = 1 if $ok && !$restricted;
    }
    push @reasons, "失敗した Read があります($failed 件)" if $failed;
    my $materials = norm_path( $review->{materials} );
    $materials =~ s{/\z}{};
    for my $f ( @{ $part->{diff_files} } ) {
        push @reasons, "差分のファイルを、範囲を絞らない Read で読んでいません: $f"
          unless $full_ok{ norm_path("$materials/$f") };
    }

    # モデル
    my $model = '';
    my $family = '';
    if ( open my $am, '-|', $^X, $AGENT_MODEL, '--transcript', $path ) {
        while ( my $l = <$am> ) {
            chomp $l;
            $model  = $1 if $l =~ /\Amodel=(.*)\z/;
            $family = $1 if $l =~ /\Afamily=(.*)\z/;
        }
        close $am;
    }
    push @reasons, '審査役のモデルが Fable か Opus の系統ではありません: ' . ( length $model ? $model : '(読めない)' )
      unless $family eq 'fable' || $family eq 'opus';

    # 報告
    my @findings;
    my $report = $chosen->{report};
    if ( !defined $report || $report !~ /\S/ ) {
        push @reasons, '審査役の報告がありません';
    }
    else {
        my $text = $report;
        $text =~ s/\r//g;
        # ``` の囲みに入っていれば、REVIEW_ID のある囲みの中を読む
        while ( $text =~ /^```[^\n]*\n(.*?)^```[ \t]*$/msg ) {
            my $inner = $1;
            if ( $inner =~ /^- REVIEW_ID:/m ) { $text = $inner; last }
        }
        my @lines = split /\n/, $text;
        my ( @head, @sections, $cur );
        for my $l (@lines) {
            if ( $l =~ /\A### FINDING[ \t]+(\d+)[ \t]*\z/ ) {
                $cur = { n => $1 + 0, lines => [] };
                push @sections, $cur;
            }
            elsif ($cur) { push @{ $cur->{lines} }, $l }
            else         { push @head, $l }
        }
        my %head;
        for my $key (qw(REVIEW_ID READ_ALL FINDINGS)) {
            my @v = map { /\A- \Q$key\E:[ \t]*(\S+)[ \t]*\z/ ? $1 : () } @head;
            if ( @v == 1 ) { $head{$key} = $v[0] }
            else           { push @reasons, "報告の欄 $key を読めません" }
        }
        push @reasons, "報告の REVIEW_ID が審査の番号と違います: $head{REVIEW_ID}"
          if defined $head{REVIEW_ID} && $head{REVIEW_ID} ne $review_id;
        if ( defined $head{READ_ALL} && $head{READ_ALL} ne 'yes' ) {
            push @reasons, "審査役が、読むと決めたコードを読み切れていません(READ_ALL: $head{READ_ALL})";
        }
        if ( defined $head{FINDINGS} ) {
            if ( $head{FINDINGS} !~ /\A\d+\z/ ) {
                push @reasons, "報告の欄 FINDINGS を読めません: $head{FINDINGS}";
            }
            elsif ( $head{FINDINGS} != @sections ) {
                push @reasons, sprintf 'FINDINGS の数(%d)と、指摘の数(%d)が違います', $head{FINDINGS}, scalar @sections;
            }
        }
        my $expect = 1;
        for my $s (@sections) {
            my $n = $s->{n};
            push @reasons, "指摘の番号が順に並んでいません: FINDING $n" if $n != $expect;
            $expect++;
            my ( %f, @desc, @bad );
            for my $l ( @{ $s->{lines} } ) {
                if ( $l =~ /\A- (KIND|PLACE|SAME_AS):[ \t]*(.*?)[ \t]*\z/ ) {
                    push @bad, $1 if exists $f{$1};
                    $f{$1} = $2;
                }
                else { push @desc, $l }
            }
            my $desc = join "\n", @desc;
            $desc =~ s/\A\s+//;
            $desc =~ s/\s+\z//;
            push @bad, 'KIND'    unless defined $f{KIND}    && $KIND_OK{ $f{KIND} };
            push @bad, 'PLACE'   unless defined $f{PLACE}   && $f{PLACE} =~ /\A\S+:\d+(?:-\d+)?\z/;
            push @bad, 'SAME_AS' unless defined $f{SAME_AS} && $f{SAME_AS} =~ /\A(?:none|[A-Za-z0-9]+-\d+)\z/;
            push @bad, '説明'     unless length $desc;
            my %u;
            @bad = grep { !$u{$_}++ } @bad;
            if (@bad) {
                push @reasons, "FINDING $n の欄を読めません: " . join( ' ', @bad );
                next;
            }
            push @findings, { n => $n, kind => $f{KIND}, place => $f{PLACE}, same_as => $f{SAME_AS}, description => $desc };
        }
    }

    my $out_path = $path;
    utf8::decode($out_path);
    return {
        status     => @reasons ? 'incomplete' : 'complete',
        transcript => $out_path,
        model      => $model,
        findings   => \@findings,
        reasons    => \@reasons,
        forwarded  => \@forwarded,
    };
}

my @results = map { check_part($_) } 0 .. $#parts;

# 受け持ちが1つなら、その結果をそのまま答える
if ( @results == 1 ) {
    my $r = $results[0];
    emit( { map { $_ => $r->{$_} } qw(status transcript reasons forwarded) } ) if $r->{status} ne 'complete';
    emit( { map { $_ => $r->{$_} } qw(status transcript model findings forwarded) } );
}

# 受け持ちが2つ以上なら、受け持ちの結果をまとめる
my ( %seen_forwarded, @forwarded );
push @forwarded, grep { !$seen_forwarded{$_}++ } @{ $_->{forwarded} } for @results;
my @transcripts = map { $_->{transcript} } @results;
my $part_count  = @results;
my @reasons;
for my $i ( 0 .. $#results ) {
    push @reasons, map { sprintf '受け持ち %d/%d: %s', $i + 1, $part_count, $_ } @{ $results[$i]{reasons} };
}
emit( { status => 'incomplete', transcript => \@transcripts, reasons => \@reasons, forwarded => \@forwarded } ) if @reasons;
my ( @findings, %seen_model );
for my $r (@results) {
    push @findings, { %$_, n => scalar(@findings) + 1 } for @{ $r->{findings} };
}
my $models = join ', ', grep { !$seen_model{$_}++ } map { $_->{model} } @results;
emit( { status => 'complete', transcript => \@transcripts, model => $models, findings => \@findings, forwarded => \@forwarded } );
