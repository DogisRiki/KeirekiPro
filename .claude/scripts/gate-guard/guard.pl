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
use File::Find ();
use Digest::SHA ();
use POSIX ();
use Time::HiRes ();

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

# git を子のプロセスで呼ぶ。(成功したか, 標準出力, 終了コード) を返す。git の標準エラーは捨てる
sub git_out {
    my @args = @_;
    open my $saved, '>&', \*STDERR or die "標準エラーを控えられない: $!\n";
    open STDERR, '>', File::Spec->devnull or die "標準エラーを捨てられない: $!\n";
    my $out = '';
    my $ok = 0;
    my $code = -1;
    if (open my $fh, '-|', 'git', @args) {
        binmode $fh;
        local $/;
        $out = <$fh>;
        $out = '' unless defined $out;
        $ok = close($fh) ? 1 : 0;
        $code = $? == -1 || ($? & 127) ? -1 : $? >> 8;
    }
    open STDERR, '>&', $saved or die "標準エラーを戻せない: $!\n";
    return ($ok, $out, $code);
}

# git を呼び、標準出力の最後の改行を除いて返す。失敗したら止める
sub git_line {
    my @args = @_;
    my ($ok, $out) = git_out(@args);
    die "git のコマンドが失敗した: git @args\n" unless $ok;
    $out =~ s/\s+\z//;
    return $out;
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
    my %registered = map { $_->{norm} => 1 } @{ $ctx->{worktrees} };
    # 正規化したパスから、git worktree list の元の書き方へ。git とファイルを読む処理には元の書き方を渡す
    $ctx->{raw_of} = { map { $_->{norm} => $_->{raw} } @{ $ctx->{worktrees} } };
    my $project_top = toplevel_of($o{project_dir});
    my $cwd_top     = toplevel_of($o{cwd});
    my %seen;
    my @places;
    for my $top ($project_top, $cwd_top) {
        next unless defined $top && $registered{$top};
        push @places, $top unless $seen{$top}++;
    }
    # cwd の場所。会話の移動を見るときに使う
    $ctx->{cwd_place} = defined $cwd_top && $registered{$cwd_top} ? $cwd_top : undef;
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

# 場所(正規化したもの)を、git とファイルを読む処理に渡す書き方に直す。
# Windows と macOS では正規化で小文字にそろえるので、大文字と小文字を区別するファイルシステムでも読めるよう、
# git worktree list の元の書き方を使う
sub place_dir {
    my ($ctx, $place) = @_;
    my $raw = $ctx->{raw_of}{$place};
    return defined $raw ? $raw : $place;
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

# ---------------------------------------------------------------------
# 場所の点検

sub protected_paths {
    my ($ctx) = @_;
    return map { $_->{path} } @{ $ctx->{list}{protected} };
}

sub record_dir { return "$_[0]{clone}/$RECORD_DIR" }

# 場所の鍵: 正規化した場所のパスの SHA-1 の16進の文字
sub place_key { return Digest::SHA::sha1_hex($_[0]) }

sub now_iso { return POSIX::strftime('%Y-%m-%dT%H:%M:%SZ', gmtime) }

# 記録の JSON を読む。読めないときは undef を返す(記録が無いものとして扱う)
sub read_record {
    my ($path) = @_;
    my $raw = read_file($path);
    return undef unless defined $raw;
    my $rec = eval { decode_json_bytes($raw) };
    return ref $rec eq 'HASH' ? $rec : undef;
}

# 会話の記録のファイル。session_id がファイルの名前に使えない文字を含むときは、その SHA-1 を名前にする
sub session_file {
    my ($ctx, $sid) = @_;
    return undef unless defined $sid && !ref $sid && $sid ne '';
    my $name = $sid =~ /\A[A-Za-z0-9_-]{1,128}\z/ ? $sid : Digest::SHA::sha1_hex($sid);
    return record_dir($ctx) . "/sessions/$name.json";
}

# コミットとして読める値か
sub is_commit {
    my ($ctx, $c) = @_;
    return 0 unless defined $c && !ref $c && $c =~ /\A[0-9a-f]{40}(?:[0-9a-f]{24})?\z/;
    my ($ok) = git_out("--git-dir=$ctx->{clone}", 'cat-file', '-e', "$c^{commit}");
    return $ok;
}

# コミット a がコミット b の祖先か(同じときも 1)
sub is_ancestor {
    my ($ctx, $a, $b) = @_;
    return 1 if $a eq $b;
    my ($ok) = git_out("--git-dir=$ctx->{clone}", 'merge-base', '--is-ancestor', $a, $b);
    return $ok;
}

# 2つのコミットのうち新しいほう。x が y の祖先なら y、そうでなければ x。片方が無ければもう片方
sub newer {
    my ($ctx, $x, $y) = @_;
    return $y unless defined $x;
    return $x unless defined $y;
    return is_ancestor($ctx, $x, $y) ? $y : $x;
}

# 会話の記録を読む。cwd_place と cwd_base が読めないときは undef を返す
sub load_session {
    my ($ctx, $file) = @_;
    return undef unless defined $file;
    my $rec = read_record($file);
    return undef unless $rec && defined $rec->{cwd_place} && !ref $rec->{cwd_place} && is_commit($ctx, $rec->{cwd_base});
    my $place = norm_path($rec->{cwd_place});
    return undef unless defined $place;
    return { cwd_place => $place, cwd_base => $rec->{cwd_base} };
}

# 場所の、会話の移動を考えない基準のコミット。もとになった main のコミットと、場所の記録の base のうち、
# 記録のコミットがもとになった main のコミットより新しいときは記録のコミット、それ以外はもとになった main のコミット
sub own_base {
    my ($ctx, $place) = @_;
    my ($ok, $mb) = git_out('-C', place_dir($ctx, $place), 'merge-base', 'HEAD', $ORIGIN_MAIN);
    $mb =~ s/\s+\z//;
    die "もとになった main のコミットを決められない: $place\n" unless $ok && $mb ne '';
    my $rec = read_record(record_dir($ctx) . '/places/' . place_key($place) . '.json');
    my $rb = $rec && is_commit($ctx, $rec->{base}) ? $rec->{base} : undef;
    return defined $rb && is_ancestor($ctx, $mb, $rb) ? $rb : $mb;
}

# 会話の場所の基準のコミット。cwd の場所が会話の記録の場所と違うときは、会話が移ったとみなし、
# 移る前の基準(cwd_base)と、その場所の基準のうち、新しいほうにする
sub place_base {
    my ($ctx, $place) = @_;
    my $base = own_base($ctx, $place);
    my $s = $ctx->{session};
    if (defined $ctx->{cwd_place} && $place eq $ctx->{cwd_place} && $s && $s->{cwd_place} ne $place) {
        $base = newer($ctx, $s->{cwd_base}, $base);
    }
    return $base;
}

# 場所の保護のパスの各ファイルの、パスと大きさと更新時刻(1秒より細かい値)と ctime と inode をつないだ文字の SHA-1。
# 同じ秒の中の同じ大きさの書き換えも見落とさないよう、Time::HiRes::lstat を使う
sub protected_stat {
    my ($place, $paths) = @_;
    my @rows;
    my $add = sub {
        my ($abs) = @_;
        my @st = Time::HiRes::lstat($abs);
        return unless @st && !POSIX::S_ISDIR($st[2]);
        push @rows, join("\t", substr($abs, length($place) + 1), @st[7, 9, 10, 1]);
    };
    for my $rel (@$paths) {
        (my $abs = "$place/$rel") =~ s{/+\z}{};
        if (-d $abs) {
            File::Find::find({ no_chdir => 1, wanted => sub { $add->($File::Find::name) } }, $abs);
        } else {
            $add->($abs);
        }
    }
    return Digest::SHA::sha1_hex(join("\n", sort @rows));
}

# 場所の作業ツリーの保護のパスの組を、基準のコミットと、基準から origin/main までの保護のパスに触れたコミットと比べる。
# 返す値: {place, base, approved, matched(一致した候補), stamp(控えに書く値), diffs(承認されていないときの違ったパス)}
sub evaluate_place {
    my ($ctx, $place, $base) = @_;
    my @paths = protected_paths($ctx);
    my $dir = place_dir($ctx, $place);
    my %now = (
        head        => git_line('-C', $dir, 'rev-parse', 'HEAD'),
        origin_main => git_line('-C', $dir, 'rev-parse', $ORIGIN_MAIN),
        base        => $base,
        stat        => protected_stat($dir, \@paths),
    );
    my $r = { place => $place, base => $base };
    # 控えの head と origin_main と base と stat が今と同じなら、git のコマンドで比べる処理を省く
    my $cached = read_record(record_dir($ctx) . '/cache/' . place_key($place) . '.json');
    if ($cached && !grep { !defined $cached->{$_} || $cached->{$_} ne $now{$_} } keys %now) {
        if (is_commit($ctx, $cached->{approved_by})) {
            $r->{approved} = 1;
            $r->{matched}  = $cached->{approved_by};
            return $r;
        }
    }
    my ($ook, $others) = git_out('-C', $dir, 'ls-files', '--others', '-z', '--', @paths);
    die "git ls-files が失敗した: $place\n" unless $ook;
    my @untracked = grep { $_ ne '' } split /\0/, $others;
    unless (@untracked) {
        my ($lok, $log) = git_out('-C', $dir, 'log', '--format=%H', "$base..$ORIGIN_MAIN", '--', @paths);
        die "git log が失敗した: $place\n" unless $lok;
        for my $cand ((grep { $_ ne '' } split /\r?\n/, $log), $base) {
            my (undef, undef, $code) = git_out('-C', $dir, 'diff', '--quiet', $cand, '--', @paths);
            if ($code == 0) {
                $r->{approved} = 1;
                $r->{matched}  = $cand;
                $r->{stamp}    = \%now;
                return $r;
            }
            die "git diff が失敗した: $place\n" unless $code == 1;
        }
    }
    my ($dok, $diff) = git_out('-C', $dir, 'diff', '--name-only', '-z', $base, '--', @paths);
    die "git diff が失敗した: $place\n" unless $dok;
    $r->{approved} = 0;
    $r->{diffs} = [ (grep { $_ ne '' } split /\0/, $diff), map { "$_(まだ git で追われていない)" } @untracked ];
    return $r;
}

# 承認された場所の記録と控えと、cwd の場所が承認されたときの会話の記録を、錠の中で書き直す
sub save_results {
    my ($ctx, $results) = @_;
    my $dir = record_dir($ctx);
    my @writes;
    for my $r (grep { $_->{approved} } @$results) {
        my $key = place_key($r->{place});
        my $new_base = newer($ctx, $r->{matched}, $r->{base});
        my $prec = read_record("$dir/places/$key.json");
        push @writes, ["$dir/places/$key.json", { folder => $r->{place}, base => $new_base, updated_at => now_iso() }]
            unless $prec && ($prec->{folder} // '') eq $r->{place} && ($prec->{base} // '') eq $new_base;
        push @writes, ["$dir/cache/$key.json", { %{ $r->{stamp} }, approved_by => $r->{matched} }] if $r->{stamp};
        if (defined $ctx->{cwd_place} && $r->{place} eq $ctx->{cwd_place} && defined $ctx->{session_file}) {
            my $s = $ctx->{session};
            push @writes, [$ctx->{session_file}, { cwd_place => $r->{place}, cwd_base => $new_base, updated_at => now_iso() }]
                unless $s && $s->{cwd_place} eq $r->{place} && $s->{cwd_base} eq $new_base;
        }
    }
    return unless @writes;
    my $json = JSON::PP->new->canonical;
    with_lock($dir, sub { _write_atomic($_->[0], $json->encode($_->[1]) . "\n") for @writes });
}

# 会話の場所をすべて点検し、結果を記録に書く
sub check_places {
    my ($ctx, $input) = @_;
    $ctx->{session_file} = session_file($ctx, $input->{session_id});
    $ctx->{session}      = load_session($ctx, $ctx->{session_file});
    my @results = map { evaluate_place($ctx, $_, place_base($ctx, $_)) } @{ $ctx->{places} };
    $ctx->{place_result} = { map { $_->{place} => $_ } @results };
    save_results($ctx, \@results);
    return \@results;
}

# コマンドを ; と && と改行で区切り、どの部分も cd <パス> だけなら、パスの一覧を返す。そうでなければ undef を返す。
# Bash と PowerShell のコマンドの書き換えの点検(タスク3.4)で、この処理を広げる
sub cd_only_targets {
    my ($cmd) = @_;
    return undef unless defined $cmd && !ref $cmd;
    my @targets;
    for my $part (split /&&|;|\r?\n/, $cmd) {
        next if $part =~ /\A[ \t\r]*\z/;
        return undef unless $part =~ m{\A[ \t]*cd[ \t]+(?:'([^']*)'|"([^"\$`\\]*)"|([^\s'"\$`;&|<>()\{\}*?!~\[\]#]+))[ \t\r]*\z};
        push @targets, defined $1 ? $1 : defined $2 ? $2 : $3;
    }
    return @targets ? \@targets : undef;
}

# 承認された中身の場所への cd だけのコマンドか。移った先は、今の cwd の場所の基準と比べる
sub is_cd_to_approved {
    my ($ctx, $input) = @_;
    my $tool = $input->{tool_name};
    return 0 unless $tool eq 'Bash' || $tool eq 'PowerShell';
    my $targets = cd_only_targets(ref $input->{tool_input} eq 'HASH' ? $input->{tool_input}{command} : undef) or return 0;
    my $cur = $input->{cwd};
    for my $t (@$targets) {
        $cur = norm_path($t, $cur);
        return 0 unless defined $cur;
        my $wt = worktree_of($ctx, $cur);
        return 0 unless defined $wt;
        return 0 unless evaluate_move($ctx, $wt)->{approved};
    }
    return 1;
}

# 会話が移る先の worktree を、場所の点検と同じく、今の cwd の場所の基準と、移る先の基準の新しいほうと比べる
sub evaluate_move {
    my ($ctx, $wt) = @_;
    my $from = defined $ctx->{cwd_place} ? $ctx->{place_result}{ $ctx->{cwd_place} }{base} : undef;
    return evaluate_place($ctx, $wt, newer($ctx, $from, own_base($ctx, $wt)));
}

# 承認されていない中身の場所があるときに、PreToolUse で通すツール呼び出しか
sub allowed_while_unapproved {
    my ($ctx, $input) = @_;
    my $tool = $input->{tool_name};
    return 0 unless defined $tool && !ref $tool;
    return 1 if grep { $_ eq $tool } @{ $ctx->{list}{read_only_tools} };
    return 1 if is_fetch_origin_only($input);
    return 1 if is_cd_to_approved($ctx, $input);
    return 0;
}

my $PLACE_RECOVERY = <<'TEXT';
戻し方(どちらか):
  1. git fetch origin を打って手元の origin/main を新しくし、git merge origin/main を打って、会話の設定とフックを承認された中身にする
  2. 会話の設定とフックが承認された中身である場所に移る
止めている間も、読むだけのツールと、git fetch origin と、承認された中身の場所への cd だけのコマンドは通る。
TEXT

sub unapproved_message {
    my ($kind, $bad) = @_;
    my %head = (
        tool   => '見張りのプログラムが止めました。会話の設定とフックが、承認された中身(origin/main に入った中身)と違う場所があります。',
        prompt => '見張りのプログラムからのお知らせ: 会話の設定とフックが、承認された中身(origin/main に入った中身)と違う場所があります。戻すまで、見張りのプログラムはほとんどのツール呼び出しを止めます。',
        config => '見張りのプログラムが設定の読み直しを止めました。会話の設定とフックが、承認された中身(origin/main に入った中身)と違います。',
    );
    my $s = "$head{$kind}\n";
    for my $r (@$bad) {
        $s .= "  場所: $r->{place}\n  比べた基準: $r->{base}\n  違ったパス:\n";
        $s .= "    $_\n" for @{ $r->{diffs} || [] };
    }
    return $s . $PLACE_RECOVERY;
}

# ---------------------------------------------------------------------
# 書き換えの点検

# 書き先のパスを入力の欄に持つ道具と、その欄の名前
my %FILE_TOOLS = (Edit => 'file_path', Write => 'file_path', MultiEdit => 'file_path', NotebookEdit => 'notebook_path');

my $WRITE_RECOVERY = <<'TEXT';
会話の設定とフックは、外の作業フォルダで書き換えます(.claude/skills/gate-work/SKILL.md の手順)。
同じ書き換えを、別の道具や別のコマンドで通さないでください。
TEXT

# 保護の一覧のパスを、正規化したパスと比べられる形にする(Windows と macOS では小文字にそろえる)
sub list_path {
    my ($p) = @_;
    return folds_case() ? lc $p : $p;
}

# 管理者の設定のフォルダ(起動の部品のフォルダを含む)を、正規化したパスで返す。
# KP_GATE_LAUNCHER_DIR があればそのフォルダも返す
sub launcher_dirs {
    my @dirs;
    push @dirs, $ENV{KP_GATE_LAUNCHER_DIR} if defined $ENV{KP_GATE_LAUNCHER_DIR} && $ENV{KP_GATE_LAUNCHER_DIR} ne '';
    push @dirs, is_windows() ? 'C:/Program Files/ClaudeCode'
        : guard_os() eq 'darwin' ? '/Library/Application Support/ClaudeCode'
        : '/etc/claude-code';
    return grep { defined } map { norm_path($_) } @dirs;
}

# 正規化したパスが、開発者の会話が使う場所(外の作業フォルダでない worktree と本体のフォルダ)の保護のパスなら、
# 保護の一覧の項目を返す。当たらなければ undef
sub protected_entry_of {
    my ($ctx, $path) = @_;
    my $wt = worktree_of($ctx, $path);
    return undef unless defined $wt && $path ne $wt && !is_outside_folder($ctx, $wt);
    my $rel = substr($path, length($wt) + ($wt =~ m{/\z} ? 0 : 1));
    for my $e (@{ $ctx->{list}{protected} }) {
        my $p = list_path($e->{path});
        if ($p =~ s{/+\z}{}) {
            return $e if $rel eq $p || index($rel, "$p/") == 0;
        } elsif ($rel eq $p) {
            return $e;
        }
    }
    return undef;
}

# 正規化したパスを書き換えてはいけない理由を返す。書き換えてよければ undef
sub write_denied_reason {
    my ($ctx, $path) = @_;
    if (my $e = protected_entry_of($ctx, $path)) {
        return "開発者の会話が使う場所の保護のパス $e->{path}($e->{reason})に当たります。";
    }
    for my $e (@{ $ctx->{list}{everywhere} }) {
        my $tail = '/' . list_path($e);
        return "どこにある $e も書き換えません。"
            if length($path) >= length($tail) && substr($path, -length $tail) eq $tail;
    }
    my $git = norm_path($ctx->{clone});
    if ((defined $git && path_within($path, $git)) || $path =~ m{/\.git(?:/|\z)}) {
        return 'git のフォルダの中です。見張りのプログラムと保護の一覧を読む refs/remotes/origin/main と、見張りの記録があります。';
    }
    for my $d (launcher_dirs()) {
        return '起動の部品のフォルダか、管理者の設定のフォルダの中です。' if path_within($path, $d);
    }
    return undef;
}

sub write_message {
    my ($target, $why) = @_;
    return "見張りのプログラムが止めました。書き先: $target\n理由: $why\n$WRITE_RECOVERY";
}

# 入力の値の中の文字の値をすべて集める
sub string_values {
    my ($v) = @_;
    return map { string_values($_) } values %$v if ref $v eq 'HASH';
    return map { string_values($_) } @$v if ref $v eq 'ARRAY';
    return () if ref $v || !defined $v;
    return ("$v");
}

# そのほかの道具: 入力の文字の値に、開発者の会話が使う場所の保護のパスの絶対のパスか、
# どこかの everywhere のパスの絶対のパスがあれば止める
sub check_other_tool {
    my ($ctx, $ti) = @_;
    my @needles;
    for my $w (@{ $ctx->{worktrees} }) {
        next if is_outside_folder($ctx, $w->{norm});
        for my $e (@{ $ctx->{list}{protected} }) {
            (my $p = list_path($e->{path})) =~ s{/+\z}{};
            push @needles, ["$w->{norm}/$p", "開発者の会話が使う場所の保護のパス $e->{path}($e->{reason})に当たります。"];
        }
    }
    for my $e (@{ $ctx->{list}{everywhere} }) {
        push @needles, ['/' . list_path($e), "どこにある $e も書き換えません。"];
    }
    for my $s (string_values($ti)) {
        (my $n = $s) =~ tr{\\}{/};
        # Git Bash の /c/... の形を c:/... にそろえる
        $n =~ s{(\A|[\s"'=(,;])/([A-Za-z])(?=/)}{$1$2:}g if is_windows();
        $n = lc $n if folds_case();
        for my $needle (@needles) {
            return write_message($needle->[0], $needle->[1]) if index($n, $needle->[0]) >= 0;
        }
    }
    return undef;
}

# EnterWorktree: path を持つときは、移る先の場所を、今の cwd の場所の基準と比べる。
# 移る先が外の作業フォルダか .claude/worktrees/gate-work- の下なら止める。path が無ければ(新しい worktree を作るときは)通す
sub check_enter_worktree {
    my ($ctx, $input, $ti) = @_;
    my $raw = $ti->{path};
    return undef unless defined $raw && !ref $raw && $raw ne '';
    my $target = norm_path($raw, $input->{cwd});
    die "EnterWorktree の移る先のパスを決められない: $raw\n" unless defined $target;
    my $wt = worktree_of($ctx, $target);
    if ($target =~ m{/\.claude/worktrees/gate-work-[^/]*(?:/|\z)} || (defined $wt && is_outside_folder($ctx, $wt))) {
        return "見張りのプログラムが EnterWorktree を止めました。移る先: $raw\n"
            . "理由: 外の作業フォルダには会話を移しません。外の作業フォルダでの作業は .claude/scripts/gate-work/gate-work.sh で行います。\n";
    }
    return undef unless defined $wt;
    my $r = evaluate_move($ctx, $wt);
    return undef if $r->{approved};
    return "見張りのプログラムが EnterWorktree を止めました。移る先の場所の会話の設定とフックが、承認された中身(origin/main に入った中身)と違います。\n"
        . "  場所: $r->{place}\n  比べた基準: $r->{base}\n  違ったパス:\n"
        . join('', map { "    $_\n" } @{ $r->{diffs} || [] })
        . "戻し方: 移る先で git fetch origin と git merge origin/main を打って承認された中身にしてから移るか、ほかの場所に移ってください。\n";
}

# 書き換えの点検。止めるときは理由の文を、通すときは undef を返す
sub check_write {
    my ($ctx, $input) = @_;
    my $tool = $input->{tool_name};
    return undef unless defined $tool && !ref $tool;
    return undef if grep { $_ eq $tool } @{ $ctx->{list}{read_only_tools} };
    my $ti = ref $input->{tool_input} eq 'HASH' ? $input->{tool_input} : {};
    if (my $key = $FILE_TOOLS{$tool}) {
        my $raw = $ti->{$key};
        die "$tool の入力に $key が無い\n" unless defined $raw && !ref $raw && $raw ne '';
        my $path = norm_path($raw, $input->{cwd});
        die "$tool の書き先のパスを決められない: $raw\n" unless defined $path;
        my $why = write_denied_reason($ctx, $path);
        return defined $why ? write_message($raw, $why) : undef;
    }
    return check_enter_worktree($ctx, $input, $ti) if $tool eq 'EnterWorktree';
    # Bash と PowerShell のコマンドの書き換えの点検は、タスク3.4で作る
    return undef if $tool eq 'Bash' || $tool eq 'PowerShell';
    return check_other_tool($ctx, $ti);
}

# ConfigChange で点検する場所。file_path があれば、それが属する worktree、無ければ会話の場所のすべて
sub config_targets {
    my ($ctx, $input, $results) = @_;
    my $fp = $input->{file_path};
    return @$results unless defined $fp && !ref $fp && $fp ne '';
    my $wt = worktree_of($ctx, norm_path($fp, $input->{cwd}));
    return () unless defined $wt;
    return $ctx->{place_result}{$wt} if $ctx->{place_result}{$wt};
    return evaluate_place($ctx, $wt, own_base($ctx, $wt));
}

# 場所の点検と書き換えの点検をして、終了コードを返す
sub decide {
    my ($ctx, $event, $input) = @_;
    my $results = check_places($ctx, $input);
    my @bad = grep { !$_->{approved} } @$results;
    if ($event eq 'UserPromptSubmit') {
        user_prompt_context(unapproved_message(prompt => \@bad)) if @bad;
        return 0;
    }
    if ($event eq 'ConfigChange') {
        return 0 if defined $input->{source} && $input->{source} eq 'local_settings';
        my @target = grep { !$_->{approved} } config_targets($ctx, $input, $results);
        return 0 unless @target;
        print STDERR unapproved_message(config => \@target);
        return 2;
    }
    if (@bad) {
        return 0 if allowed_while_unapproved($ctx, $input);
        print STDERR unapproved_message(tool => \@bad);
        return 2;
    }
    my $msg = check_write($ctx, $input);
    return 0 unless defined $msg;
    print STDERR $msg;
    return 2;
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
    my $rc = eval { decide($ctx, $opt->{event}, $input) };
    return on_failure($opt->{event}, $input, $@) unless defined $rc;
    return $rc;
}

exit(main(@ARGV)) unless caller;
1;
