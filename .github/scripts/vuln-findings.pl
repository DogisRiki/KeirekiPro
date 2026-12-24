#!/usr/bin/env perl
# =====================================================================
# 脆弱性の審査の指摘と、非公開のリポジトリの Issue と、開発者の操作を突き合わせる。脆弱性の Issue の本文とコメントを作る
#
# 使い方: perl vuln-findings.pl <サブコマンド> [--<名前>=<値>…]
#   GitHub とは通信しない。呼ぶ側が GitHub から読んだ JSON をファイルで渡し、GitHub への操作は、その一覧を出すだけである。
#   コードを読むサブコマンドは、リポジトリの中で動かす。git には何も書かない。
#
# サブコマンド:
#   query      Issue を読む GraphQL の問い合わせを出す(変数は owner と name)
#   now        今の時刻から60秒を引いた時刻を出す。Issue を読んだ時刻として控える。GitHub と時計がずれていても、
#              読んだあとの操作を見落とさないためである
#   state      標準入力の contents API の答えから、署名の合う状態を JSON で出す。署名が合わなければ、
#              file_sha と invalid だけを出す。--pushed が ci でないときも同じ。環境変数: STATE_KEY   引数: --path --pushed
#   commit     標準入力の commits API の答えから、最初のコミットを出す。1つも無ければ何も出さない
#   pushed     標準入力の activity API の答えから、コミットとそのあとの push を、すべて CI が行ったかを出す。引数: --commit
#              ci は、すべて CI が行った。other は、CI のほかが行ったものがある。unknown は、コミットの記録がまだ無い
#   prs        マージ済みかを調べる必要がある PR の番号を1行ずつ出す。引数: --issues --accounts
#   decide     審査するか、審査せずに判定し直すかを決めて JSON で出す。--branch は PR のブランチの名前で、直すと
#              記録した Issue を探すのに使う(known と targets も同じ)
#              引数: --state --issues --accounts --merged --pr --head --base --tree --change --need --again [--branch]
#   known      審査役に渡す、すでに知られている指摘の一覧を出す
#              引数: --issues --accounts --merged --pr --head --tree [--branch]
#   targets    PR が直すはずのアプリのコードの Issue の番号を、空白で区切って1行で出す。引数: --issues --accounts --branch
#   plan       審査の結果か、判定し直しから、GitHub への操作の一覧と判定を JSON で出す
#              引数: --meta --outcome --state --issues --accounts --merged --people --repo
#   ops        plan の操作を、--dir のフォルダに1つずつ書き出す。引数: --plan --dir
#   finish     保存する状態のファイルの中身を base64 で出す。環境変数: STATE_KEY
#              引数: --meta --outcome --state --plan --dir --path --checked-at --failed
#   anchor     コードの控えを JSON で出す。引数: --commit --place(<パス>:<行>[-<行>])
#   operated   前に判定したあとの、人の最後の操作の時刻を出す。無ければ何も出さない
#              引数: --state --issues --accounts --pr
#   abandoned  マージされずに閉じた PR が残した Issue の番号を1行ずつ出す。引数: --issues --accounts --closed
#   people     知らせを届ける開発者の名前を1行ずつ出す。標準入力は collaborators か assignees の答え。引数: --accounts
#   report     Claude か CI が見つけた脆弱性の Issue を作る JSON を出す。同じ脆弱性の Issue があれば、{"same":<番号>} を出す
#              引数: --issues --accounts --kind --title --text(本文のファイル) --commit --tree、
#              --place(<パス>:<行>[-<行>])か --setting(リポジトリの外の設定の場所の文)のどちらか。
#              --people(people の出力のファイル)を渡すと、本文でその開発者に知らせる
#   issue      1つの Issue を {"area":<場所の種類>,"open":<開いていれば 1>,"text":<読む文>} の JSON で出す
#              引数: --issues --accounts --number --commit --tree --repo(Issue のあるリポジトリ)
#   fix        Issue を直すブランチと、出荷の前の審査の合否のコメントを作る JSON を出す
#              引数: --branch --result(pass か fail) --text
#   text       コメントを作る JSON を出す。引数: --text
#   fixes      直すブランチを記録した、開いている Issue を「<番号> <場所の種類> <記録の時刻> <ブランチ>」の形で1行ずつ出す
#              引数: --issues --accounts
#   closing    マージされた PR で Issue を閉じるかを決め、操作を JSON で出す。済んでいれば {"action":"none"} を出す
#              引数: --issues --accounts --number --pr --state --files(PR が変えたファイルの一覧) --repo
#
# 終了コード: 0 は成功、2 は失敗(引数か JSON の形の違い、git の失敗)
#
# テスト: .github/scripts/tests/test-vuln-findings.sh
# =====================================================================
use strict;
use warnings;
use utf8;
use Digest::SHA qw(hmac_sha256_hex sha256_hex);
use JSON::PP ();
use MIME::Base64 qw(decode_base64 encode_base64);
use POSIX qw(strftime);

my $CI_LOGIN     = 'keirekipro-ci';
my $EXISTING     = 'origin/existing';
my $STATE_MARK   = 'vuln-review-ci-state';
my $SIGN_MARK    = 'vuln-review-ci-sig';
my $REPORTS_LINE = '<!-- vuln-review-ci-reports -->';
my $DESC_START   = '<!-- vuln-description-start -->';
my $DESC_END     = '<!-- vuln-description-end -->';
my $UNKNOWN      = '不明';

# 指摘が残った審査がこの回数続くか、同じ変更の審査がこの回数続けて済まなかったら、again が無ければ審査を始めない
my $REMAINING_LIMIT  = 3;
my $INCOMPLETE_LIMIT = 3;

my %KIND_NAME = (
    'authentication'      => 'ログインの確認',
    'authorization'       => '権限の確認',
    'injection'           => 'インジェクション',
    'xss'                 => 'クロスサイトスクリプティング',
    'request-forgery'     => 'リクエストの偽造',
    'data-exposure'       => '情報の漏えい',
    'file-handling'       => 'ファイルの扱い',
    'cryptography'        => '暗号の使い方',
    'resource-exhaustion' => 'サーバの資源の使い切り',
    'logic'               => '処理の誤り',
    'other'               => 'その他',
);
# 脆弱性のある場所の種類。aws と dev と setting は、CI の審査の対象にならない
my %AREA_NAME = (
    app     => 'アプリのコード',
    aws     => 'AWS の設定',
    dev     => '開発の仕組み',
    setting => 'リポジトリの外の設定',
);
my %FIX_RESULT = (gone => '残っていない', remains => 'まだ残っている', unknown => '判定できない');
my %ORIGIN_NAME = (
    pr       => 'この PR が作った',
    existing => 'この PR の前からあった',
    unknown  => 'この PR が作ったか前からあったかを決められない',
);

my $JSON = JSON::PP->new->utf8->canonical;
my %OPT;

sub fail {
    my ($reason) = @_;
    binmode STDERR, ':encoding(UTF-8)';
    print STDERR "vuln-findings: $reason\n";
    exit 2;
}

sub option {
    my ($name) = @_;
    defined $OPT{$name} or fail("引数 --$name がありません");
    return $OPT{$name};
}

sub read_file {
    my ($file) = @_;
    open my $in, '<:raw', $file or fail("ファイルを読めません: $file");
    my $text = do { local $/; <$in> };
    close $in;
    return $text // '';
}

sub read_json {
    my ($file) = @_;
    my $value = eval { $JSON->decode(read_file($file)) };
    ref $value eq 'HASH' or fail("JSON の形が違います: $file");
    return $value;
}

sub print_json { print $JSON->encode($_[0]), "\n" }

# HTML のコメントの中に入れる JSON。「-->」で終わりと読まれないように、「>」を書き換える
sub mark_json {
    my ($value) = @_;
    (my $text = $JSON->encode($value)) =~ s/>/\\u003e/g;
    utf8::decode($text);
    return $text;
}

sub list_of { return ref $_[0] eq 'ARRAY' ? @{ $_[0] } : () }

my %BLOB;

# 使い方: blob(<コミットか木>, <パス>)   ファイルの中身を返す。無ければ undef を返す
sub blob {
    my ($treeish, $path) = @_;
    my $key = "$treeish:$path";
    return $BLOB{$key} if exists $BLOB{$key};
    fail("コミットか木の ID の形が違います: $treeish") unless $treeish =~ /\A[0-9a-f]{40,64}\z/;
    open my $err, '>&', \*STDERR or fail('標準エラーを控えられません');
    open STDERR, '>', '/dev/null' or fail('/dev/null を開けません');
    my $text;
    if (open my $in, '-|:raw', 'git', 'cat-file', 'blob', $key) {
        $text = do { local $/; <$in> };
        $text //= '';
        $text = undef unless close $in;
    }
    open STDERR, '>&', $err or fail('標準エラーを戻せません');
    return $BLOB{$key} = $text;
}

# 関数か宣言の最初の行と見なす形。Go と TypeScript の文字列の中にある、字下げの無い行を、見出しと取り違えないように、語を並べる
my %HEADER = (
    go => qr/\A(?:func|type|var|const|import|package)\b/,
    ts => qr/\A(?:export|import|const|let|var|function|async|abstract|class|interface|type|enum|declare)\b/,
    tf => qr/\A[a-z_]+\b[^=]*\{/,
);
my %LANGUAGE = (go => 'go', ts => 'ts', tsx => 'ts', js => 'ts', jsx => 'ts', mjs => 'ts', tf => 'tf');

# 使い方: block(<行の配列>, <拡張子>, <最初の行>, <最後の行>)
#   行の範囲を含む関数か宣言のまとまりの、最初と最後の行を返す。まとまりを決められなければ、ファイルの全体を返す
sub block {
    my ($lines, $extension, $first, $last) = @_;
    my @whole = (1, scalar @$lines);
    my $language = $LANGUAGE{ lc $extension } or return @whole;
    my $header = $HEADER{$language};
    my $start = $first;
    $start-- while $start >= 1 && $lines->[ $start - 1 ] !~ $header;
    return @whole if $start < 1;
    # 前にあるバッククォートの数が奇数なら、見出しに見えた行は、複数行の文字列の中にある
    my $quotes = join("\n", @$lines[ 0 .. $start - 2 ]) =~ tr/`//;
    return @whole if $start > 1 && $quotes % 2;
    # 見出しと指摘の行の間でまとまりが終わっていれば、指摘の行は、そのまとまりの外にある
    my $closes = sub { $_[0] =~ /\A[)}\]]/ && $_[0] !~ /[({\[]\s*\z/ };
    for my $n ($start .. $first - 1) { return @whole if $closes->($lines->[ $n - 1 ]) }
    for my $n ($last .. @$lines) {
        return ($start, $n - 1) if $n > $last && $lines->[ $n - 1 ] =~ $header;
        return ($start, $n) if $closes->($lines->[ $n - 1 ]);
    }
    return ($start, scalar @$lines);
}

# 使い方: safe_block(<行の配列>, <拡張子>, <最初の行>, <最後の行>)
#   block の範囲を返す。複数の行にまたがる文字列の途中で切れた範囲は当てにできないので、ファイルの全体を返す
sub safe_block {
    my ($lines) = @_;
    my ($start, $end) = block(@_);
    my $quotes = () = join("\n", @$lines[ $start - 1 .. $end - 1 ]) =~ /`/g;
    return $quotes % 2 ? (1, scalar @$lines) : ($start, $end);
}

sub parse_place {
    my ($place) = @_;
    my ($path, $first, $last) = ($place // '') =~ /\A(\S+):(\d+)(?:-(\d+))?\z/ or return;
    $last //= $first;
    return if $first < 1 || $last < $first || $path =~ m{\A/|(?:\A|/)\.\.(?:/|\z)};
    return ($path, $first + 0, $last + 0);
}

# 使い方: make_anchor(<コミットか木>, <場所>)   コードの控えを返す。ファイルか行が無ければ undef を返す
sub make_anchor {
    my ($treeish, $place) = @_;
    my ($path, $first, $last) = parse_place($place) or return undef;
    my $text = blob($treeish, $path);
    return undef unless defined $text;
    my @lines = split /\n/, $text;
    return undef if $last > @lines;
    my ($extension) = $path =~ /\.([^.\/]+)\z/;
    my ($start, $end) = safe_block(\@lines, $extension // '', $first, $last);
    return {
        path  => $path,
        lines => $end - $start + 1,
        block => sha256_hex(join "\n", @lines[ $start - 1 .. $end - 1 ]),
        file  => sha256_hex($text),
        from  => $first - $start,
        to    => $last - $start,
    };
}

# 使い方: anchor_holds(<コミットか木>, <控え>)
#   控えたコードが変わらずに残っていれば真を返す。同じまとまりが2つ以上あり、どれが控えたものかを決められないときは、
#   ファイルの全体が同じときだけ真を返す
sub anchor_holds {
    my ($treeish, $anchor) = @_;
    return 0 unless ref $anchor eq 'HASH' && defined $anchor->{path} && !ref $anchor->{path};
    my $size = $anchor->{lines} // '';
    return 0 unless $size =~ /\A[1-9]\d*\z/ && ($anchor->{block} // '') =~ /\A[0-9a-f]{64}\z/;
    my $text = blob($treeish, $anchor->{path});
    return 0 unless defined $text;
    return 1 if sha256_hex($text) eq ($anchor->{file} // '');
    my @lines = split /\n/, $text;
    my $same = 0;
    for my $start (0 .. @lines - $size) {
        $same++ if sha256_hex(join "\n", @lines[ $start .. $start + $size - 1 ]) eq $anchor->{block};
    }
    return $same == 1;
}

sub query {
    return <<'EOF';
query($owner: String!, $name: String!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    issues(first: 50, after: $endCursor, orderBy: {field: CREATED_AT, direction: ASC}) {
      pageInfo { hasNextPage endCursor }
      nodes {
        number title state stateReason createdAt body lastEditedAt
        author { login __typename }
        editor { login __typename }
        labels(first: 50) { nodes { name } }
        comments(last: 100) { nodes { body createdAt lastEditedAt } }
        timelineItems(last: 100, itemTypes: [CLOSED_EVENT, REOPENED_EVENT, LABELED_EVENT, UNLABELED_EVENT, COMMENT_DELETED_EVENT]) {
          nodes {
            __typename
            ... on ClosedEvent { createdAt stateReason actor { login __typename } }
            ... on ReopenedEvent { createdAt actor { login __typename } }
            ... on LabeledEvent { createdAt actor { login __typename } label { name } }
            ... on UnlabeledEvent { createdAt actor { login __typename } label { name } }
            ... on CommentDeletedEvent { createdAt actor { login __typename } }
          }
        }
      }
    }
  }
}
EOF
}

my %ACCOUNTS;

# 一覧が読めないか空のときは、Claude の操作を人の操作と取り違えるので、失敗にする
sub load_accounts {
    for my $line (split /\n/, read_file(option('accounts'))) {
        $line =~ s/#.*//;
        $line =~ s/\A\s+|\s+\z//g;
        $ACCOUNTS{ lc $line } = 1 if length $line;
    }
    %ACCOUNTS or fail('Claude が使うアカウントの一覧が空です');
}

sub is_human {
    my ($actor) = @_;
    return ref $actor eq 'HASH' && ($actor->{__typename} // '') eq 'User' && length($actor->{login} // '')
        && !$ACCOUNTS{ lc $actor->{login} };
}

sub is_ci {
    my ($actor) = @_;
    return ref $actor eq 'HASH' && ($actor->{__typename} // '') eq 'Bot' && ($actor->{login} // '') eq $CI_LOGIN;
}

sub load_issues {
    my $reader = JSON::PP->new->utf8;
    my @nodes;
    my $ok = eval {
        $reader->incr_parse(read_file(option('issues')));
        while (defined(my $page = $reader->incr_parse)) {
            my $found = $page->{data}{repository}{issues}{nodes};
            die "no nodes\n" unless ref $found eq 'ARRAY';
            push @nodes, @$found;
        }
        die "trailing text\n" if $reader->incr_text =~ /\S/;
        1;
    };
    $ok or fail('Issue の一覧の形が違います');
    return map { evaluate($_) } @nodes;
}

# 使い方: code_holds(<印>, <操作の時刻>, <コメントの配列>)   取り下げか直しの操作のあとに、場所と根拠のコードが変わっていなければ真を返す
#   アプリのコードは、版の箇所を消した木で比べる。ほかの場所はその木に無いので、コミットで比べる
sub code_holds {
    my ($mark, $at, $comments) = @_;
    my @evidence;
    for my $c (@$comments) {
        next if ($c->{createdAt} // '') gt $at;
        # 根拠のコメントの1行目の印は、書き換えで消せる。印の有無によらず、操作のあとの書き換えを認めない
        return 0 if ($c->{lastEditedAt} // '') gt $at;
        my ($line) = split /\r?\n/, $c->{body} // '', 2;
        next unless ($line // '') =~ /\A<!-- vuln-evidence v1 (\{.*\}) -->\z/;
        my $text = $1;
        utf8::encode($text);
        my $value = eval { $JSON->decode($text) };
        return 0 unless ref $value eq 'HASH';
        push @evidence, $value;
    }
    my @anchors = @evidence ? list_of($evidence[-1]{anchors}) : ();
    my $placed = ref $mark->{anchor} eq 'HASH';
    my $app    = $mark->{area} eq 'app';
    return ($mark->{tree} // '') eq option('tree') if $app && !(@anchors && $placed);
    if ($placed && !@anchors) {
        my $text = blob(option('head'), $mark->{anchor}{path} // '');
        return defined $text && sha256_hex($text) eq ($mark->{anchor}{file} // '');
    }
    return 0 if $placed && !anchor_holds(option($app ? 'tree' : 'head'), $mark->{anchor});
    for my $anchor (@anchors) { return 0 unless anchor_holds(option('head'), $anchor) }
    return 1;
}

# 使い方: marks_in(<印の名前>, <コメントの配列>)   コメントの1行目の印の値に、書いた時刻の at を足して返す
sub marks_in {
    my ($name, $comments) = @_;
    my @marks;
    for my $c (@$comments) {
        my ($line) = split /\r?\n/, $c->{body} // '', 2;
        next unless ($line // '') =~ /\A<!-- \Q$name\E v1 (\{.*\}) -->\z/;
        my $text = $1;
        utf8::encode($text);
        my $value = eval { $JSON->decode($text) };
        push @marks, { %$value, at => $c->{createdAt} // '' } if ref $value eq 'HASH';
    }
    return @marks;
}

# 使い方: read_mark(<本文の1行目>, <CI が作った Issue か>)   Issue の印を返す。使えない印なら undef を返す
#   Claude が起票した脆弱性は、どの PR が作ったものでもない、前からあった脆弱性として扱う
sub read_mark {
    my ($line, $by_ci) = @_;
    return undef unless ($line // '') =~ /\A<!-- vuln-(finding|report) v1 (\{.*\}) -->\z/;
    my ($type, $text) = ($1, $2);
    utf8::encode($text);
    my $mark = eval { $JSON->decode($text) };
    return undef unless ref $mark eq 'HASH';
    if ($type eq 'report') {
        return undef unless $KIND_NAME{ $mark->{kind} // '' } && $AREA_NAME{ $mark->{area} // '' } && length($mark->{place} // '');
        return { %$mark, pr => 0, origin => 'existing', report => 1 };
    }
    return undef unless $by_ci && ($mark->{pr} // '') =~ /\A\d+\z/ && $ORIGIN_NAME{ $mark->{origin} // '' };
    return { %$mark, area => 'app' };
}

# 使い方: evaluate(<Issue>)   Issue と人の操作から、今の扱いを決める
#   verdict:
#     dismissed : 人が誤りとして取り下げ、取り下げが効いている
#     moved     : 人が「前からあった」に直し、直しが効いている
#     existing  : 審査役が「前からあった」と判定した
#     open      : 直っていない指摘
#     stale     : 人の取り下げか直しのあとに、コードか文が変わった
#     void      : 人でないアカウントの操作か、人が「completed」で閉じた操作。取り下げとして扱わない
#     closed    : 直ったものとして閉じた。CI の審査の指摘では、CI が閉じたものだけを指す
#     other     : 脆弱性の Issue ではないか、CI の審査の指摘の本文を、CI のほかが書き換えた
sub evaluate {
    my ($n) = @_;
    my @events = grep { ref $_ eq 'HASH' && defined $_->{createdAt} } list_of($n->{timelineItems}{nodes});
    my @labels = map { $_->{name} // '' } list_of($n->{labels}{nodes});
    my ($closed_event) = reverse grep { ($_->{__typename} // '') eq 'ClosedEvent' } @events;
    my $human_at = '';
    for my $e (@events) {
        $human_at = $e->{createdAt} if is_human($e->{actor}) && $e->{createdAt} gt $human_at;
    }
    my %issue = (
        number   => $n->{number} + 0,
        title    => $n->{title} // '',
        is_open  => ($n->{state} // '') eq 'OPEN' ? 1 : 0,
        labels   => { map { $_ => 1 } @labels },
        human_at => $human_at,
        by_ci    => is_ci($n->{author}) ? 1 : 0,
        closed_at => $closed_event ? $closed_event->{createdAt} : '',
        verdict  => 'other',
    );
    my $body = $n->{body} // '';
    $body =~ s/\r\n/\n/g;
    my ($line) = split /\n/, $body, 2;
    my $mark = read_mark($line, $issue{by_ci}) or return \%issue;
    return \%issue if !$mark->{report} && defined $n->{lastEditedAt} && !is_ci($n->{editor});
    $issue{mark} = $mark;
    $issue{pr}   = $mark->{pr};
    $issue{body} = $body;
    ($issue{description}) = $body =~ /\Q$DESC_START\E\n(.*?)\n\Q$DESC_END\E/s;
    $issue{description} //= '';

    my @comments = grep { ref $_ eq 'HASH' } list_of($n->{comments}{nodes});
    ($issue{fix}) = reverse marks_in('vuln-fix', \@comments);
    $issue{closings} = [ marks_in('vuln-close', \@comments) ];
    $issue{comments} = \@comments;
    my $holds = sub {
        my ($at) = @_;
        # 消されたのが根拠のコメントかどうかは、記録から分からない
        return 0 if grep { ($_->{__typename} // '') eq 'CommentDeletedEvent' && $_->{createdAt} gt $at } @events;
        # CI のほかが起票した Issue の印は誰でも書ける。人が画面で読んだ種類と場所のほかまで、取り下げを効かせない
        return 0 if $mark->{report} && index($body, kind_and_place($mark)) < 0;
        return ($n->{lastEditedAt} // '') le $at && code_holds($mark, $at, \@comments);
    };
    if (!$issue{is_open}) {
        my $closed = $closed_event;
        my $reason = $n->{stateReason} // '';
        if ($closed && $reason eq 'NOT_PLANNED' && is_human($closed->{actor})) {
            $issue{verdict} = $holds->($closed->{createdAt}) ? 'dismissed' : 'stale';
        }
        elsif ($closed && $reason eq 'COMPLETED' && ($mark->{report} || is_ci($closed->{actor}))) { $issue{verdict} = 'closed' }
        else {
            $issue{verdict} = 'void';
            $issue{completed} = 1 if $reason eq 'COMPLETED';
        }
        return \%issue;
    }
    if ($mark->{report}) { $issue{verdict} = 'existing'; return \%issue }
    if (!$issue{labels}{$EXISTING}) { $issue{verdict} = 'open'; return \%issue }
    if ($mark->{origin} eq 'existing') { $issue{verdict} = 'existing'; return \%issue }
    my ($labeled) = reverse grep { ($_->{__typename} // '') eq 'LabeledEvent' && ($_->{label}{name} // '') eq $EXISTING } @events;
    if ($labeled && is_human($labeled->{actor})) {
        $issue{verdict} = $holds->($labeled->{createdAt}) ? 'moved' : 'stale';
    }
    else { $issue{verdict} = 'void' }
    return \%issue;
}

my %MERGED;

# 使い方: load_merged()   --merged のファイル(マージ済みの PR の番号を1行に1つ)を読む
sub load_merged { %MERGED = map { $_ => 1 } grep { length } split /\n/, read_file(option('merged')) }

sub in_main {
    my ($issue) = @_;
    return 0 unless $issue->{mark} && $issue->{is_open};
    return 1 if $issue->{verdict} eq 'existing' || $issue->{verdict} eq 'moved' || $MERGED{ $issue->{pr} };
    return $issue->{verdict} eq 'stale' && $issue->{labels}{$EXISTING} ? 1 : 0;
}

# 使い方: targets(<Issue…>)   PR が直すはずのアプリのコードの Issue を返す。ブランチは、Claude が push の前に Issue に記録する
sub targets {
    my $branch = $OPT{branch} // '';
    return grep {
        length $branch && $_->{mark} && $_->{is_open} && $_->{mark}{area} eq 'app' && ($_->{fix}{branch} // '') eq $branch
    } @_;
}

sub passes { return $_[0]{verdict} =~ /\A(?:dismissed|moved|existing)\z/ }

# 使い方: blocks(<own_issues の要素>)   PR を止める指摘なら真を返す
#   審査役が「前からあった」と判定した指摘は、あとで直って Issue が閉じても、PR を止めない
sub blocks {
    my ($issue) = @_;
    return 0 if $issue->{recorded}{main};
    return $issue->{verdict} ne 'dismissed' if $issue->{recorded}{made};
    return 0 if passes($issue);
    return !($issue->{mark} && $issue->{mark}{origin} eq 'existing' && !$issue->{is_open} && $issue->{labels}{$EXISTING});
}

# 使い方: entry_of(<own_issues の要素>)   審査をしなかったときに、状態に書き直す1件を返す
sub entry_of {
    my ($issue) = @_;
    return $issue->{recorded} if $issue->{recorded}{main};
    my $f = $issue->{mark} // $issue->{recorded};
    my $entry = entry($issue->{number}, { %$f, origin => $issue->{verdict} eq 'moved' ? 'existing' : $f->{origin} }, blocks($issue));
    $entry->{made} = 1 if $issue->{recorded}{made};
    return $entry;
}

# 使い方: own_issues(<状態>, <PR の番号>, <Issue…>)
#   この PR の指摘の Issue を返す。状態に書いた Issue は、本文を書き換えられていても、見つからなくても、この PR の指摘に数える
sub own_issues {
    my ($state, $pr, @issues) = @_;
    my %by_number = map { $_->{number} => $_ } grep { $_->{by_ci} || $_->{mark} } @issues;
    my (%seen, @own);
    for my $recorded (list_of($state->{issues})) {
        my $number = $recorded->{number};
        next if $seen{$number}++;
        my $issue = $by_number{$number} // { number => $number, verdict => 'other', missing => 1, human_at => '' };
        push @own, { %$issue, recorded => $recorded };
    }
    for my $issue (@issues) {
        next unless $issue->{mark} && $issue->{pr} == $pr && $issue->{verdict} ne 'closed';
        push @own, $issue unless $seen{ $issue->{number} }++;
    }
    return @own;
}

sub operated_after {
    my ($state, @own) = @_;
    return grep { $_->{human_at} gt ($state->{checked_at} // '') } @own;
}

sub signature {
    my ($path, $text) = @_;
    my $key = $ENV{STATE_KEY} // '';
    length $key or fail('環境変数 STATE_KEY がありません');
    return hmac_sha256_hex("$path\n$text", $key);
}

# 標準入力の、ページごとの配列が続く JSON を読み、要素をすべて返す
sub read_pages {
    my $reader = JSON::PP->new->utf8;
    my @items;
    my $ok = eval {
        $reader->incr_parse(do { local $/; <STDIN> });
        while (defined(my $page = $reader->incr_parse)) {
            die "not an array\n" unless ref $page eq 'ARRAY' && !grep { ref $_ ne 'HASH' } @$page;
            push @items, @$page;
        }
        die "trailing text\n" if $reader->incr_text =~ /\S/;
        1;
    };
    $ok or fail('GitHub の答えの形が違います');
    return @items;
}

sub cmd_commit {
    my ($commit) = read_pages();
    return unless $commit;
    ($commit->{sha} // '') =~ /\A[0-9a-f]{40,64}\z/ or fail('コミットの一覧の形が違います');
    print "$commit->{sha}\n";
}

# 記録は新しい順に並ぶ。コミットのあとに CI のほかの push があれば、その push が prs/ の下を変えたかどうかによらず
# other にする。古い中身を採ったマージのコミットは、prs/ の下のファイルの履歴に現れないためである
sub cmd_pushed {
    my $commit = option('commit');
    my $other;
    for my $record (read_pages()) {
        my $type = $record->{activity_type} // '';
        if (!length $commit) {
            next unless $type =~ /\A(?:force_push|branch_deletion)\z/;
            print "other\n";
            return;
        }
        # 履歴の最後には、ブランチを作った人の記録が必ずある。コミットの記録が出ていないだけのときと分けるため、最後まで探す
        $other = 1 if $type ne 'push' || lc(($record->{actor} || {})->{login} // '') ne "$CI_LOGIN\[bot]";
        if (($record->{after} // '') eq $commit) { print $other ? "other\n" : "ci\n"; return }
    }
    print length $commit ? "unknown\n" : "ci\n";
}

sub cmd_state {
    my $res = eval { $JSON->decode(do { local $/; <STDIN> }) };
    ref $res eq 'HASH' && defined $res->{content} && defined $res->{sha} or fail('状態のファイルの答えの形が違います');
    my $bytes = decode_base64($res->{content});
    my $state = { invalid => 1 };
    if ($bytes =~ /\A(.*\n)<!-- \Q$SIGN_MARK\E ([0-9a-f]{64}) -->\n\z/s) {
        my ($text, $sign) = ($1, $2);
        if (option('pushed') eq 'ci' && signature(option('path'), $text) eq $sign && $text =~ /\A<!-- \Q$STATE_MARK\E (\{[^\n]*\}) -->\n/) {
            my $value = eval { $JSON->decode($1) };
            if (ref $value eq 'HASH') {
                $state = $value;
                my ($reports) = $text =~ /^\Q$REPORTS_LINE\E\n(.*)\z/ms;
                $reports //= '';
                utf8::decode($reports);
                $state->{reports} = $reports;
            }
        }
    }
    $state->{file_sha} = $res->{sha};
    $state->{unseen} = 1 if option('pushed') eq 'unknown';
    print_json($state);
}

sub cmd_prs {
    # 判定に使うのは PR の番号だけなので、コードを比べる相手には、どのファイルも無い空の木を渡す
    $OPT{$_} = '4b825dc642cb6eb9a060e54bf8d69288fbee4904' for qw(tree head);
    load_accounts();
    my %prs = map { $_->{pr} => 1 } grep { $_->{mark} && $_->{is_open} && $_->{mark}{origin} ne 'existing' } load_issues();
    print "$_\n" for sort { $a <=> $b } keys %prs;
}

sub count_of {
    my ($value) = @_;
    return defined $value && !ref $value && $value =~ /\A\d+\z/ ? $value + 0 : 0;
}

sub cmd_decide {
    load_accounts();
    load_merged();
    my $state = read_json(option('state'));
    my $need  = option('need') eq 'true';
    my @issues = load_issues();
    my @own   = own_issues($state, option('pr'), @issues);
    # 直すはずの Issue を審査のあとに記録したときは、直ったかをまだ誰も判定していない
    my %judged = map { $_->{number} => 1 } list_of($state->{targets});
    my $unjudged = grep { !$judged{ $_->{number} } } targets(@issues);
    my @blocked = grep { blocks($_) } @own;
    my $stale   = grep { $_->{verdict} =~ /\A(?:stale|other)\z/ } @blocked;
    my $status  = $state->{status} // '';
    my $count   = count_of($state->{remaining_count});
    my $incomplete = count_of($state->{incomplete_count});
    $count = 0 if operated_after($state, @own);

    my $answer = sub {
        my ($action, $halt) = @_;
        print_json({ action => $action, halt => $halt // '', remaining_count => $count, incomplete_count => $incomplete });
    };
    if (option('again') eq 'true') {
        ($count, $incomplete) = (0, 0);
        return $answer->('review');
    }
    if (!length $status) {
        $incomplete = 0;
        return $answer->($need || $state->{invalid} || @blocked || $unjudged ? 'review' : 'none');
    }
    return $answer->('none') if !$need && !@blocked && !$unjudged;
    my $same_change = ($state->{change} // '') eq option('change');
    my $same_tree   = $same_change && ($state->{tree} // '') eq option('tree') && ($state->{base} // '') eq option('base');
    if ($same_change && !$stale && !$unjudged && $status =~ /\A(?:remaining|recorded)\z/) {
        return $answer->('settle') if @blocked || $same_tree;
    }
    return $answer->('settle', 'limit') if $count >= $REMAINING_LIMIT;
    if ($same_change && $status =~ /\A(?:incomplete|unavailable|unfiled)\z/) {
        return $answer->('settle', 'stuck') if $incomplete >= $INCOMPLETE_LIMIT;
    }
    else { $incomplete = 0 }
    $answer->('review');
}

sub cmd_known {
    load_accounts();
    load_merged();
    my $pr = option('pr');
    binmode STDOUT, ':encoding(UTF-8)';
    print "# すでに知られている指摘\n\n";
    my $n = 0;
    my @issues = load_issues();
    my %target = map { $_->{number} => 1 } targets(@issues);
    for my $issue (@issues) {
        my $mark = $issue->{mark} or next;
        next if $issue->{verdict} eq 'closed' || $mark->{area} ne 'app';
        next if $issue->{pr} != $pr && $issue->{verdict} !~ /\A(?:dismissed|moved)\z/ && !in_main($issue)
            && !$target{ $issue->{number} };
        my ($path) = parse_place($mark->{place}) or next;
        my $gone = !defined blob(option('tree'), $path);
        next if $gone && (!$issue->{is_open} || $issue->{verdict} eq 'moved');
        print "## vuln-$issue->{number}\n\n- 種類: $mark->{kind}\n- 場所: $mark->{place}\n";
        print "- この PR が直すはずの脆弱性: はい\n" if $target{ $issue->{number} };
        print "- 今のコード: このファイルは、今のコードに無い\n" if $gone;
        print "\n$issue->{description}\n\n";
        $n++;
    }
    print "すでに知られている指摘はありません。\n" unless $n;
}

sub cmd_targets {
    $OPT{$_} = '4b825dc642cb6eb9a060e54bf8d69288fbee4904' for qw(tree head);
    load_accounts();
    print join(' ', map { $_->{number} } targets(load_issues())), "\n";
}

# Issue の本文とコメントに入れる文。人への知らせ、公開の PR とのつながり、印の偽造が起きないようにする
sub safe_text {
    my ($text) = @_;
    $text =~ s/<!--/&lt;!--/g;
    $text =~ s/@(?=\w)/@\x{200B}/g;
    $text =~ s{github\.com/}{github.com\x{200B}/}g;
    return $text;
}

sub issue_title {
    my ($f) = @_;
    return "$KIND_NAME{ $f->{kind} }: $f->{place}(PR $f->{pr} の審査)";
}

sub kind_and_place { return "- 種類: $KIND_NAME{ $_[0]{kind} }(`$_[0]{kind}`)\n- 場所: `$_[0]{place}`\n" }

sub notify_line { return @_ ? "\n知らせる開発者: " . join(' ', map { "\@$_" } @_) . "\n" : '' }

sub issue_body {
    my ($f, $repo, @people) = @_;
    my %mark = map { $_ => $f->{$_} } qw(kind place origin tree anchor);
    $mark{pr} = $f->{pr} + 0;
    my $body = "<!-- vuln-finding v1 " . mark_json(\%mark) . " -->\n" . kind_and_place($f);
    $body .= "- いつからあるか: $ORIGIN_NAME{ $f->{origin} }\n";
    $body .= "- 見つけた審査: PR $f->{pr}(`https://github.com/$repo/pull/$f->{pr}`)\n\n";
    $body .= "## 何が起きるか\n\n$DESC_START\n$f->{description}\n$DESC_END\n\n";
    if ($f->{origin} eq 'existing') {
        $body .= "## この Issue の扱い\n\nPR $f->{pr} のマージは止まりません。\n\n";
    }
    else {
        $body .= "## この Issue の扱い\n\nこの脆弱性を直すまで、PR $f->{pr} はマージされません。直したことを審査が確かめると、CI がこの Issue を閉じます。\n\n"
            . "PR $f->{pr} の前からあった脆弱性のときは、右の「Labels」で `$EXISTING` を付けてください。PR は止まらなくなり、この Issue は開いたまま残ります。ラベルを外すと取り消せます。\n\n";
    }
    $body .= "指摘が誤りのときは、「Close issue」の右の▾から「Close as not planned」を選んで閉じてください。「Reopen issue」で取り消せます。\n\n"
        . "この本文は書き換えないでください。書き換えると、上の操作が効かなくなります。操作のあとに、下のコメントを書き換えるか消したときも同じです。\n";
    return $body . notify_line(@people);
}

my @OPS;

sub add_op {
    my ($method, $path, $payload, $create) = @_;
    push @OPS, { method => $method, path => $path, payload => $payload, defined $create ? (create => $create) : () };
}

sub comment_op { add_op('POST', "issues/$_[0]/comments", { body => $_[1] }) }

sub reopen_op {
    my ($issue, $why) = @_;
    add_op('PATCH', "issues/$issue->{number}", { state => 'open' });
    comment_op($issue->{number}, $why);
}

sub unlabel_op {
    my ($number, $label) = @_;
    $label =~ s{/}{%2F};
    add_op('DELETE', "issues/$number/labels/$label", undef);
}

# 使い方: undo_void(<Issue>)   取り下げとして扱わない操作を元に戻し、理由を書く
sub undo_void {
    my ($issue) = @_;
    if (!$issue->{is_open}) {
        reopen_op(
            $issue,
            $issue->{verdict} eq 'closed' ? 'PR がまた開いたので、この Issue を開き直しました。'
            : $issue->{completed}
            ? '直ったことは CI の審査が確かめるので、この Issue を開き直しました。指摘が誤りのときは、「Close as not planned」を選んで閉じてください。'
            : 'この Issue を閉じた操作は、開発者のアカウントで行われたものではないので、開き直しました。'
        );
    }
    elsif ($issue->{labels}{$EXISTING}) {
        unlabel_op($issue->{number}, $EXISTING);
        comment_op($issue->{number}, "`$EXISTING` は、開発者のアカウントで付けられたものではないので、外しました。");
    }
}

sub merge_findings {
    my @merged;
    for my $f (@_) {
        my ($same) = grep { same_finding($_, $f) } @merged;
        if (!$same) { push @merged, $f; next }
        # 判定が分かれたときは、PR を止めるほうを採る
        $same->{origin} = $f->{origin} if $same->{origin} eq 'existing';
        $same->{same_as} = $f->{same_as} if $same->{same_as} eq 'none';
        $same->{description} .= "\n\n---\n\n$f->{description}" if index($same->{description}, $f->{description}) < 0;
    }
    return @merged;
}

sub same_finding {
    my ($x, $y) = @_;
    return 0 if $x->{kind} ne $y->{kind};
    my ($xp, $x1, $x2) = parse_place($x->{place});
    my ($yp, $y1, $y2) = parse_place($y->{place});
    return $x->{place} eq $y->{place} unless defined $xp && defined $yp;
    return 0 if $xp ne $yp;
    return 1 if $x->{same_as} ne 'none' && $x->{same_as} eq $y->{same_as};
    return $x1 <= $y2 && $y1 <= $x2;
}

sub same_block {
    my ($f, $anchor) = @_;
    return ref $f->{anchor} eq 'HASH' && ref $anchor eq 'HASH'
        && $f->{anchor}{path} eq ($anchor->{path} // '') && $f->{anchor}{block} eq ($anchor->{block} // '');
}

sub same_lines {
    my ($f, $anchor) = @_;
    return same_block($f, $anchor) && $f->{anchor}{from} <= $anchor->{to} && $anchor->{from} <= $f->{anchor}{to};
}

# 使い方: carried_over(<指摘>, <Issue>, <審査役がこの Issue の番号を書いたか>)
#   Issue のコードが元の場所から無くなり、指摘が、それを別のファイルに移した先の同じ脆弱性なら真を返す。
#   ファイルが残っているときは、審査役の番号だけでは結び付けない。写しを足した PR の穴を、元の穴と取り違えないためである
sub carried_over {
    my ($f, $issue, $named) = @_;
    my $mark = $issue->{mark};
    return 0 unless $issue->{is_open} && $issue->{verdict} ne 'moved' && $mark->{kind} eq $f->{kind};
    my ($from) = parse_place($mark->{place});
    my ($to)   = parse_place($f->{place});
    return 0 unless defined $from && defined $to && $from ne $to && !anchor_holds($f->{tree}, $mark->{anchor});
    return 1 if $named && !defined blob($f->{tree}, $from);
    return 0 unless ref $mark->{anchor} eq 'HASH';
    return same_lines($f, { %{ $mark->{anchor} }, path => $to });
}

# 使い方: find_issue(<指摘>, <Issue の配列>)   指摘と同じ脆弱性の Issue を返す
#   main に残っている指摘とは、審査役が「前からあった」と判定したときだけ結び付ける。
#   前からあった行の脆弱性でも、PR が攻撃を届くようにすれば、PR が作ったものになるためである。
#   人が取り下げたか「前からあった」に直した指摘とは、コードが変わるまで、審査役の判定によらず結び付ける
sub find_issue {
    my ($f, $issues) = @_;
    my ($path) = parse_place($f->{place});
    my @usable = grep {
        my $settled = $_->{verdict} =~ /\A(?:dismissed|moved)\z/;
        $_->{mark} && $_->{mark}{area} eq 'app'
            && ($_->{pr} == $f->{pr} || $settled || ($f->{origin} eq 'existing' && in_main($_)))
    } @$issues;
    if ($f->{same_as} =~ /\Avuln-(\d+)\z/) {
        my $number = $1;
        for my $issue (grep { $_->{number} == $number && $_->{verdict} ne 'closed' } @usable) {
            my ($issue_path) = parse_place($issue->{mark}{place});
            next unless defined $path && defined $issue_path;
            return $issue if carried_over($f, $issue, 1);
            next unless $path eq $issue_path;
            # 人の操作が、あとから足された別の脆弱性まで通さないように、種類とコードを比べる
            next if $issue->{verdict} =~ /\A(?:dismissed|moved)\z/
                && !($issue->{mark}{kind} eq $f->{kind} && (!ref $issue->{mark}{anchor} || same_block($f, $issue->{mark}{anchor})));
            return $issue;
        }
    }
    # 審査役が番号を書き落としたときの備え。別の脆弱性を通さないように、直していない Issue だけを相手にする
    for my $issue (@usable) {
        next unless $issue->{is_open} && $issue->{verdict} ne 'moved' && $issue->{mark}{kind} eq $f->{kind};
        return $issue if defined $path ? same_lines($f, $issue->{mark}{anchor}) || carried_over($f, $issue, 0)
            : $issue->{mark}{place} eq $f->{place};
    }
    return undef;
}

sub entry {
    my ($number, $f, $blocking) = @_;
    return { number => $number, kind => $f->{kind}, place => $f->{place}, origin => $f->{origin}, blocking => $blocking ? 1 : 0 };
}

sub plan_review {
    my ($meta, $outcome, $state, $issues, $people) = @_;
    my $repo = option('repo');
    my $pr   = $meta->{pr};
    my (@entries, @created, %matched, %still);
    my @findings = map {
        my $f = {
            %$_,
            pr          => $pr,
            tree        => $meta->{tree},
            anchor      => make_anchor($meta->{tree}, $_->{place}),
            origin      => $_->{origin}  // 'unknown',
            same_as     => $_->{same_as} // 'none',
            description => safe_text($_->{description}),
        };
        $f;
    } list_of($outcome->{findings});

    # 番号のある指摘を先に結び付ける。番号の無い別の指摘に、その Issue を取られないようにするためである
    for my $f (sort { ($a->{same_as} eq 'none') <=> ($b->{same_as} eq 'none') } merge_findings(@findings)) {
        my $issue = find_issue($f, $issues);
        $still{$1} //= $f if $f->{same_as} =~ /\Avuln-(\d+)\z/;
        $still{ $issue->{number} } //= $f if $issue;
        # 1つの Issue に2つ目の指摘が当たったら、見落とさないように、別の Issue にする
        undef $issue if $issue && $matched{ $issue->{number} }++;
        if (!$issue) {
            my $title = issue_title($f);
            add_op('POST', 'issues',
                { title => $title, labels => ["origin/$f->{origin}"],
                    body => issue_body($f, $repo, @$people) },
                scalar @created);
            push @entries, { %{ entry(0, $f, $f->{origin} ne 'existing') }, create => scalar @created };
            push @created, { title => $title, origin => $f->{origin} };
            next;
        }
        my $number = $issue->{number};
        if ($issue->{pr} != $pr || $issue->{verdict} =~ /\A(?:dismissed|moved)\z/) {
            my $entry = entry($number, { %$f, origin => $issue->{verdict} eq 'dismissed' ? $issue->{mark}{origin} : 'existing' }, 0);
            # Issue の扱いがあとで変わっても、この PR を止めない印
            $entry->{main} = 1 if $issue->{pr} != $pr && $f->{origin} eq 'existing';
            # 取り下げを取り消すと PR をまた止める印。Issue は「前からあった」のままなので、Issue だけでは決められない
            $entry->{made} = 1 if $f->{origin} ne 'existing' && $issue->{mark}{origin} eq 'existing';
            push @entries, $entry;
            next;
        }
        # 一度 PR を止めた指摘は、審査役が次の審査で判定を変えても、人が直すまで止めたままにする
        $f->{origin} = $issue->{mark}{origin} if $f->{origin} eq 'existing' && $issue->{mark}{origin} ne 'existing';
        reopen_op($issue,
            $issue->{verdict} eq 'stale'
            ? '取り下げたあとに、コードか、指摘か根拠の文が変わり、審査でまた見つかったので、この Issue を開き直しました。'
            : 'この Issue の脆弱性が審査でまた見つかったので、開き直しました。') unless $issue->{is_open};
        my $labels = $issue->{labels};
        for my $label (grep { $labels->{"origin/$_"} && $_ ne $f->{origin} } sort keys %ORIGIN_NAME) {
            unlabel_op($number, "origin/$label");
            comment_op($number, "この脆弱性は PR を止めるものとして審査でまた見つかったので、`$EXISTING` を外しました。")
                if $label eq 'existing' && $issue->{is_open};
        }
        add_op('POST', "issues/$number/labels", { labels => ["origin/$f->{origin}"] }) unless $labels->{"origin/$f->{origin}"};
        my $mark = $issue->{mark};
        if ($mark->{tree} ne $f->{tree} || $mark->{place} ne $f->{place} || $mark->{origin} ne $f->{origin} || !$issue->{is_open}) {
            add_op('PATCH', "issues/$number",
                { title => issue_title($f), body => issue_body($f, $repo, @$people) });
        }
        push @entries, entry($number, $f, $f->{origin} ne 'existing');
    }

    for my $issue (own_issues($state, $pr, @$issues)) {
        next if $matched{ $issue->{number} } || $issue->{missing} || !$issue->{is_open} || !blocks($issue);
        next if $issue->{mark} && $issue->{pr} != $pr;
        add_op('PATCH', "issues/$issue->{number}", { state => 'closed', state_reason => 'completed' });
        comment_op($issue->{number},
            $issue->{mark}
            ? "PR $pr の今のコードの審査で、この脆弱性が見つからなくなったので閉じました。"
                . ($issue->{mark}{origin} eq 'pr' ? "PR $pr が作った脆弱性で、main に入っていないので、本番に出す作業は要りません。"
                    : "PR $pr の前からあった脆弱性なら、PR $pr がマージされ、所有者が `Production Release` を動かすまで、本番に残ります。"
                    . "PR $pr がマージされずに閉じたときは、「Reopen issue」で開き直してください。")
            : "本文が書き換えられていて、審査の結果と結び付けられないので閉じました。同じ脆弱性が残っていれば、審査が新しい Issue を作ります。");
    }
    my $blocking = grep { $_->{blocking} } @entries;
    return { status => $blocking ? 'remaining' : 'recorded', issues => \@entries, created => \@created, notify => @created ? 1 : 0,
        targets => judged_targets($meta, $outcome, \%still) };
}

# 使い方: judged_targets(<審査の控え>, <審査の結果>, <同じ脆弱性の指摘>)
#   直すはずの Issue ごとの判定を返す。審査役が「残っていない」と書いても、同じ脆弱性を指摘していれば、残っているとする
sub judged_targets {
    my ($meta, $outcome, $still) = @_;
    my %told = map { $_->{number} => $_ } list_of($outcome->{targets});
    return [
        map {
            my $told = $told{$_} || {};
            $still->{$_}
                ? { number => $_, result => 'remains', text => $still->{$_}{description} }
                : { number => $_, result => $told->{result} // 'unknown', text => safe_text($told->{text} // '') }
        } split / /, $meta->{targets} // ''
    ];
}

sub plan_settle {
    my ($meta, $state, $issues) = @_;
    my (@entries, $blocking);
    for my $issue (own_issues($state, $meta->{pr}, @$issues)) {
        my $blocks = blocks($issue);
        $blocking = 1 if $blocks;
        push @entries, entry_of($issue);
        # 前からあった指摘の Issue は、直って閉じたものなら閉じたままにする。人でないアカウントの取り下げだけを元に戻す
        undo_void($issue) if $blocks
            ? $issue->{verdict} eq 'void' || $issue->{verdict} eq 'closed'
            : $issue->{verdict} eq 'void' && !$issue->{completed} && !$issue->{recorded}{main};
    }
    my $same = ($state->{tree} // '') eq $meta->{tree} && ($state->{base} // '') eq $meta->{base};
    my $pass = !$blocking && !$meta->{halt} && $same;
    my $status = $pass ? 'recorded' : $meta->{halt} ? $state->{status} : 'remaining';
    # 止める指摘が無くなったのに合格にできないのは、分かれ目が動いたときである。見張りが検査を動かし直すように、
    # 判定した時刻を進めない。審査をやめると決めたあとに人が操作したときも、審査を始め直せるように進めない
    my $again = $meta->{halt} ? $meta->{halt} eq 'limit' && operated_after($state, own_issues($state, $meta->{pr}, @$issues)) : !$blocking;
    return { status => $status, issues => \@entries, created => [], keep_checked_at => !$pass && $again ? 1 : 0 };
}

sub cmd_plan {
    my $meta = read_json(option('meta'));
    $OPT{$_} = $meta->{$_} for qw(tree head);
    load_accounts();
    load_merged();
    my $outcome = read_json(option('outcome'));
    my $state   = read_json(option('state'));
    my @issues  = load_issues();
    my @people  = grep { length } split /\n/, read_file(option('people'));
    my $plan;
    if ($outcome->{status} eq 'settle') { $plan = plan_settle($meta, $state, \@issues) }
    elsif ($outcome->{status} =~ /\A(?:remaining|recorded)\z/) { $plan = plan_review($meta, $outcome, $state, \@issues, \@people) }
    else {
        my @entries = map { entry_of($_) } own_issues($state, $meta->{pr}, @issues);
        $plan = { status => $outcome->{status}, issues => \@entries, created => [] };
    }
    $plan->{operated} = operated_after($state, own_issues($state, $meta->{pr}, @issues)) ? 1 : 0;
    $plan->{ops} = \@OPS;
    print_json($plan);
}

sub cmd_ops {
    my $plan = read_json(option('plan'));
    my $n = 0;
    for my $op (@{ $plan->{ops} }) {
        my $file = sprintf '%s/%04d', option('dir'), ++$n;
        open my $request, '>:raw', "$file.request" or fail("ファイルを書けません: $file.request");
        print {$request} "$op->{method} $op->{path}\n";
        close $request or fail("ファイルを書けません: $file.request");
        next unless defined $op->{payload};
        open my $payload, '>:raw', "$file.json" or fail("ファイルを書けません: $file.json");
        print {$payload} $JSON->encode($op->{payload});
        close $payload or fail("ファイルを書けません: $file.json");
    }
}

sub report_text {
    my ($outcome) = @_;
    my $text = '';
    # 済まなかった審査の指摘は Issue にしないので、ここに書く
    if ($outcome->{status} =~ /\A(?:incomplete|unavailable|unfiled)\z/) {
        my $n = 0;
        for my $f (list_of($outcome->{findings})) {
            $n++;
            $text .= "## 済まなかった審査の指摘 $n\n\n- 種類: $f->{kind}\n- 場所: $f->{place}\n\n$f->{description}\n\n";
        }
    }
    for my $r (list_of($outcome->{reports})) {
        $text .= "## 審査役の報告(受け持ち $r->{part} の $r->{try} 回目)\n\n````markdown\n$r->{report}\n````\n\n";
    }
    return $text;
}

sub cmd_finish {
    my $meta    = read_json(option('meta'));
    my $outcome = read_json(option('outcome'));
    my $old     = read_json(option('state'));
    my $plan    = read_json(option('plan'));
    my $settle  = $outcome->{status} eq 'settle';
    my $failed  = option('failed') eq 'true';
    my $status  = $failed ? 'unfiled' : $plan->{status};
    my $unwritten = '非公開のリポジトリの Issue に書けませんでした';
    my @reasons = grep { $_ ne $unwritten } list_of($settle ? $old->{reasons} : $outcome->{reasons});
    push @reasons, $unwritten if $failed;

    my ($n, @numbers) = (0);
    for my $op (@{ $plan->{ops} }) {
        my $file = sprintf '%s/%04d.response', option('dir'), ++$n;
        next unless defined $op->{create} && -s $file;
        my $response = eval { $JSON->decode(read_file($file)) };
        $numbers[ $op->{create} ] = $response->{number} if ref $response eq 'HASH' && ($response->{number} // '') =~ /\A\d+\z/;
    }
    my @issues;
    for my $entry (@{ $plan->{issues} }) {
        my %e = %$entry;
        $e{number} = $numbers[ delete $e{create} ] if defined $e{create};
        push @issues, \%e if $e{number};
        $failed or $e{number} or fail('作った Issue の番号を読めません');
    }
    my $n_created = 0;
    my @created = grep { $_->{number} } map { { %$_, number => $numbers[ $n_created++ ] } } @{ $plan->{created} };
    # 前の審査が起票した分も残す。Claude が、この PR で起票した Issue をすべて会話に書くのに使う
    my %listed = map { $_->{number} => 1 } @created;
    unshift @created, grep { !$listed{ $_->{number} } } list_of($old->{created});

    # 審査の途中で人が操作したときも、続いた回数を数え直す
    my $count = $plan->{operated} ? 0 : $meta->{remaining_count};

    my %state = (
        status           => $status,
        halt             => $settle ? $meta->{halt} : '',
        head             => $meta->{head},
        updated_at       => strftime('%Y-%m-%dT%H:%M:%SZ', gmtime),
        checked_at       => $plan->{keep_checked_at} ? $old->{checked_at} // '' : option('checked-at'),
        remaining_count  => $status eq 'recorded' ? 0 : $count + ($status eq 'remaining' && !$settle ? 1 : 0),
        incomplete_count => $settle ? $meta->{incomplete_count}
            : $status =~ /\A(?:incomplete|unfiled)\z/ ? $meta->{incomplete_count} + 1
            : $status eq 'unavailable' ? $meta->{incomplete_count} : 0,
        issues  => \@issues,
        created => \@created,
        reasons => \@reasons,
        targets => [ list_of($settle ? $old->{targets} : $plan->{targets}) ],
    );
    # 判定し直しではコードを審査していないので、控えを今のコードに進めない
    $state{$_} = $settle ? $old->{$_} : $meta->{$_} for qw(change base tree);
    $state{review_id} = $settle ? $old->{review_id} : $meta->{id};

    my %title = (
        recorded    => '止める指摘はありません',
        remaining   => '直していない指摘があります',
        incomplete  => '審査が済みませんでした',
        unavailable => '審査を始められませんでした',
        unfiled     => '審査は済み、起票に失敗しました',
    );
    my $text = "<!-- $STATE_MARK " . mark_json(\%state) . " -->\n# PR $meta->{pr} の脆弱性の審査: $title{$status}\n\n";
    $text .= "- 審査の番号: $state{review_id}\n- 判定したコミット: $state{head}\n- 分かれ目: $state{base}\n- 判定した時刻: $state{updated_at}\n";
    $text .= "- 指摘が残った審査が続いた回数: $state{remaining_count}\n- 審査が続けて済まなかった回数: $state{incomplete_count}\n\n";
    $text .= "指摘が残った審査が続いたので、審査をやめました。直したコードは、まだ審査していません。\n\n" if $state{halt} eq 'limit';
    $text .= "同じ変更の審査が続けて済まなかったので、審査をやめました。\n\n" if $state{halt} eq 'stuck';
    $text .= "## 理由\n\n" . join('', map { "- $_\n" } @reasons) . "\n" if @reasons;
    if (@issues) {
        $text .= "## 指摘の Issue\n\n";
        $text .= "- #$_->{number} $KIND_NAME{ $_->{kind} } `$_->{place}`: " . ($_->{blocking} ? 'PR を止めている' : 'PR を止めない') . "\n" for @issues;
        $text .= "\n";
    }
    if (@{ $state{targets} }) {
        $text .= "## 直すはずの脆弱性\n\n";
        $text .= "- #$_->{number}: $FIX_RESULT{ $_->{result} }\n" . (length $_->{text} ? "\n$_->{text}\n\n" : '') for @{ $state{targets} };
        $text .= "\n";
    }
    $text .= "$REPORTS_LINE\n" . ($settle ? $old->{reports} // '' : report_text($outcome));
    $text .= "\n" unless $text =~ /\n\z/;
    utf8::encode($text);
    $text .= "<!-- $SIGN_MARK " . signature(option('path'), $text) . " -->\n";
    print encode_base64($text, '');
}

sub cmd_operated {
    $OPT{$_} = '4b825dc642cb6eb9a060e54bf8d69288fbee4904' for qw(tree head);
    load_accounts();
    my $state = read_json(option('state'));
    return if $state->{invalid} || !length($state->{checked_at} // '');
    my ($last) = sort { $b cmp $a } map { $_->{human_at} } own_issues($state, option('pr'), load_issues());
    print "$last\n" if defined $last && $last gt $state->{checked_at};
}

sub cmd_abandoned {
    $OPT{$_} = '4b825dc642cb6eb9a060e54bf8d69288fbee4904' for qw(tree head);
    load_accounts();
    my %closed = map { $_ => 1 } grep { length } split /\n/, read_file(option('closed'));
    for my $issue (load_issues()) {
        next unless $issue->{mark} && $issue->{is_open} && $closed{ $issue->{pr} };
        # 前からあったかを決められない指摘と、人が「前からあった」に直した指摘は、main に残っているかもしれないので閉じない。
        # コードが変わったかは、ここでは見ない
        next if $issue->{mark}{origin} eq 'unknown' || ($issue->{labels}{$EXISTING} && $issue->{verdict} ne 'void');
        print "$issue->{number}\n";
    }
}

sub cmd_people {
    load_accounts();
    for my $user (read_pages()) {
        my $login = $user->{login} // '';
        print "$login\n" if ($user->{type} // '') eq 'User' && $login =~ /\A[A-Za-z0-9-]+\z/ && !$ACCOUNTS{ lc $login };
    }
}

sub cmd_anchor {
    my $anchor = make_anchor(option('commit'), option('place')) or fail('場所のコードを読めません: ' . option('place'));
    print_json($anchor);
}

sub issue_by_number {
    my ($number, @issues) = @_;
    my ($issue) = grep { $_->{number} == $number } @issues;
    return $issue && $issue->{mark} ? $issue : fail("脆弱性の Issue ではありません: $number");
}

sub cmd_report {
    load_accounts();
    $OPT{head} = option('commit');
    my ($kind, $title) = (option('kind'), option('title'));
    utf8::decode($title);
    $KIND_NAME{$kind} or fail("種類の名前が違います: $kind");
    $title =~ /\S/ or fail('題名が空です');
    my %mark = (kind => $kind, tree => option('tree'), anchor => undef);
    if (defined $OPT{setting}) {
        utf8::decode($mark{place} = $OPT{setting});
        $mark{place} =~ /\A[^\n`]*\S[^\n`]*\z/ or fail('設定の場所の文の形が違います');
        $mark{area} = 'setting';
    }
    else {
        $mark{place} = option('place');
        my ($path) = parse_place($mark{place}) or fail("場所の形が違います: $mark{place}");
        $mark{anchor} = make_anchor(option('commit'), $mark{place}) or fail("場所のコードを読めません: $mark{place}");
        $mark{area} = defined blob(option('tree'), $path) ? 'app' : $path =~ m{\Aterraform/} ? 'aws' : 'dev';
    }
    for my $issue (load_issues()) {
        my $old = $issue->{mark} or next;
        next unless $old->{kind} eq $kind && ($issue->{is_open} || $issue->{verdict} eq 'dismissed');
        next unless $mark{anchor} ? same_lines(\%mark, $old->{anchor}) : $old->{place} eq $mark{place};
        print_json({ same => $issue->{number}, verdict => $issue->{verdict} });
        return;
    }
    my $text = read_file(option('text'));
    utf8::decode($text);
    $text =~ s/\r\n/\n/g;
    $text =~ s/\A\s+|\s+\z//g;
    length $text or fail('本文が空です');
    my $body = '<!-- vuln-report v1 ' . mark_json(\%mark) . " -->\n" . kind_and_place(\%mark) . "- 場所の種類: $AREA_NAME{ $mark{area} }\n\n";
    $body .= "## 何が起きるか\n\n$DESC_START\n" . safe_text($text) . "\n$DESC_END\n\n";
    $body .= "## この Issue の扱い\n\n直すときは、新しい会話で `/start vuln-<この Issue の番号>` を打ってください。"
        . "直した PR がマージされると、CI がこの Issue を閉じます。\n\n"
        . "脆弱性ではないときは、「Close issue」の右の▾から「Close as not planned」を選んで閉じてください。"
        . "同じ脆弱性は、コードが変わるまで起票されません。「Reopen issue」で取り消せます。\n\n"
        . "直したことと、この Issue の番号と題名を、公開のリポジトリに書かないでください。\n";
    $body .= notify_line(grep { length } split /\n/, read_file($OPT{people})) if defined $OPT{people};
    print_json({ title => $title, body => $body, labels => [$EXISTING] });
}

sub cmd_issue {
    load_accounts();
    $OPT{head} = option('commit');
    my $issue = issue_by_number(option('number'), load_issues());
    my ($mark, $repo) = ($issue->{mark}, option('repo'));
    my %state = (dismissed => '脆弱性ではないとして、開発者が閉じた', closed => '直ったものとして閉じた');
    my $text = "# vuln-$issue->{number}: $issue->{title}\n\n- https://github.com/$repo/issues/$issue->{number}\n- 状態: "
        . ($issue->{is_open} ? '開いている' : $state{ $issue->{verdict} } // '閉じている') . "\n- 種類: $KIND_NAME{ $mark->{kind} }\n"
        . "- 場所: `$mark->{place}`\n- 場所の種類: $AREA_NAME{ $mark->{area} }\n\n## 何が起きるか\n\n$issue->{description}\n";
    for my $c (@{ $issue->{comments} }) {
        (my $body = $c->{body} // '') =~ s/\A<!-- vuln-[^\n]*-->\r?\n//;
        $text .= "\n## コメント($c->{createdAt})\n\n$body\n";
    }
    print_json({ area => $mark->{area}, open => $issue->{is_open} ? 1 : 0, text => $text });
}

sub comment_text {
    my $text = read_file(option('text'));
    utf8::decode($text);
    $text =~ s/\r\n/\n/g;
    $text =~ s/\A\s+|\s+\z//g;
    length $text or fail('コメントの文が空です');
    return safe_text($text) . "\n";
}

sub cmd_text { print_json({ body => comment_text() }) }

sub cmd_fix {
    my ($branch, $result) = (option('branch'), option('result'));
    $branch =~ m{\A[A-Za-z0-9][A-Za-z0-9._/-]*\z} && $branch ne 'main' or fail("ブランチの名前の形が違います: $branch");
    $result =~ /\A(?:pass|fail)\z/ or fail("合否の形が違います: $result");
    print_json({ body => '<!-- vuln-fix v1 ' . mark_json({ branch => $branch, result => $result }) . " -->\n"
            . "ブランチ `$branch` で直します。出荷の前の審査の合否は、次のとおりです。\n\n" . comment_text() });
}

sub cmd_fixes {
    $OPT{$_} = '4b825dc642cb6eb9a060e54bf8d69288fbee4904' for qw(tree head);
    load_accounts();
    for my $issue (load_issues()) {
        next unless $issue->{mark} && $issue->{is_open} && ref $issue->{fix} eq 'HASH';
        next unless ($issue->{fix}{branch} // '') =~ m{\A[A-Za-z0-9][A-Za-z0-9._/-]*\z};
        print "$issue->{number} $issue->{mark}{area} $issue->{fix}{at} $issue->{fix}{branch}\n";
    }
}

# 使い方: release_note(<PR が変えたファイル…>)   直したことを本番に出すために、所有者がすることの文を返す
sub release_note {
    my @files = grep { !m{(?:\A|/)(?:CLAUDE|README)\.md\z} } @_;
    my @needs;
    push @needs, 'Terraform Apply' if grep { m{\Aterraform/} } @files;
    push @needs, 'Production Release' if grep { m{\A(?:(?:backend|frontend)/|docker/backend/Dockerfile\.prod)} } @files;
    return "本番に出す作業は要りません。" unless @needs;
    my $all = join ' と ', map { "`$_`" } @needs;
    return "所有者が $all を動かすまで、本番にはこの脆弱性が残ります。";
}

sub cmd_closing {
    $OPT{$_} = '4b825dc642cb6eb9a060e54bf8d69288fbee4904' for qw(tree head);
    load_accounts();
    my ($pr, $repo) = (option('pr') + 0, option('repo'));
    my $issue = issue_by_number(option('number'), load_issues());
    # コメントを書いたあとに閉じる操作だけが失敗したときは、もう一度閉じる
    if (my ($done) = grep { ($_->{pr} // 0) == $pr } @{ $issue->{closings} }) {
        my $again = $done->{close} && !(length $issue->{closed_at} && $issue->{closed_at} ge $done->{at});
        return print_json({ action => $again ? 'close' : 'none' });
    }
    my ($close, $why, $more) = (0, '', '');
    if ($issue->{mark}{area} eq 'app') {
        my $state = read_json(option('state'));
        # ここでコメントを書くと、次の実行で判定し直さなくなる
        fail('審査の結果の push の記録が、まだ見えません') if $state->{unseen};
        my ($told) = grep { $_->{number} == $issue->{number} } list_of($state->{targets});
        my $result = $told && ($state->{status} // '') eq 'recorded' ? $told->{result} : 'unknown';
        $close = $result eq 'gone';
        $why = $close ? 'CI の審査が、この脆弱性は残っていないと判定したので、この Issue を閉じます。'
            : $result eq 'remains' ? 'CI の審査が、この脆弱性はまだ残っていると判定したので、この Issue を閉じません。残っている中身は、次のとおりです。'
            : 'CI の審査が、この脆弱性が残っているかを判定していないので、この Issue を閉じません。';
        $more = $told->{text} if $told && !$close;
    }
    else {
        $close = ($issue->{fix}{result} // '') eq 'pass';
        $why = $close ? '出荷の前の審査が、攻撃が成り立たなくなったことを合格と判定したので、この Issue を閉じます。'
            : '出荷の前の審査が、攻撃が成り立たなくなったことを合格と判定していないので、この Issue を閉じません。';
    }
    my $body = '<!-- vuln-close v1 ' . mark_json({ pr => $pr, close => $close ? 1 : 0 }) . " -->\n";
    $body .= "この脆弱性を直す PR $pr(`https://github.com/$repo/pull/$pr`)がマージされました。$why\n\n";
    $body .= "$more\n\n" if length $more;
    $body .= $close ? release_note(split /\n/, read_file(option('files'))) . "\n"
        : "続けて直すときは、新しい会話で `/start vuln-$issue->{number}` を打ってください。\n";
    print_json({ action => $close ? 'close' : 'keep', body => $body });
}

my %COMMANDS = (
    query     => sub { print query() },
    now       => sub { print strftime('%Y-%m-%dT%H:%M:%SZ', gmtime(time - 60)), "\n" },
    commit    => \&cmd_commit,
    pushed    => \&cmd_pushed,
    state     => \&cmd_state,
    prs       => \&cmd_prs,
    decide    => \&cmd_decide,
    known     => \&cmd_known,
    plan      => \&cmd_plan,
    ops       => \&cmd_ops,
    finish    => \&cmd_finish,
    anchor    => \&cmd_anchor,
    operated  => \&cmd_operated,
    abandoned => \&cmd_abandoned,
    people    => \&cmd_people,
    targets   => \&cmd_targets,
    report    => \&cmd_report,
    issue     => \&cmd_issue,
    text      => \&cmd_text,
    fix       => \&cmd_fix,
    fixes     => \&cmd_fixes,
    closing   => \&cmd_closing,
);

my $command = shift @ARGV // '';
for my $arg (@ARGV) {
    $arg =~ /\A--([a-z-]+)=(.*)\z/s or fail("引数の形が違います: $arg");
    $OPT{$1} = $2;
}
$COMMANDS{$command} or fail("サブコマンドがありません: $command");
$COMMANDS{$command}->();
close STDOUT or fail('結果を書けません');
