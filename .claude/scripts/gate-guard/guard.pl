#!/usr/bin/perl
# =====================================================================
# 見張りのプログラム
#
# 呼び出し方: perl guard.pl --event <PreToolUse|UserPromptSubmit|ConfigChange> --clone <共通の git のフォルダ>
#   標準入力はフックの入力の JSON。起動のプログラム(launch.sh)が、手元の refs/remotes/origin/main の
#   コミットからこのファイルを取り出して動かす。作業ツリーのこのファイルは読まれない
#
# このプログラムは、ファイルの書き換えも git の操作もしない。書くのは、共通の git のフォルダの下の
# keirekipro-gate-guard/(見張りの記録)だけである。
# 失敗したときは、ツール呼び出しを通さずに止める。ただし git fetch origin だけのコマンドは通す。
#
# テストは .claude/scripts/gate-guard/tests/test-guard.sh。テストはこのファイルを require して、
# 中の関数を直に呼ぶ(require されたときは main を動かさない)。
# OS は $^O で決める。テストでは環境変数 KP_GUARD_OS で置き換える。
# =====================================================================
use strict;
use warnings;
use JSON::PP ();
use File::Spec ();

my $LIST_PATH   = '.claude/scripts/gate-guard/protected.json';
my $ORIGIN_MAIN = 'refs/remotes/origin/main';
my $RECORD_DIR  = 'keirekipro-gate-guard';
my $GATE_WORK_DIR = 'keirekipro-gate-work';
my $LOCK_STALE_SECONDS = 10;
my $LOCK_WAIT_SECONDS  = 15;
my %EVENTS = map { $_ => 1 } qw(PreToolUse UserPromptSubmit ConfigChange);

# ---------------------------------------------------------------------
# OS とパス

sub guard_os { return defined $ENV{KP_GUARD_OS} && $ENV{KP_GUARD_OS} ne '' ? $ENV{KP_GUARD_OS} : $^O }
sub is_windows { return guard_os() =~ /\A(?:MSWin32|msys|cygwin)\z/ ? 1 : 0 }
sub folds_case { return is_windows() || guard_os() eq 'darwin' ? 1 : 0 }

sub _slashes {
    my ($p) = @_;
    $p =~ tr{\\}{/};
    # Git Bash の /c/... の形を c:/... にそろえる
    $p =~ s{\A/([A-Za-z])(?=/|\z)}{$1:} if is_windows();
    return $p;
}

sub _is_abs {
    my ($p) = @_;
    return $p =~ m{\A(?:/|[A-Za-z]:/)} ? 1 : 0;
}

# パスの区切りを / にそろえ、相対のパスを cwd から絶対のパスに直し、. を消し、.. をその前のフォルダの名前と一緒に消す。
# Windows と macOS では大文字と小文字を同じに扱うので、小文字にそろえる。
# 絶対のパスにできないとき(相対のパスで cwd が無いとき)は undef を返す
sub norm_path {
    my ($p, $cwd) = @_;
    return undef unless defined $p && $p ne '';
    $p = _slashes($p);
    if (!_is_abs($p)) {
        return undef unless defined $cwd && $cwd ne '';
        my $c = _slashes($cwd);
        return undef unless _is_abs($c);
        $p = "$c/$p";
    }
    my ($drive, $rest) = $p =~ m{\A([A-Za-z]:)?(.*)\z}s;
    my @out;
    for my $seg (split m{/+}, $rest) {
        next if $seg eq '' || $seg eq '.';
        if ($seg eq '..') { pop @out; next }
        push @out, $seg;
    }
    my $r = (defined $drive ? $drive : '') . '/' . join('/', @out);
    $r = lc $r if folds_case();
    return $r;
}

# パス a がパス b と同じか、b の下にあるか(どちらも正規化したパス)
sub path_within {
    my ($a, $b) = @_;
    return 0 unless defined $a && defined $b;
    return 1 if $a eq $b;
    my $prefix = $b eq '/' || $b =~ m{\A[a-z]:/\z}i ? $b : "$b/";
    return index($a, $prefix) == 0 ? 1 : 0;
}

# ---------------------------------------------------------------------
# git と JSON

# git を子のプロセスで呼ぶ。(成功したか, 標準出力) を返す。git の標準エラーは捨てる
sub git_out {
    my @args = @_;
    open my $saved, '>&', \*STDERR or die "標準エラーを控えられない: $!\n";
    open STDERR, '>', File::Spec->devnull or die "標準エラーを捨てられない: $!\n";
    my $out = '';
    my $ok = 0;
    if (open my $fh, '-|', 'git', @args) {
        binmode $fh;
        local $/;
        $out = <$fh>;
        $out = '' unless defined $out;
        $ok = close($fh) ? 1 : 0;
    }
    open STDERR, '>&', $saved or die "標準エラーを戻せない: $!\n";
    return ($ok, $out);
}

# JSON::PP が返す文字の値を、UTF-8 のバイトの値に直す(git の出力と同じ形で比べるため)
sub to_bytes {
    my ($v) = @_;
    if (ref $v eq 'HASH') { return { map { to_bytes($_) => to_bytes($v->{$_}) } keys %$v } }
    if (ref $v eq 'ARRAY') { return [ map { to_bytes($_) } @$v ] }
    return $v if ref $v || !defined $v;
    my $s = "$v";
    utf8::encode($s) if utf8::is_utf8($s);
    return $s;
}

sub decode_json_bytes {
    my ($raw) = @_;
    return to_bytes(JSON::PP->new->utf8->decode($raw));
}

sub read_file {
    my ($path) = @_;
    open my $fh, '<:raw', $path or return undef;
    local $/;
    my $s = <$fh>;
    close $fh;
    return $s;
}

# ---------------------------------------------------------------------
# 保護の一覧と、worktree と、会話の場所

# 保護の一覧を、手元の refs/remotes/origin/main のコミットから読む
sub load_list {
    my ($clone) = @_;
    my ($ok, $raw) = git_out("--git-dir=$clone", 'show', "$ORIGIN_MAIN:$LIST_PATH");
    die "保護の一覧を $ORIGIN_MAIN から読めない\n" unless $ok;
    my $list = eval { decode_json_bytes($raw) };
    die "保護の一覧を JSON として読めない\n" unless ref $list eq 'HASH';
    for my $key (qw(protected everywhere read_only_tools)) {
        die "保護の一覧に $key の配列が無い\n" unless ref $list->{$key} eq 'ARRAY';
    }
    for my $e (@{ $list->{protected} }) {
        die "保護の一覧の protected に path の無い項目がある\n" unless ref $e eq 'HASH' && defined $e->{path} && $e->{path} ne '';
    }
    return $list;
}

# git worktree list --porcelain の作業ツリーを [{raw, norm}] で返す。最初の項目が本体のフォルダ
sub load_worktrees {
    my ($clone) = @_;
    my ($ok, $raw) = git_out("--git-dir=$clone", 'worktree', 'list', '--porcelain');
    die "git worktree list が失敗した\n" unless $ok;
    my @wts;
    my $cur;
    for my $line (split /\r?\n/, $raw) {
        if ($line =~ /\Aworktree (.+)\z/) {
            $cur = { raw => $1, norm => norm_path($1), bare => 0 };
            push @wts, $cur;
        } elsif ($line eq 'bare' && $cur) {
            $cur->{bare} = 1;
        }
    }
    @wts = grep { !$_->{bare} && defined $_->{norm} } @wts;
    die "git worktree list に作業ツリーが無い\n" unless @wts;
    return \@wts;
}

# フォルダの git の最上位を、正規化したパスで返す。git の中でないときは undef
sub toplevel_of {
    my ($dir) = @_;
    return undef unless defined $dir && $dir ne '';
    my ($ok, $out) = git_out('-C', $dir, 'rev-parse', '--show-toplevel');
    return undef unless $ok;
    $out =~ s/\r?\n\z//;
    return $out eq '' ? undef : norm_path($out);
}

# 外の作業フォルダの記録を読む。読めない記録は無いものとして扱う
sub load_gate_work_records {
    my ($clone) = @_;
    my $dir = "$clone/$GATE_WORK_DIR";
    my @recs;
    opendir my $dh, $dir or return [];
    for my $name (sort readdir $dh) {
        next unless $name =~ /\.json\z/;
        my $raw = read_file("$dir/$name");
        next unless defined $raw;
        my $rec = eval { decode_json_bytes($raw) };
        next unless ref $rec eq 'HASH' && defined $rec->{folder} && defined $rec->{origin_folder};
        $rec->{folder_norm}        = norm_path($rec->{folder});
        $rec->{origin_folder_norm} = norm_path($rec->{origin_folder});
        push @recs, $rec;
    }
    closedir $dh;
    return \@recs;
}

# 点検に使うものをまとめて読む。引数: clone(共通の git のフォルダ) cwd(入力の cwd) project_dir(CLAUDE_PROJECT_DIR)
sub load_context {
    my (%o) = @_;
    die "--clone が無い\n" unless defined $o{clone} && $o{clone} ne '';
    my $ctx = { clone => $o{clone}, cwd => $o{cwd} };
    $ctx->{list}        = load_list($o{clone});
    $ctx->{worktrees}   = load_worktrees($o{clone});
    $ctx->{main_folder} = $ctx->{worktrees}[0]{norm};
    # 会話の場所: CLAUDE_PROJECT_DIR の git の最上位と、cwd の git の最上位。登録した clone の外の場所は点検しない
    my %seen;
    my @places;
    for my $dir ($o{project_dir}, $o{cwd}) {
        my $top = toplevel_of($dir);
        next unless defined $top && !$seen{$top}++;
        next unless grep { $_->{norm} eq $top } @{ $ctx->{worktrees} };
        push @places, $top;
    }
    $ctx->{places}    = \@places;
    $ctx->{gate_work} = load_gate_work_records($o{clone});
    return $ctx;
}

# パス(正規化したもの)が属する worktree を返す。パスを含む worktree のうちもっとも長いもの。無ければ undef
sub worktree_of {
    my ($ctx, $path) = @_;
    return undef unless defined $path;
    my ($best) = sort { length($b) <=> length($a) }
        grep { path_within($path, $_) } map { $_->{norm} } @{ $ctx->{worktrees} };
    return $best;
}

# worktree(正規化したもの)が外の作業フォルダか。次の4つをすべて満たすときだけ 1 を返す
#   1. 外の作業フォルダの記録があり、記録の folder がその worktree である
#   2. その worktree が、記録の origin_folder の .claude/worktrees/gate-work- の下にある
#   3. その worktree が、git に登録された worktree である
#   4. その worktree が、会話の場所でも本体のフォルダでもない
sub is_outside_folder {
    my ($ctx, $wt) = @_;
    return 0 unless defined $wt;
    for my $rec (@{ $ctx->{gate_work} }) {
        next unless defined $rec->{folder_norm} && $rec->{folder_norm} eq $wt;
        next unless defined $rec->{origin_folder_norm};
        my $prefix = "$rec->{origin_folder_norm}/.claude/worktrees/gate-work-";
        next unless index($wt, $prefix) == 0 && length($wt) > length($prefix) && index($wt, '/', length $prefix) < 0;
        return 0 unless grep { $_->{norm} eq $wt } @{ $ctx->{worktrees} };
        return 0 if $wt eq $ctx->{main_folder};
        return 0 if grep { $_ eq $wt } @{ $ctx->{places} };
        return 1;
    }
    return 0;
}

# ---------------------------------------------------------------------
# 見張りの記録

sub _write_atomic {
    my ($path, $content) = @_;
    my $tmp = "$path.tmp.$$";
    open my $fh, '>:raw', $tmp or die "$tmp を書けない: $!\n";
    print {$fh} $content;
    close $fh or die "$tmp を書けない: $!\n";
    rename $tmp, $path or do { unlink $tmp; die "$path を書けない: $!\n" };
}

# 記録のフォルダの錠(mkdir で作るフォルダ)の中でコードを動かす。10秒より古い錠は壊れたものとして消す
sub with_lock {
    my ($dir, $code) = @_;
    my $lock = "$dir/lock";
    my $deadline = time + $LOCK_WAIT_SECONDS;
    until (mkdir $lock) {
        die "記録の錠を作れない: $lock\n" unless -d $lock;
        die "記録の錠が空かない: $lock\n" if time > $deadline;
        my @st = stat $lock;
        if (@st && time - $st[9] > $LOCK_STALE_SECONDS) {
            rmdir $lock;
            next;
        }
        select(undef, undef, undef, 0.05);
    }
    my $ok = eval { $code->(); 1 };
    my $err = $@;
    rmdir $lock;
    die $err unless $ok;
}

# worktrees.txt と read-only-tools.txt を書き直す
sub write_records {
    my ($ctx) = @_;
    my $dir = "$ctx->{clone}/$RECORD_DIR";
    for my $d ($dir, "$dir/places", "$dir/sessions", "$dir/cache") {
        next if -d $d;
        mkdir $d or -d $d or die "記録のフォルダを作れない: $d\n";
    }
    with_lock($dir, sub {
        _write_atomic("$dir/worktrees.txt", join('', map { "$_->{raw}\n" } @{ $ctx->{worktrees} }));
        _write_atomic("$dir/read-only-tools.txt", join('', map { "$_\n" } @{ $ctx->{list}{read_only_tools} }));
    });
}

# ---------------------------------------------------------------------
# 止めるか通すか

my $RECOVERY = <<'TEXT';
戻し方:
  1. git fetch origin を打って、手元の origin/main を新しくする
  2. それでも止まるときは、管理者の権限で bash .claude/scripts/gate-guard/install-launcher.sh install を打って、起動の部品を入れ直す
TEXT

sub is_fetch_origin_only {
    my ($input) = @_;
    return 0 unless ref $input eq 'HASH';
    my $tool = defined $input->{tool_name} ? $input->{tool_name} : '';
    return 0 unless $tool eq 'Bash' || $tool eq 'PowerShell';
    my $cmd = ref $input->{tool_input} eq 'HASH' ? $input->{tool_input}{command} : undef;
    return defined $cmd && $cmd =~ /\A[ \t]*git[ \t]+fetch[ \t]+origin[ \t\r\n]*\z/ ? 1 : 0;
}

sub user_prompt_context {
    my ($text) = @_;
    print JSON::PP->new->canonical->encode({
        hookSpecificOutput => { hookEventName => 'UserPromptSubmit', additionalContext => $text },
    }), "\n";
}

# 失敗したとき: PreToolUse と ConfigChange は止める。UserPromptSubmit は止めずに知らせる。git fetch origin だけのコマンドは通す
sub on_failure {
    my ($event, $input, $err) = @_;
    $err = "わからない失敗\n" unless defined $err && $err ne '';
    $err .= "\n" unless $err =~ /\n\z/;
    my $msg = "見張りのプログラムが点検できなかったので止めました。理由: $err$RECOVERY";
    $event = '' unless defined $event;
    if ($event eq 'PreToolUse') {
        return 0 if is_fetch_origin_only($input);
        print STDERR $msg;
        return 2;
    }
    if ($event eq 'UserPromptSubmit') {
        user_prompt_context($msg);
        return 0;
    }
    if ($event eq 'ConfigChange') {
        return 0 if ref $input eq 'HASH' && defined $input->{source} && $input->{source} eq 'local_settings';
        print STDERR $msg;
        return 2;
    }
    print STDERR $msg;
    return 2;
}

# 場所の点検と書き換えの点検をして、終了コードを返す
sub decide {
    my ($ctx, $event, $input) = @_;
    return 0;
}

sub parse_args {
    my @args = @_;
    my %opt;
    while (@args) {
        my $a = shift @args;
        if ($a eq '--event' || $a eq '--clone') {
            die "$a に値が無い\n" unless @args;
            $opt{ substr($a, 2) } = shift @args;
        } else {
            die "知らない引数: $a\n";
        }
    }
    return \%opt;
}

sub main {
    my @argv = @_;
    my ($opt, $input, $ctx);
    my $ok = eval {
        $opt = parse_args(@argv);
        die "--event が無いか、知らないイベントである\n" unless defined $opt->{event} && $EVENTS{ $opt->{event} };
        binmode STDIN;
        my $raw = do { local $/; <STDIN> };
        $input = eval { decode_json_bytes(defined $raw ? $raw : '') };
        die "フックの入力を JSON として読めない\n" unless ref $input eq 'HASH';
        $ctx = load_context(
            clone       => $opt->{clone},
            cwd         => $input->{cwd},
            project_dir => $ENV{CLAUDE_PROJECT_DIR},
        );
        write_records($ctx);
        1;
    };
    return on_failure($opt ? $opt->{event} : undef, $input, $@) unless $ok;
    return decide($ctx, $opt->{event}, $input);
}

exit(main(@ARGV)) unless caller;
1;
