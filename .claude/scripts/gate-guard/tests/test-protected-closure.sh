#!/bin/bash
# =====================================================================
# 保護の一覧(.claude/scripts/gate-guard/protected.json)の漏れのテスト
#
# 実行: bash .claude/scripts/gate-guard/tests/test-protected-closure.sh
# 場合を選んで流す: KP_TEST_CASE='t_reached_files_are_listed' bash .claude/scripts/gate-guard/tests/test-protected-closure.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
#
# .claude/settings.json のフックのコマンドから、読み込むファイル(.)と、動かすファイル(perl と bash)と、
# 読むデータのファイルを、次の参照の形でたどる。
#   - 変数のあとに続くリポジトリの最上位からのパス: "${CLAUDE_PROJECT_DIR}/.claude/..." "$project_dir/.github/..." など
#   - $(dirname "$0") からのパス: . "$(dirname "$0")/hook-json.sh" など。$(dirname "$0") から作った変数(HERE など)からのパスも含む
#   - perl の dirname(__FILE__) からのパス: File::Spec->catfile(dirname($SELF), 'usage.sh') など
# bash のファイルをサブコマンド付きで動かす参照(bash "$HERE/usage.sh" session-context など)は、
# 最上位の case のうちそのサブコマンドの枝と、そこから呼ぶ関数だけをたどる。
# 行の頭が # の行(注釈)は参照に数えない。.kiro/ の下と *.md と、git の管理の外の .claude/.state/ と .claude/worktrees/ の下は除く。
# リポジトリに無いパスとフォルダは、届くファイルに数えない。
#
# 前提: bash 3.2 以上と perl(JSON::PP)。git は使わない(コンテナに読むだけの形で渡したフォルダでも流せる)
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
LIST="$ROOT/.claude/scripts/gate-guard/protected.json"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
WORK=$(cd "$TMP_ROOT" && pwd)

pass=0
fail=0

run_test() { # <テスト名> <関数>
    local name="$1" fn="$2" out
    if [ -n "${KP_TEST_CASE:-}" ]; then
        case " $KP_TEST_CASE " in *" $fn "*) ;; *) return 0 ;; esac
    fi
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# フックから届くファイルを「<パス><タブ><そのパスを参照したファイル>」の行で出す perl のプログラム。引数はリポジトリの最上位
tracer_src() {
    cat <<'PERL'
use strict;
use warnings;
use JSON::PP;

my ($root) = @ARGV;
my $PATHCH = qr{[A-Za-z0-9_.\-/]};
my $PATHEND = qr{[A-Za-z0-9_\-]};

sub slurp {
    my ($f) = @_;
    open my $fh, '<:raw', $f or return undef;
    local $/;
    my $s = <$fh>;
    close $fh;
    $s =~ s/\r\n/\n/g;
    return $s;
}

# リポジトリの最上位からの相対のパスにそろえる。最上位の外に出るパスは undef
sub norm {
    my @out;
    for my $p (split m{/}, $_[0]) {
        next if $p eq '' || $p eq '.';
        if ($p eq '..') { return undef unless @out; pop @out; next }
        push @out, $p;
    }
    return join '/', @out;
}

sub dir_of { my ($p) = @_; return $p =~ m{\A(.*)/[^/]*\z} ? $1 : '' }

sub join_rel { my ($d, $r) = @_; return norm(length $d ? "$d/$r" : $r) }

sub excluded {
    my ($p) = @_;
    return $p =~ m{\A\.kiro/} || $p =~ /\.md\z/ || $p =~ m{\A\.claude/(?:\.state|worktrees)/};
}

# 行の頭が # の行を消す
sub strip_comments { return join "\n", grep { !/^\s*#/ } split /\n/, $_[0] }

# 最上位の case(行の頭の case ... in から esac まで)で、サブコマンドの枝だけを残す。当たる枝が無ければ * の枝を残す
sub restrict_case {
    my ($lines, $sub) = @_;
    my @out;
    my $i = 0;
    while ($i < @$lines) {
        my $l = $lines->[$i];
        unless ($l =~ /^case\s.*\sin\s*$/) { push @out, $l; $i++; next }
        my $j = $i + 1;
        $j++ while $j < @$lines && $lines->[$j] !~ /^esac\b/;
        my @body = @{$lines}[$i + 1 .. $j - 1];
        my ($indent) = map { /^(\s*)\S/ ? $1 : () } @body[0 .. 0];
        $indent = '' unless defined $indent;
        my (@arms, $cur);
        for my $b (@body) {
            if ($b =~ /^\Q$indent\E([^\s()]+(?:\s*\|\s*[^\s()]+)*)\)/) {
                $cur = { pats => [split /\s*\|\s*/, $1], lines => [] };
                push @arms, $cur;
            }
            push @{ $cur->{lines} }, $b if $cur;
        }
        my @hit = grep { my $a = $_; grep { $_ eq $sub } @{ $a->{pats} } } @arms;
        @hit = grep { my $a = $_; grep { $_ eq '*' } @{ $a->{pats} } } @arms unless @hit;
        push @out, map { @{ $_->{lines} } } @hit;
        $i = $j + 1;
    }
    return @out;
}

# bash のファイルのうち、たどる部分の文字を返す。最上位の行と、そこから名前で呼ぶ関数の中身
sub bash_reached_text {
    my ($text, $sub) = @_;
    my (%func, @top, $cur);
    for my $l (split /\n/, $text) {
        if (!defined $cur && $l =~ /^([A-Za-z_][\w-]*)\s*\(\)\s*\{(.*)$/) {
            my ($name, $rest) = ($1, $2);
            $func{$name} = [$rest];
            $cur = $name unless $rest =~ /\}\s*$/;
            next;
        }
        if (defined $cur) {
            if ($l =~ /^\}/) { undef $cur; next }
            push @{ $func{$cur} }, $l;
            next;
        }
        push @top, $l;
    }
    @top = restrict_case(\@top, $sub) if $sub ne '*';
    my (%seen, @texts);
    my @todo = (join "\n", @top);
    while (@todo) {
        my $t = shift @todo;
        push @texts, $t;
        for my $n (sort keys %func) {
            next if $seen{$n};
            next unless $t =~ /(?<![\w-])\Q$n\E(?![\w-])/;
            $seen{$n} = 1;
            push @todo, join "\n", @{ $func{$n} };
        }
    }
    return join "\n", @texts;
}

# 参照のすぐあとの文字からサブコマンドを読む。読めなければ undef
sub sub_after {
    my ($rest) = @_;
    return $1 if $rest =~ /\A["']?[ \t]+([a-z][a-z0-9-]*)(?=[\s;)"'|&]|\z)/;
    return $1 if $rest =~ /\A["']?\s*,\s*['"]([a-z][a-z0-9-]*)['"]/;
    return undef;
}

# 参照のサブコマンドを決める。参照を変数に入れていれば、変数を使う箇所のすぐあとを見る。どれか1つでも読めなければ '*'
sub subs_of {
    my ($t, $start, $end, $is_perl) = @_;
    my $direct = sub_after(substr($t, $end, 200));
    return [$direct] if defined $direct;
    my $line_start = rindex($t, "\n", $start - 1) + 1;
    my $before = substr($t, $line_start, $start - $line_start);
    my $var;
    if ($is_perl && $before =~ /(?:my\s+)?\$(\w+)\s*=[^=;]*\z/) {
        $var = $1;
    } elsif (!$is_perl && $before =~ /(?:^|[\s;])(?:local\s+|readonly\s+)?([A-Za-z_]\w*)="?[^"\s=]*\z/) {
        $var = $1;
    }
    return ['*'] unless defined $var;
    my @subs;
    my $use = $is_perl ? qr/\$\Q$var\E(?!\w)(?!\s*=[^=~])/ : qr/\$\{?\Q$var\E\}?(?!\w)/;
    while ($t =~ /$use/g) {
        my $s = sub_after(substr($t, pos($t), 200));
        return ['*'] unless defined $s;
        push @subs, $s;
    }
    return @subs ? \@subs : ['*'];
}

# 参照が . か source で読み込むものかを見る。読み込むときは、読み込んだ側の $0 のフォルダを引き継ぐ
sub sourced {
    my ($t, $start) = @_;
    my $line_start = rindex($t, "\n", $start - 1) + 1;
    my $before = substr($t, $line_start, $start - $line_start);
    return 1 if $before =~ /(?:^|[\s;&|])(?:\.|source)\s+"?[^"\s]*\z/;
    if ($before =~ /(?:^|[\s;])(?:local\s+)?([A-Za-z_]\w*)="?[^"\s=]*\z/) {
        my $v = $1;
        return 1 if $t =~ /(?:^|[\s;&|])(?:\.|source)\s+"?\$\{?\Q$v\E\}?"?(?:\s|;|$)/m;
    }
    return 0;
}

# ファイル(またはフックのコマンド)の文字から参照を読み、[パス, サブコマンドの配列, $0 のフォルダ] を返す
sub references {
    my ($t, $self_dir, $zero_dir, $is_perl) = @_;
    my @refs;
    my $add = sub {
        my ($path, $start, $end) = @_;
        return unless defined $path;
        my $zd = sourced($t, $start) ? $zero_dir : dir_of($path);
        push @refs, [$path, subs_of($t, $start, $end, $is_perl), $zd];
    };
    while ($t =~ m{\$\{?[A-Za-z_]\w*\}?"?/((?:\.claude|\.github)/$PATHCH*$PATHEND)}g) {
        $add->(norm($1), $-[0], $+[0]);
    }
    while ($t =~ m{\$\(dirname\s+"?\$0"?\)/($PATHCH*$PATHEND)}g) {
        $add->(join_rel($zero_dir, $1), $-[0], $+[0]);
    }
    my %alias;
    while ($t =~ m{(?:^|[\s;])(?:local\s+|readonly\s+)?([A-Za-z_]\w*)="?\$\(cd\s+"?\$\(dirname\s+"?\$0"?\)(/$PATHCH*)?"?\s*&&\s*pwd\)"?}mg) {
        $alias{$1} = defined $2 ? $2 : '';
    }
    while ($t =~ m{(?:^|[\s;])(?:local\s+|readonly\s+)?([A-Za-z_]\w*)="?\$\(dirname\s+"?\$0"?\)"?(?=[\s;]|$)}mg) {
        $alias{$1} = '';
    }
    for my $v (sort keys %alias) {
        while ($t =~ m{\$\{?\Q$v\E\}?/($PATHCH*$PATHEND)}g) {
            $add->(join_rel($zero_dir, $alias{$v} . '/' . $1), $-[0], $+[0]);
        }
    }
    if ($is_perl) {
        my @filevars;
        while ($t =~ m{my\s+(\$\w+)\s*=\s*[^;]*__FILE__[^;]*;}g) { push @filevars, $1 }
        while ($t =~ m{dirname\(\s*((?:[^()]|\((?:[^()]|\([^()]*\))*\))*)\)}g) {
            my ($arg, $start, $end) = ($1, $-[0], $+[0]);
            next unless $arg =~ /__FILE__/ || grep { $arg =~ /\Q$_\E(?!\w)/ } @filevars;
            my $rest = substr($t, $end, 200);
            if ($rest =~ m{\A\s*,\s*['"]([^'"]+)['"]} || $rest =~ m{\A\s*\.\s*['"]/([^'"]+)['"]}) {
                $add->(join_rel($self_dir, $1), $start, $end + $+[0]);
            }
        }
    }
    return @refs;
}

my $settings = '.claude/settings.json';
my $json = slurp("$root/$settings");
die "$settings を読めない\n" unless defined $json;
my $conf = JSON::PP->new->decode($json);

my (%reached, %done, @queue);
$reached{$settings} = '(はじめ)';
for my $event (sort keys %{ $conf->{hooks} || {} }) {
    for my $group (@{ $conf->{hooks}{$event} }) {
        for my $h (@{ $group->{hooks} || [] }) {
            next unless defined $h->{command};
            for my $r (references($h->{command}, '', '', 0)) {
                push @queue, [$r->[0], $_, $r->[2], "$settings($event)"] for @{ $r->[1] };
            }
        }
    }
}

while (my $item = shift @queue) {
    my ($path, $sub, $zero_dir, $from) = @$item;
    next if excluded($path);
    next unless -f "$root/$path";
    $reached{$path} = $from unless exists $reached{$path};
    next if $done{$path}{'*'} || $done{$path}{$sub};
    $done{$path}{$sub} = 1;
    my $text = slurp("$root/$path");
    next unless defined $text;
    my ($first) = split /\n/, $text, 2;
    $first = '' unless defined $first;
    my $is_perl = $path =~ /\.p[lm]\z/ || $first =~ /^#!.*\bperl\b/;
    my $is_bash = !$is_perl && ($path =~ /\.sh\z/ || $first =~ /^#!.*\b(?:ba)?sh\b/);
    next unless $is_perl || $is_bash;
    my $code = strip_comments($text);
    $code = bash_reached_text($code, $sub) if $is_bash;
    for my $r (references($code, dir_of($path), $zero_dir, $is_perl)) {
        push @queue, [$r->[0], $_, $r->[2], $path] for @{ $r->[1] };
    }
}

print "$_\t$reached{$_}\n" for sort keys %reached;
PERL
}

# 保護の一覧と、届くファイルの一覧を比べる perl のプログラム。引数は <protected.json> <届くファイルの一覧> <調べること>
checker_src() {
    cat <<'PERL'
use strict;
use warnings;
use JSON::PP;

my ($list_file, $reached_file, $what) = @ARGV;
open my $lf, '<:raw', $list_file or die "保護の一覧を読めない: $list_file\n";
my $list = JSON::PP->new->decode(do { local $/; <$lf> });
close $lf;
my %reached;
open my $rf, '<:raw', $reached_file or die "届くファイルの一覧を読めない\n";
while (my $l = <$rf>) {
    $l =~ s/\r?\n\z//;
    my ($p, $from) = split /\t/, $l, 2;
    $reached{$p} = $from;
}
close $rf;

my @protected = map { $_->{path} } @{ $list->{protected} || [] };
my @everywhere = @{ $list->{everywhere} || [] };
my @unreached = map { $_->{path} } @{ $list->{unreached} || [] };

sub listed {
    my ($p) = @_;
    for my $q (@protected) {
        return 1 if $q =~ m{/\z} ? index($p, $q) == 0 : $p eq $q;
    }
    for my $q (@everywhere) {
        return 1 if $p eq $q || $p =~ m{/\Q$q\E\z};
    }
    return 0;
}

my @bad;
if ($what eq 'listed') {
    push @bad, "届くファイルに .claude/settings.json が無い(たどれていない)" unless exists $reached{'.claude/settings.json'};
    push @bad, "届くファイルが .claude/settings.json のほかに無い(たどれていない)" if keys %reached < 2;
    for my $p (sort keys %reached) {
        push @bad, "保護の一覧の protected にも everywhere にも無い: $p($reached{$p} から届く)" unless listed($p);
    }
} elsif ($what eq 'unreached') {
    push @bad, "保護の一覧の unreached が空" unless @unreached;
    for my $p (@unreached) {
        push @bad, "unreached のファイルにフックから届く: $p($reached{$p} から届く)" if exists $reached{$p};
    }
} elsif ($what eq 'everywhere') {
    push @bad, "everywhere に .claude/settings.local.json が無い" unless grep { $_ eq '.claude/settings.local.json' } @everywhere;
} else {
    die "知らない調べること: $what\n";
}
print "$_\n" for @bad;
exit(@bad ? 1 : 0);
PERL
}

# フックから届くファイルの一覧を $WORK/reached.txt に書く
trace() {
    perl -e "$(tracer_src)" "$ROOT" >"$WORK/reached.txt" || {
        echo "フックから届くファイルをたどれなかった"
        return 1
    }
}

t_reached_files_are_listed() {
    trace || return 1
    echo "--- フックから届くファイル(パスと、参照したファイル)"
    cat "$WORK/reached.txt"
    echo "---"
    perl -e "$(checker_src)" "$LIST" "$WORK/reached.txt" listed
}

t_unreached_files_are_not_reached() {
    trace || return 1
    perl -e "$(checker_src)" "$LIST" "$WORK/reached.txt" unreached
}

t_everywhere_has_settings_local() {
    : >"$WORK/reached.txt"
    perl -e "$(checker_src)" "$LIST" "$WORK/reached.txt" everywhere
}

# ---------------------------------------------------------------------

# 知らない名前を選んだら、何も流さずに失敗する
for want in ${KP_TEST_CASE:-}; do
    case "$want" in
        t_*) declare -F "$want" >/dev/null && continue ;;
    esac
    echo "どの場合にも合わない名前: $want" >&2
    exit 2
done

run_test "フックから届くファイルがすべて protected か everywhere に入っている(要件3の1)" t_reached_files_are_listed
run_test "unreached のファイルにフックから届かない(要件3の1)" t_unreached_files_are_not_reached
run_test "everywhere に .claude/settings.local.json がある(要件3の4)" t_everywhere_has_settings_local

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
