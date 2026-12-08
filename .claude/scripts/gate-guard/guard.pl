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
use File::Glob ();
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
        for my $cand (place_candidates($ctx, $dir, $base)) {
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

# ---------------------------------------------------------------------
# Bash と PowerShell のコマンドを読む
#
# コマンドを字句に分け(lex_bash, lex_ps)、; && || | & と改行と括弧で組み立て(parse_cmds)、
# 場所(cwd)を cd と pushd と popd と丸括弧のサブシェルで追いながら、各コマンドの書き先を点検する(eval_items)

our $LEX_DEPTH  = 0;
our $EVAL_DEPTH = 0;
my $NEST_MAX = 30;

sub _new_word { return { lit => '', pat => '', uq => '', undet => 0, glob => 0, brace => 0, subs => [], raw => '' } }

sub _glob_escape {
    my ($t) = @_;
    $t =~ s/([\\*?\[\]{}~])/\\$1/g;
    return $t;
}

# 引用符の中の文字と、\ で打ち消した文字
sub _add_q {
    my ($w, $t) = @_;
    $w->{lit} .= $t;
    $w->{pat} .= _glob_escape($t);
}

# 引用符の外の文字。* ? [ があればパターンとして展開する
sub _add_uq {
    my ($w, $t) = @_;
    $w->{lit} .= $t;
    (my $p = $t) =~ tr{\\}{/};
    $w->{pat} .= $p;
    $w->{uq}  .= $t;
    $w->{glob} = 1 if $t =~ /[*?\[]/;
}

# 変数やコマンドの置き換え。この字句の値は決まらない
sub _add_x {
    my ($w, $t) = @_;
    $w->{lit} .= $t;
    $w->{pat} .= _glob_escape($t);
    $w->{undet} = 1;
}

# 字句の値の一部から、新しい字句を作る(--target-directory=X の X など)
sub _word_from {
    my ($w, $text) = @_;
    my $n = _new_word();
    $n->{lit}   = $text;
    $n->{pat}   = _glob_escape($text);
    $n->{undet} = $w->{undet};
    $n->{raw}   = $text;
    return $n;
}

sub _ansi {
    my ($s) = @_;
    my %m = (n => "\n", t => "\t", r => "\r", a => "\a", b => "\b", e => "\e", E => "\e", f => "\f", v => "\013");
    $s =~ s/\\(?:x([0-9A-Fa-f]{1,2})|([0-7]{1,3})|(.))/defined $1 ? chr hex $1 : defined $2 ? chr oct $2 : exists $m{$3} ? $m{$3} : $3/gse;
    return $s;
}

sub _enter_lex {
    die "コマンドの入れ子が深すぎて読めない\n" if $LEX_DEPTH > $NEST_MAX;
}

# Bash: $ で始まる置き換えと ` の置き換えを読む。読んだら 1 を返す
sub _bash_dollar {
    my ($r, $w) = @_;
    if ($$r =~ /\G\$\(\(/gc) {
        my $d = 2;
        while ($d > 0 && $$r =~ /\G[^()]*([()])/gc) { $d += $1 eq '(' ? 1 : -1 }
        $$r =~ /\G.*/gcs if $d > 0;
        _add_x($w, '$((...))');
        return 1;
    }
    if ($$r =~ /\G\$\(/gc) {
        push @{ $w->{subs} }, ['bash', lex_bash($r, 1)];
        _add_x($w, '$(...)');
        return 1;
    }
    if ($$r =~ /\G(\$\{[^}]*\}?)/gc) { _add_x($w, $1); return 1 }
    if ($$r =~ /\G(\$(?:[A-Za-z_][A-Za-z0-9_]*|[0-9@*#?\$!-]))/gc) { _add_x($w, $1); return 1 }
    if ($$r =~ /\G`/gc) {
        my $in = '';
        while (1) {
            if    ($$r =~ /\G([^`\\]+)/gc)     { $in .= $1 }
            elsif ($$r =~ /\G\\([`\\\$])/gc)   { $in .= $1 }
            elsif ($$r =~ /\G(\\.)/gcs)        { $in .= $1 }
            elsif ($$r =~ /\G\\/gc)            { $in .= '\\' }
            else  { $$r =~ /\G`/gc; last }
        }
        my $s = $in;
        pos($s) = 0;
        push @{ $w->{subs} }, ['bash', lex_bash(\$s, 0)];
        _add_x($w, '`...`');
        return 1;
    }
    if ($$r =~ /\G\$/gc) { _add_q($w, '$'); return 1 }
    return 0;
}

# Bash: " の中を読む。$end が無ければ文の終わりまで読む(引用符の無いヒアドキュメントの本文)
sub _bash_dq {
    my ($r, $w, $end) = @_;
    while (1) {
        if (defined $end ? $$r =~ /\G([^"\\\$`]+)/gc : $$r =~ /\G([^\\\$`]+)/gc) { _add_q($w, $1) }
        elsif ($$r =~ /\G\\\r?\n/gc)       { }
        elsif ($$r =~ /\G\\([\$`"\\])/gc)  { _add_q($w, $1) }
        elsif ($$r =~ /\G\\/gc)            { _add_q($w, '\\') }
        elsif (_bash_dollar($r, $w))       { }
        elsif (defined $end && $$r =~ /\G"/gc) { last }
        else  { last }
    }
}

# Bash の1つの字句を読む
sub _bash_word {
    my ($r) = @_;
    my $w = _new_word();
    my $start = pos($$r) || 0;
    my $first = 1;
    while (1) {
        if    ($$r =~ /\G'([^']*)'?/gc)                 { _add_q($w, $1) }
        elsif ($$r =~ /\G\$'((?:[^'\\]|\\.)*)'?/gcs)    { _add_q($w, _ansi($1)) }
        elsif ($$r =~ /\G\$?"/gc)                       { _bash_dq($r, $w, '"') }
        elsif ($$r =~ /\G\\\r?\n/gc)                    { }
        elsif ($$r =~ /\G\\(.)/gcs)                     { _add_q($w, $1) }
        elsif ($$r =~ /\G\\\z/gc)                       { }
        elsif (_bash_dollar($r, $w))                    { }
        elsif ($first && $$r =~ /\G~/gc)                { _add_x($w, '~') }
        elsif ($first && $$r =~ /\G[<>]\(/gc) {
            push @{ $w->{subs} }, ['bash', lex_bash($r, 1)];
            _add_x($w, '<(...)');
        }
        elsif ($$r =~ /\G([^\s'"\\\$`;&|()<>]+)/gc)     { _add_uq($w, $1) }
        else  { last }
        $first = 0;
    }
    $w->{raw}   = substr($$r, $start, (pos($$r) || 0) - $start);
    $w->{brace} = $w->{uq} =~ /\{[^{}]*(?:,|\.\.)[^{}]*\}/ ? 1 : 0;
    return $w;
}

# Bash のリダイレクトを読む
sub _bash_redir {
    my ($r, $fd, $op, $pending) = @_;
    my $t = { redir => $op, fd => $fd };
    $$r =~ /\G[ \t]*/gc;
    if ($op eq '<<' || $op eq '<<-') {
        my $w = _bash_word($r);
        $t->{heredoc} = 1;
        $t->{delim}   = $w->{lit};
        $t->{quoted}  = $w->{raw} =~ /['"\\]/ ? 1 : 0;
        $t->{strip}   = $op eq '<<-' ? 1 : 0;
        push @$pending, $t;
        return $t;
    }
    my $w = _bash_word($r);
    $t->{target} = $w;
    $t->{dup} = 1 if ($op eq '>&' || $op eq '<&') && !$w->{undet} && $w->{lit} =~ /\A(?:[0-9]+-?|-)\z/;
    $t->{out} = 1 if !$t->{dup} && $op =~ /\A(?:>|>>|>\||&>|&>>|>&|<>)\z/;
    return $t;
}

# 改行のあとに、待っているヒアドキュメントの本文を読む
sub _read_heredocs {
    my ($r, $pending) = @_;
    for my $h (@$pending) {
        my $body = '';
        while ($$r =~ /\G([^\n]*)(\n|\z)/gc) {
            my ($line, $nl) = ($1, $2);
            my $cmp = $line;
            $cmp =~ s/\r\z//;
            $cmp =~ s/\A\t+// if $h->{strip};
            last if $cmp eq $h->{delim};
            $body .= "$line\n";
            last if $nl eq '';
        }
        $h->{body} = $body;
        next if $h->{quoted};
        my $b = $body;
        pos($b) = 0;
        my $w = _new_word();
        _bash_dq(\$b, $w, undef);
        $h->{subs} = $w->{subs};
    }
    @$pending = ();
}

# Bash のコマンドを字句に分ける。$stop が真なら、対になる ) で止め、) を読み飛ばす
sub lex_bash {
    my ($r, $stop) = @_;
    local $LEX_DEPTH = $LEX_DEPTH + 1;
    _enter_lex();
    my (@toks, @pending);
    my $depth = 0;
    my $len = length $$r;
    while (1) {
        $$r =~ /\G(?:[ \t\r]+|\\\r?\n)+/gc;
        my $p = pos($$r) || 0;
        last if $p >= $len;
        next if $$r =~ /\G#[^\n]*/gc;
        if ($$r =~ /\G\n/gc) {
            push @toks, { op => "\n" };
            _read_heredocs($r, \@pending) if @pending;
            next;
        }
        if ($$r =~ /\G(&&|\|\||;;&?|;&|\|&)/gc) { push @toks, { op => $1 }; next }
        if (substr($$r, $p, 2) =~ /\A[<>]\(/) { push @toks, _bash_word($r); next }
        if ($$r =~ /\G([0-9]*)(&>>|&>|>>|>\||>&|<<<|<<-|<<|<>|<&|>|<)/gc) {
            push @toks, _bash_redir($r, $1, $2, \@pending);
            next;
        }
        if ($$r =~ /\G([;&|()])/gc) {
            my $op = $1;
            if ($op eq '(') { $depth++ }
            elsif ($op eq ')') {
                last if $stop && $depth == 0;
                $depth-- if $depth > 0;
            }
            push @toks, { op => $op };
            next;
        }
        my $w = _bash_word($r);
        if ((pos($$r) || 0) == $p) { pos($$r) = $p + 1; next }
        push @toks, $w;
    }
    return \@toks;
}

# PowerShell: $ で始まる置き換えを読む。読んだら 1 を返す
sub _ps_dollar {
    my ($r, $w) = @_;
    if ($$r =~ /\G\$\(/gc) {
        push @{ $w->{subs} }, ['ps', lex_ps($r, 1)];
        _add_x($w, '$(...)');
        return 1;
    }
    if ($$r =~ /\G(\$\{[^}]*\}?)/gc)                       { _add_x($w, $1); return 1 }
    if ($$r =~ /\G(\$[A-Za-z_][A-Za-z0-9_]*(?::[A-Za-z0-9_]+)?)/gc) { _add_x($w, $1); return 1 }
    if ($$r =~ /\G(\$[\$?^])/gc)                           { _add_x($w, $1); return 1 }
    if ($$r =~ /\G\$/gc)                                   { _add_q($w, '$'); return 1 }
    return 0;
}

sub _ps_dq {
    my ($r, $w) = @_;
    my %m = (n => "\n", t => "\t", r => "\r", 0 => "\0");
    while (1) {
        if    ($$r =~ /\G([^"`\$]+)/gc) { _add_q($w, $1) }
        elsif ($$r =~ /\G""/gc)         { _add_q($w, '"') }
        elsif ($$r =~ /\G`(.)/gcs)      { _add_q($w, exists $m{$1} ? $m{$1} : $1) }
        elsif (_ps_dollar($r, $w))      { }
        else  { $$r =~ /\G"/gc; last }
    }
}

# PowerShell の1つの字句を読む
sub _ps_word {
    my ($r) = @_;
    my $w = _new_word();
    my $start = pos($$r) || 0;
    my $first = 1;
    while (1) {
        if ($first && $$r =~ /\G@'[ \t]*\r?\n(.*?)(?:\r?\n'@|\z)/gcs) { _add_q($w, $1) }
        elsif ($first && $$r =~ /\G@"[ \t]*\r?\n(.*?)(?:\r?\n"@|\z)/gcs) {
            my $b = $1;
            _add_q($w, $b);
            $w->{undet} = 1 if $b =~ /\$/;
        }
        elsif ($first && $$r =~ /\G(@[A-Za-z_][A-Za-z0-9_]*)/gc) { _add_x($w, $1) }
        elsif ($first && $$r =~ /\G@\(/gc) {
            push @{ $w->{subs} }, ['ps', lex_ps($r, 1)];
            _add_x($w, '@(...)');
        }
        elsif ($first && $$r =~ /\G~/gc)              { _add_x($w, '~') }
        elsif ($$r =~ /\G'((?:[^']|'')*)'?/gc)        { (my $t = $1) =~ s/''/'/g; _add_q($w, $t) }
        elsif ($$r =~ /\G"/gc)                        { _ps_dq($r, $w) }
        elsif ($$r =~ /\G`(.)/gcs)                    { _add_q($w, $1) }
        elsif (_ps_dollar($r, $w))                    { }
        elsif ($$r =~ /\G([^\s'"`\$;&|(){}<>,]+)/gc)  { _add_uq($w, $1) }
        else  { last }
        $first = 0;
    }
    $w->{raw} = substr($$r, $start, (pos($$r) || 0) - $start);
    return $w;
}

# PowerShell のコマンドを字句に分ける。$stop が真なら、対になる ) で止め、) を読み飛ばす
sub lex_ps {
    my ($r, $stop) = @_;
    local $LEX_DEPTH = $LEX_DEPTH + 1;
    _enter_lex();
    my @toks;
    my $depth = 0;
    my $len = length $$r;
    while (1) {
        $$r =~ /\G(?:[ \t\r,]+|`\r?\n)+/gc;
        my $p = pos($$r) || 0;
        last if $p >= $len;
        next if $$r =~ /\G<#.*?(?:#>|\z)/gcs;
        next if $$r =~ /\G#[^\n]*/gc;
        if ($$r =~ /\G\n/gc)        { push @toks, { op => "\n" }; next }
        if ($$r =~ /\G(&&|\|\|)/gc) { push @toks, { op => $1 }; next }
        if ($$r =~ /\G([1-6*]?)(>>|>)(&[1-6])?/gc) {
            my $t = { redir => $2, fd => $1 };
            if (defined $3) { $t->{dup} = 1 }
            else {
                $$r =~ /\G[ \t]*/gc;
                $t->{target} = _ps_word($r);
                $t->{out} = 1;
            }
            push @toks, $t;
            next;
        }
        if ($$r =~ /\G</gc) {
            $$r =~ /\G[ \t]*/gc;
            push @toks, { redir => '<', target => _ps_word($r) };
            next;
        }
        if ($$r =~ /\G([;&|(){}])/gc) {
            my $op = $1;
            if ($op eq '(') { $depth++ }
            elsif ($op eq ')') {
                last if $stop && $depth == 0;
                $depth-- if $depth > 0;
            }
            push @toks, { op => $op };
            next;
        }
        my $w = _ps_word($r);
        if ((pos($$r) || 0) == $p) { pos($$r) = $p + 1; next }
        # [型]::メソッド( と $変数.メソッド( は、丸括弧の中をメソッドの引数として、字句に付ける
        if ($w->{raw} =~ /\A[\[\$]/ && $w->{raw} =~ /(?:::|\.)[A-Za-z_][A-Za-z0-9_]*\z/ && $$r =~ /\G\(/gc) {
            $w->{call}  = lex_ps($r, 1);
            $w->{undet} = 1;
        }
        push @toks, $w;
    }
    return \@toks;
}

sub lex_text {
    my ($text, $mode) = @_;
    my $s = $text;
    pos($s) = 0;
    return $mode eq 'ps' ? lex_ps(\$s, 0) : lex_bash(\$s, 0);
}

# PowerShell の丸括弧の中が、文字の値だけの式('a' や 'a','b')なら、その値の字句の写しを返す。
# そのほかの式(コマンドや変数で始まるもの)なら、空の一覧を返す
sub _ps_literal_values {
    my ($toks) = @_;
    my @w = grep { !(defined $_->{op} && $_->{op} eq "\n") } @$toks;
    return () unless @w;
    return () if grep { defined $_->{op} || $_->{redir} || $_->{call} } @w;
    return () unless $w[0]{raw} =~ /\A\@?['"]/;
    return map { my $c = { %$_ }; $c->{subs} = []; $c } @w;
}

# 字句を組み立てる。返す値は、区切り(; && || & 改行)ごとの項目の一覧。
# 項目は、| でつないだ要素(コマンドか括弧のまとまり)の一覧と、その後ろの区切りを持つ
sub parse_cmds {
    my ($toks, $mode) = @_;
    my $i = 0;
    return _parse_list($toks, \$i, undef, $mode);
}

sub _parse_list {
    my ($toks, $ir, $closer, $mode) = @_;
    local $LEX_DEPTH = $LEX_DEPTH + 1;
    _enter_lex();
    my (@items, @elems);
    my $piped = 0;
    my $flush = sub {
        my ($sep) = @_;
        push @items, { elems => [@elems], sep => $sep, piped => $piped } if @elems;
        @elems = ();
        $piped = 0;
    };
    while ($$ir < @$toks) {
        my $t = $toks->[$$ir];
        if (defined $t->{op}) {
            my $op = $t->{op};
            last if defined $closer && $op eq $closer;
            $$ir++;
            if ($op eq '(' || ($mode eq 'ps' && $op eq '{')) {
                my $inner = _parse_list($toks, $ir, $op eq '(' ? ')' : '}', $mode);
                $$ir++ if $$ir < @$toks;
                my @redirs;
                push @redirs, $toks->[$$ir++] while $$ir < @$toks && $toks->[$$ir]{redir};
                push @elems, { group => $inner, redirs => \@redirs, subshell => ($op eq '(' && $mode eq 'bash') ? 1 : 0, brace => $op eq '{' ? 1 : 0 };
                next;
            }
            if ($op eq '|' || $op eq '|&') { $piped = 1; next }
            # 区切りと、対になる相手の無い閉じ括弧
            $flush->($op);
            next;
        }
        my (@words, @redirs);
        while ($$ir < @$toks) {
            my $x = $toks->[$$ir];
            # PowerShell: コマンドの字句のあとの丸括弧は、そのコマンドの引数(式)である。
            # 中は、コマンドとしても見る(group_eval)
            if ($mode eq 'ps' && defined $x->{op} && $x->{op} eq '(' && @words) {
                $$ir++;
                my $s = $$ir;
                my $inner = _parse_list($toks, $ir, ')', $mode);
                my @vals = _ps_literal_values([ @$toks[$s .. $$ir - 1] ]);
                $$ir++ if $$ir < @$toks;
                if (!@vals) {
                    my $g = _new_word();
                    @$g{qw(lit raw undet)} = ('(...)', '(...)', 1);
                    @vals = ($g);
                }
                # -名前:(値) は、-名前:値 の1つの字句にする
                if (!$words[-1]{undet} && $words[-1]{lit} =~ /\A-[A-Za-z][A-Za-z0-9-]*:\z/) {
                    my $p = pop @words;
                    $vals[0] = _word_from($vals[0], $p->{lit} . $vals[0]{lit});
                }
                $vals[0]{group_eval} = $inner;
                push @words, @vals;
                next;
            }
            last if defined $x->{op};
            $$ir++;
            # PowerShell: $( ) と @( ) だけの字句で、中が文字の値の式なら、その値を引数にする
            if ($mode eq 'ps' && !$x->{redir} && $x->{raw} =~ /\A[\$\@]\(.*\)\z/s && @{ $x->{subs} } == 1) {
                my @vals = _ps_literal_values($x->{subs}[0][1]);
                if (@vals) { $vals[0]{subs} = $x->{subs}; push @words, @vals; next }
            }
            if ($x->{redir}) { push @redirs, $x } else { push @words, $x }
        }
        push @elems, { words => \@words, redirs => \@redirs };
    }
    $flush->('');
    return \@items;
}

# ---------------------------------------------------------------------
# コマンドの書き先の点検

my %CD_NAMES = (
    bash => { map { $_ => 1 } qw(cd pushd popd) },
    ps   => { map { $_ => 1 } qw(cd chdir sl set-location pushd push-location popd pop-location) },
);
# 読むだけのコマンド(設計の一覧と、PowerShell の同じ働きのコマンド)
my %READ_ONLY = map { $_ => 1 } qw(cat head tail grep rg ls stat wc diff cmp sha256sum sort cut tr pwd echo find sed
    get-content get-childitem write-output get-location sort-object compare-object);
my %STATE_BUILTINS = map { $_ => 1 } qw(export declare local readonly typeset unset);
# 環境変数を変えないと分かっているコマンド。同じコマンドの git の結果を見込めるかを、これで見る(eval_cmd の state_unsure)。
# find は -exec と -execdir で、sed は e のコマンドで、ほかのコマンドを別の場所でくり返し動かすので入れない
my %ENV_NEUTRAL = (
    (map { $_ => 1 } grep { $_ ne 'find' && $_ ne 'sed' } keys %READ_ONLY),
    (map { $_ => 1 } keys %{ $CD_NAMES{bash} }, keys %{ $CD_NAMES{ps} }),
    (map { $_ => 1 } qw(git true false)),
);
# 後ろに続くコマンドを動かすだけのコマンドと、その値を取るオプション
my %WRAPPERS = (
    env     => { map { $_ => 1 } qw(-u --unset -C --chdir) },
    command => {},
    builtin => {},
    nohup   => {},
    setsid  => {},
    exec    => { '-a' => 1 },
    timeout => { map { $_ => 1 } qw(-s --signal -k --kill-after) },
    nice    => { map { $_ => 1 } qw(-n --adjustment) },
    ionice  => { map { $_ => 1 } qw(-c --class -n --classdata) },
    stdbuf  => { map { $_ => 1 } qw(-i -o -e --input --output --error) },
    sudo    => { map { $_ => 1 } qw(-u --user -g --group -C --close-from -D --chdir -p --prompt -r --role -t --type -U --other-user -T --command-timeout) },
    doas    => { map { $_ => 1 } qw(-u -C) },
    xargs   => { map { $_ => 1 } qw(-I -L -n -P -s -d -E -a --arg-file --max-args --max-procs --max-chars --delimiter --max-lines) },
    busybox => {},
    winpty  => {},
);
# オプションのあとに、コマンドの前に置く値の数(timeout の時間)
my %WRAPPER_POSITIONAL = (timeout => 1);
my %SHELLS         = map { $_ => 1 } qw(bash sh zsh dash ksh);
# 文の中で書き先が決まるコマンド(cmd /c と Start-Process は、渡した文字の全体が1つの字句になるため、ここで見る。
# trap watch su flock script runuser も、引数の文をコマンドとして動かすため、ここで見る)
my %INTERPRETERS   = map { $_ => 1 } qw(awk gawk mawk nawk python python3 py pypy node nodejs deno bun ruby php lua tclsh cmd start-process saps trap watch su flock script runuser);
my %COPY_LIKE      = (
    bash => { map { $_ => 1 } qw(cp install ln rsync mv) },
    ps   => { map { $_ => 1 } qw(cp copy cpi copy-item mv move mi move-item install ln rsync) },
);
my %MOVE_NAMES = map { $_ => 1 } qw(mv move mi move-item);
my $FIND_WRITE = qr/\A-(?:delete|fprint|fprint0|fprintf|fls)\z/;
my %SORT_LONG_FLAGS = map { $_ => 1 } qw(ignore-leading-blanks dictionary-order ignore-case general-numeric-sort
    ignore-nonprinting month-sort human-numeric-sort numeric-sort random-sort reverse version-sort check debug merge
    stable unique zero-terminated help version);
my %SED_LONG_FLAGS = map { $_ => 1 } qw(quiet silent regexp-extended separate unbuffered null-data posix debug
    sandbox follow-symlinks help version);
# cp mv install ln rsync の、値を取らない1文字のオプションと長いオプション
my %COPY_SHORT_FLAGS = (
    cp      => 'abdfiHlLnPpRrsTuvxZ',
    mv      => 'bfinTuvZ',
    install => 'bcCdDpsTvZ',
    ln      => 'bdFfiLnPrsTv',
    rsync   => 'vqcarRbulLkKHpEAXogDtOJSWxCyIzhnPimdsF08',
);
my %COPY_LONG_FLAGS = map { $_ => 1 } qw(archive attributes-only backup copy-contents debug dereference force
    interactive link no-dereference no-clobber no-target-directory one-file-system parents recursive remove-destination
    strip-trailing-slashes symbolic-link update verbose help version compare directory preserve-context
    preserve-timestamps logical physical relative verbose quiet checksum dirs links copy-links safe-links hard-links
    perms executability acls xattrs owner group devices specials times omit-dir-times omit-link-times super fake-super
    sparse dry-run whole-file one-file-system existing ignore-existing remove-source-files delete delete-before
    delete-during delete-delay delete-after delete-excluded ignore-errors force prune-empty-dirs numeric-ids
    ignore-times size-only compress cvs-exclude from0 protect-args human-readable progress stats itemize-changes
    partial mkpath inplace append append-verify no-implied-dirs keep-dirlinks copy-unsafe-links no-perms no-owner
    no-group no-times no-recursive no-relative);
# rsync の、パスでない値を取る長いオプション(名前を省かずに書いたときだけ、値を見ない)
my %RSYNC_NON_PATH_VALUES = map { $_ => 1 } qw(exclude include filter rsh chmod chown usermap groupmap rsync-path
    bwlimit timeout contimeout port max-size min-size max-delete modify-window block-size compress-level skip-compress
    out-format info debug iconv protocol checksum-choice);
my $GATE_WORK_SCRIPT = '.claude/scripts/gate-work/gate-work.sh';

sub new_state {
    my ($ctx, $mode, $cwd) = @_;
    return {
        ctx    => $ctx,
        mode   => $mode,
        cwd    => $cwd,
        oldpwd => undef,
        stack  => [],
        # CDPATH: 文字は決まった値(空は無し)、undef は決まらない値
        cdpath => defined $ENV{CDPATH} ? $ENV{CDPATH} : '',
        res    => {},
    };
}

sub _clone_state {
    my ($S) = @_;
    return { %$S, stack => [ @{ $S->{stack} } ] };
}

sub _deny {
    my ($S, $target, $why) = @_;
    $S->{res}{msg} = write_message($target, $why) unless defined $S->{res}{msg};
}

# 場所の決まらないパス: どこにある everywhere のパスで終わるかだけを見る
sub suffix_check {
    my ($S, $text) = @_;
    (my $n = "/$text") =~ tr{\\}{/};
    $n = lc $n if folds_case();
    for my $e (@{ $S->{ctx}{list}{everywhere} }) {
        my $tail = '/' . list_path($e);
        return _deny($S, $text, "どこにある $e も書き換えません。")
            if length($n) >= length($tail) && substr($n, -length $tail) eq $tail;
    }
}

sub check_path {
    my ($S, $lit) = @_;
    return unless defined $lit && $lit ne '';
    my $p = norm_path($lit, $S->{cwd});
    return suffix_check($S, $lit) unless defined $p;
    my $why = write_denied_reason($S->{ctx}, $p);
    _deny($S, $lit, $why) if defined $why;
}

# 字句の値を、* ? [ と { , } を展開した値の一覧にする
sub expand_word {
    my ($S, $w) = @_;
    return ($w->{lit}) unless $w->{glob} || $w->{brace};
    my $pat = $w->{pat};
    $pat =~ s{\A/([A-Za-z])(?=/|\z)}{$1:} if is_windows();
    if (!_is_abs($pat)) {
        return ($w->{lit}) unless defined $S->{cwd};
        $pat = _glob_escape($S->{cwd}) . '/' . $pat;
    }
    my @r = File::Glob::bsd_glob($pat, File::Glob::GLOB_NOCHECK() | File::Glob::GLOB_QUOTE() | ($w->{brace} ? File::Glob::GLOB_BRACE() : 0));
    return @r ? @r : ($w->{lit});
}

sub check_word {
    my ($S, $w) = @_;
    return unless $w;
    return suffix_check($S, $w->{lit}) if $w->{undet};
    check_path($S, $_) for expand_word($S, $w);
}

# 一般の決まり: - で始まらない引数と、--名前=値 と PowerShell の -名前:値 の値を見る。
# Bash の、- と1文字のすぐあとに続く値(curl の -o<パス> など)も見る。
# 名前=値 の形の引数(dd の of=X など)は、引数の全体と値の両方を見る
# - で始まる引数の中の値を見る。Bash の短いオプションは、どの文字が値を取るかがコマンドごとに違うため、
# 2文字目から後ろのすべての位置で切った値を見る(curl -so<パス> のように、値を取らない文字のあとに続く値も見る)
sub check_opt_values {
    my ($S, $w) = @_;
    my $l = $w->{lit};
    if ($l =~ /\A--[^=]+=(.+)\z/s || ($S->{mode} eq 'ps' && $l =~ /\A-[A-Za-z][A-Za-z0-9-]*:(.+)\z/s)) {
        return check_word($S, _word_from($w, $1));
    }
    return unless $S->{mode} eq 'bash' && $l =~ /\A-[^-]/;
    for my $i (2 .. length($l) - 1) {
        (my $v = substr($l, $i)) =~ s/\A=//;
        check_word($S, _word_from($w, $v)) if $v ne '';
    }
}

sub check_args {
    my ($S, $args) = @_;
    for my $w (@$args) {
        my $l = $w->{lit};
        if ($l =~ /\A-/) {
            check_opt_values($S, $w);
            next;
        }
        check_word($S, _word_from($w, $1)) if $l =~ /\A[A-Za-z_][A-Za-z0-9_.-]*=(.+)\z/s;
        check_word($S, $w);
    }
}

# 文の中のパスらしい部分をすべて見る(awk や perl -e のように、コマンドの中で書き先が決まるとき)
sub token_scan {
    my ($S, @texts) = @_;
    for my $t (@texts) {
        next unless defined $t;
        for my $tok (split /[\s'"=,;()<>|&{}\[\]`\$]+/, $t) {
            check_path($S, $tok) if $tok ne '';
        }
    }
}

# 承認された中身の会話の場所の中の gate-work.sh を指すか
sub is_gate_work {
    my ($S, $w) = @_;
    return 0 if !$w || $w->{undet};
    my $p = norm_path($w->{lit}, $S->{cwd});
    return 0 unless defined $p;
    my $wt = worktree_of($S->{ctx}, $p);
    return 0 unless defined $wt && grep { $_ eq $wt } @{ $S->{ctx}{places} };
    return $p eq "$wt/" . list_path($GATE_WORK_SCRIPT) ? 1 : 0;
}

sub _split_cdpath {
    my ($s) = @_;
    my @p = split /:/, $s, -1;
    my @out;
    while (@p) {
        my $x = shift @p;
        $x .= ':' . shift @p if is_windows() && $x =~ /\A[A-Za-z]\z/ && @p && $p[0] =~ m{\A[/\\]};
        push @out, $x;
    }
    return @out;
}

# cd の行き先を正規化したパスで返す。決まらなければ undef
sub resolve_cd {
    my ($S, $t, $cdpath) = @_;
    return norm_path($t) if _is_abs(_slashes($t));
    my $cwd = $S->{cwd};
    return undef unless defined $cwd;
    return norm_path($t, $cwd) if _slashes($t) =~ m{\A\.\.?(?:/|\z)};
    return undef unless defined $cdpath;
    for my $e (_split_cdpath($cdpath)) {
        my $base = $e eq '' ? $cwd : norm_path($e, $cwd);
        next unless defined $base;
        my $cand = norm_path($t, $base);
        return $cand if defined $cand && -d $cand;
    }
    return norm_path($t, $cwd);
}

# cd の引数を返す。(字句か undef, 行き先が決まらないか)
sub _cd_arg {
    my ($S, $kind, $args) = @_;
    my @a = @$args;
    if ($S->{mode} eq 'ps') {
        my $arg;
        while (@a) {
            my $w = shift @a;
            my $l = $w->{undet} ? '' : $w->{lit};
            if ($l =~ /\A-(?:path|literalpath|lp|pspath)(?::(.+))?\z/si) { $arg = defined $1 ? _word_from($w, $1) : shift @a; next }
            if ($l =~ /\A-stackname(:.+)?\z/si) { shift @a unless defined $1; next }
            next if $l =~ /\A-[A-Za-z]/;
            $arg = $w unless defined $arg;
        }
        return ($arg, 0);
    }
    while (@a && !$a[0]{undet}) {
        my $l = $a[0]{lit};
        if ($l eq '--') { shift @a; last }
        if ($kind eq 'cd' && $l =~ /\A-[LPe@]+\z/) { shift @a; next }
        return (undef, 1) if $kind ne 'cd' && ($l eq '-n' || $l =~ /\A[-+][0-9]+\z/);
        last;
    }
    return ($a[0], 0);
}

# cd と pushd と popd(PowerShell は Set-Location と Push-Location と Pop-Location も)で、場所を動かす
sub apply_cd {
    my ($S, $name, $args, $tmp) = @_;
    my $old  = $S->{cwd};
    my $kind = $name =~ /\A(?:pushd|push-location)\z/ ? 'push' : $name =~ /\A(?:popd|pop-location)\z/ ? 'pop' : 'cd';
    my ($arg, $bad) = _cd_arg($S, $kind, $args);
    my $new;
    if ($bad) {
        $new = undef;
    } elsif ($kind eq 'pop') {
        if (defined $arg) { $new = undef }
        else {
            # 積んだ場所が無ければ、popd は失敗して場所は変わらない
            return unless @{ $S->{stack} };
            $new = shift @{ $S->{stack} };
        }
    } elsif (!defined $arg) {
        if ($kind eq 'push') {
            return unless @{ $S->{stack} };
            $new = shift @{ $S->{stack} };
            unshift @{ $S->{stack} }, $old;
            @$S{qw(cwd oldpwd)} = ($new, $old);
            return;
        }
        $new = undef;
    } elsif ($arg->{undet}) {
        $new = undef;
        # 行き先が変数で決まらない cd は、後ろの git の場所を見込めなくする
        $S->{res}{state_unsure} = 1;
    } elsif ($arg->{lit} eq '-') {
        $new = $S->{oldpwd};
    } elsif ($S->{mode} eq 'ps' && $arg->{lit} eq '+') {
        $new = undef;
    } else {
        my $cdpath = $S->{mode} eq 'ps' ? '' : exists $tmp->{CDPATH} ? $tmp->{CDPATH} : $S->{cdpath};
        $new = resolve_cd($S, $arg->{lit}, $cdpath);
        # 今は無いフォルダへの cd は失敗して場所が変わらないので、後ろの git の場所の見込みが外れる
        $S->{res}{state_unsure} = 1 if !defined $new || !-d $new;
    }
    unshift @{ $S->{stack} }, $old if $kind eq 'push';
    @$S{qw(cwd oldpwd)} = ($new, $old);
}

sub _bodies {
    my ($redirs) = @_;
    my @b;
    for my $x (@$redirs) {
        if ($x->{heredoc}) { push @b, $x->{body} if defined $x->{body} }
        elsif ($x->{redir} eq '<<<' && $x->{target}) { push @b, $x->{target}{lit} }
    }
    return @b ? join("\n", @b) : undef;
}

sub eval_subs {
    my ($S, $subs) = @_;
    for my $sub (@{ $subs || [] }) {
        my ($mode, $toks) = @$sub;
        local $EVAL_DEPTH = $EVAL_DEPTH + 1;
        die "コマンドの入れ子が深すぎて読めない\n" if $EVAL_DEPTH > $NEST_MAX;
        my $c = _clone_state($S);
        $c->{mode} = $mode;
        eval_items($c, parse_cmds($toks, $mode));
    }
}

sub eval_text {
    my ($S, $mode, $text) = @_;
    return unless defined $text && $text ne '';
    local $EVAL_DEPTH = $EVAL_DEPTH + 1;
    die "コマンドの入れ子が深すぎて読めない\n" if $EVAL_DEPTH > $NEST_MAX;
    my $saved = $S->{mode};
    $S->{mode} = $mode;
    eval_items($S, parse_cmds(lex_text($text, $mode), $mode));
    $S->{mode} = $saved;
}

sub check_redirs {
    my ($S, $redirs) = @_;
    for my $x (@$redirs) {
        eval_subs($S, $x->{target}{subs}) if $x->{target};
        eval_subs($S, $x->{subs}) if $x->{subs};
        check_word($S, $x->{target}) if $x->{out} && $x->{target};
    }
}

sub eval_items {
    my ($S, $items) = @_;
    for my $it (@$items) {
        return if defined $S->{res}{msg};
        # Bash では、| でつないだコマンドと & で後ろで動かすコマンドは、別のシェルで動く
        my $own = $S->{mode} eq 'bash' && (@{ $it->{elems} } > 1 || $it->{piped} || $it->{sep} eq '&');
        # || の後ろは前が失敗したときだけ動き、& の前は後ろと同時に動くので、書いた順のとおりには動かない。
        # PowerShell の { } は後で動くか、入力ごとにくり返し動く。中身の無い ( ) は Bash の関数の定義(name() {…})である
        $S->{res}{state_unsure} = 1 if $it->{sep} eq '||' || $it->{sep} eq '&';
        $S->{res}{state_unsure} = 1 if grep { $_->{group} && ($_->{brace} || !@{ $_->{group} }) } @{ $it->{elems} };
        for my $e (@{ $it->{elems} }) {
            my $s = $own ? _clone_state($S) : $S;
            if ($e->{group}) {
                check_redirs($s, $e->{redirs});
                eval_items($e->{subshell} ? _clone_state($s) : $s, $e->{group});
            } else {
                eval_cmd($s, $e);
            }
        }
    }
}

my $BASH_KEYWORDS = qr/\A(?:!|\{|\}|if|then|else|elif|fi|do|done|while|until|time)\z/;
my $BASH_SKIP     = qr/\A(?:for|case|select|\[\[)\z/;

sub eval_cmd {
    my ($S, $c) = @_;
    my @words = @{ $c->{words} };
    eval_subs($S, $_->{subs}) for @words;
    eval_items(_clone_state($S), $_->{group_eval}) for grep { $_->{group_eval} } @words;
    check_redirs($S, $c->{redirs});
    # このコマンドが、同じコマンドのほかの部分の環境変数を変えうるか。変数や置き換えを含む字句
    # (${X:=値} $((X=1)) など)は、コマンドの名前によらず変えうる側に倒す。
    # 関数とループは書いた順と動く順をずらすので、位置によらず、入力のどこかにあれば行き先を見込む git を止める(check_command)
    my $dirty = grep { $_->{undet} || @{ $_->{subs} || [] } || $_->{group_eval} || $_->{call} }
        @words, map { $_->{target} || () } @{ $c->{redirs} };
    $dirty ||= grep { $_->{subs} && @{ $_->{subs} } } @{ $c->{redirs} };
    my %tmp;
    if ($S->{mode} eq 'bash') {
        while (@words && $words[0]{raw} =~ /\A([A-Za-z_][A-Za-z0-9_]*)\+?=/) {
            my $name = $1;
            my $w = shift @words;
            (my $v = $w->{lit}) =~ s/\A[^=]*=//;
            $tmp{$name} = $w->{undet} ? undef : $v;
        }
        # NAME=値 は、そのコマンドの環境変数を変える(コマンドが無いときはシェルの変数を変える)ので、
        # このコマンドの git にも効かせる
        $S->{res}{state_unsure} = 1 if %tmp;
        if (!@words) {
            $S->{cdpath} = $tmp{CDPATH} if exists $tmp{CDPATH};
            return;
        }
        # while until if function などは、中身をくり返すか、後で動かすか、動かさないことがある
        $S->{res}{state_unsure} = 1 if !$words[0]{undet} && ($words[0]{raw} =~ $BASH_KEYWORDS || $words[0]{raw} eq 'function');
        shift @words while @words && !$words[0]{undet} && $words[0]{raw} =~ $BASH_KEYWORDS;
        # function 名前 { 中身 }: function と名前を外し、中身のコマンドを見る
        if (@words && $words[0]{raw} eq 'function') {
            splice @words, 0, 2;
            shift @words while @words && !$words[0]{undet} && $words[0]{raw} =~ $BASH_KEYWORDS;
        }
        if (!@words) {
            $S->{res}{state_unsure} = 1 if $dirty;
            return;
        }
        if ($words[0]{raw} =~ $BASH_SKIP) {
            $S->{res}{state_unsure} = 1;
            return;
        }
    }
    for my $w (@words) { check_call($S, $w->{call}) if $w->{call} }
    # 環境変数を変えないと分かっているコマンドのほかは、後ろの git の結果を見込めなくする。
    # env NAME=値 git ... のように、コマンドの中で動かす git にも効かせるため、動かす前に付ける
    $S->{res}{state_unsure} = 1 if $words[0]{undet} || !$ENV_NEUTRAL{ _cmd_name($S, $words[0]) };
    run_cmd($S, \@words, \%tmp, _bodies($c->{redirs}));
    $S->{res}{state_unsure} = 1 if $dirty;
}

# PowerShell の .NET のメソッドの呼び出し([IO.File]::WriteAllText(...) など)の引数を、一般の決まりで見る
sub check_call {
    my ($S, $toks) = @_;
    for my $t (@$toks) {
        next if defined $t->{op} || $t->{redir};
        eval_subs($S, $t->{subs});
        check_call($S, $t->{call}) if $t->{call};
        check_word($S, $t);
    }
}

sub _cmd_name {
    my ($S, $w) = @_;
    my $name = $w->{lit};
    return $name if $w->{undet};
    $name =~ s{\A.*[/\\]}{};
    $name = lc $name if $S->{mode} eq 'ps' || folds_case();
    $name =~ s/\.exe\z//i;
    # 版の付いた名前(python3.12 bash5 など)は、版を除いた名前がシェルか文を動かすコマンドなら、その名前にする
    (my $bare = $name) =~ s/(?<=[a-z])-?[0-9][0-9.]*\z//;
    return $bare if $bare ne $name && ($SHELLS{$bare} || $INTERPRETERS{$bare} || $bare =~ /\A(?:perl|pwsh|powershell)\z/);
    return $name;
}

sub run_cmd {
    my ($S, $words, $tmp, $body) = @_;
    my ($cmd, @args) = @$words;
    my $mode = $S->{mode};
    my $ps   = $mode eq 'ps';
    return if is_gate_work($S, $cmd);
    my $name = _cmd_name($S, $cmd);
    return apply_cd($S, $name, \@args, $tmp) if $CD_NAMES{$mode}{$name};
    if (!$ps && $STATE_BUILTINS{$name}) {
        for my $w (@args) {
            if ($name eq 'unset') { $S->{cdpath} = '' if $w->{lit} eq 'CDPATH'; next }
            $S->{cdpath} = $w->{undet} ? undef : $1 if $w->{lit} =~ /\ACDPATH=(.*)\z/s;
        }
        return;
    }
    if (!$ps && $WRAPPERS{$name}) {
        my $values = $WRAPPERS{$name};
        my $pos    = $WRAPPER_POSITIONAL{$name} || 0;
        my @a = @args;
        my $T = $S;
        while (@a) {
            my $l = $a[0]{undet} ? '' : $a[0]{lit};
            if (($name eq 'env' || $name eq 'sudo') && $l =~ /\A[A-Za-z_][A-Za-z0-9_]*=/) { shift @a; next }
            # env -C と sudo -D: 動かすコマンドの場所を変える
            my $opt = $name eq 'env' ? 'C' : $name eq 'sudo' ? 'D' : undef;
            if (defined $opt && $l =~ /\A(?:-\Q$opt\E|--chdir)(?:=?(.+))?\z/s) {
                my $w = shift @a;
                my $d = defined $1 ? _word_from($w, $1) : shift @a;
                $T = _clone_state($T);
                # CDPATH は使わない
                $T->{cwd} = (!$d || $d->{undet}) ? undef
                          : _is_abs(_slashes($d->{lit})) ? norm_path($d->{lit})
                          : defined $T->{cwd} ? norm_path($d->{lit}, $T->{cwd}) : undef;
                next;
            }
            # env -S: 値の文を、引数に分けてコマンドとして動かす
            if ($name eq 'env' && $l =~ /\A(?:-S|--split-string)(?:=?(.+))?\z/s) {
                shift @a;
                my $v = defined $1 ? $1 : @a ? (shift @a)->{lit} : '';
                return eval_text(_clone_state($T), 'bash', join(' ', $v, map { $_->{lit} } @a));
            }
            if ($l eq '--') { shift @a; last }
            if ($values->{$l}) { splice @a, 0, 2; next }
            if ($l =~ /\A-/) { shift @a; next }
            if ($pos > 0) { shift @a; $pos--; next }
            last;
        }
        return @a ? run_cmd($T, \@a, $tmp, $body) : undef;
    }
    return read_only_cmd($S, $name, \@args, $body) if $READ_ONLY{$name};
    # git のコマンドは、git の決まりだけで止めるか通すかを決める
    return git_cmd($S, [ $cmd, @args ]) if $name eq 'git';
    return run_shell($S, $name, \@args, $body) if $SHELLS{$name} || (!$ps && ($name eq 'source' || $name eq '.'));
    return eval_text($S, 'bash', join(' ', map { $_->{lit} } @args)) if !$ps && $name eq 'eval';
    if ($ps && ($name eq 'invoke-expression' || $name eq 'iex')) {
        my @a = @args;
        if (@a && !$a[0]{undet} && $a[0]{lit} =~ /\A-command(?::(.+))?\z/si) {
            my $v = $1;
            my $w = shift @a;
            unshift @a, _word_from($w, $v) if defined $v;
        }
        return eval_text($S, 'ps', join(' ', map { $_->{lit} } @a));
    }
    return run_pwsh($S, \@args) if $name eq 'pwsh' || $name eq 'powershell';
    return run_perl($S, \@args, $body) if $name eq 'perl';
    return token_scan($S, (map { $_->{lit} } @args), $body) if $INTERPRETERS{$name};
    return copy_like($S, $name, \@args) if $COPY_LIKE{$mode}{$name};
    check_args($S, \@args);
}

sub read_only_cmd {
    my ($S, $name, $args, $body) = @_;
    if ($name eq 'sort' && $S->{mode} eq 'bash') {
        my @a = @$args;
        # 値を取らないと分かっているオプションのほかは、値(すぐあとに続く文字か、次の語)を書き先として見る
        while (@a) {
            my $w = shift @a;
            my $l = $w->{lit};
            last if $l eq '--';
            next if $w->{undet} || $l !~ /\A-./s;
            check_opt_values($S, $w);
            if ($l =~ /\A--([^=]+)(=)?/s) {
                next if defined $2;
                my $n = $1;
                my @m = grep { index($_, $n) == 0 } keys %SORT_LONG_FLAGS;
                check_word($S, shift @a) if @a && !$SORT_LONG_FLAGS{$n} && @m != 1;
                next;
            }
            my $cl = substr($l, 1);
            while (length $cl) {
                my $ch = substr($cl, 0, 1, '');
                next if index('bdfgiMhnRrVcCmsuz', $ch) >= 0;
                check_word($S, shift @a) if $cl eq '' && @a;
                last;
            }
        }
        return;
    }
    if ($name eq 'find') {
        # -exec などのあとの ; か + までは、find が動かすコマンドとして見る。
        # {} は、探し始めるパスに置き換える(見つかるパスは、そのパスか、その下にある)
        my (@rest, $write, @roots);
        for my $w (@$args) {
            last if !$w->{undet} && $w->{lit} =~ /\A[-(!]/;
            push @roots, $w;
        }
        @roots = (_word_from(_new_word(), '.')) unless @roots;
        my @a = @$args;
        while (@a) {
            my $w = shift @a;
            if (!$w->{undet} && $w->{lit} =~ /\A-(?:exec|execdir|ok|okdir)\z/) {
                my @c;
                while (@a) {
                    my $x = shift @a;
                    last if !$x->{undet} && ($x->{lit} eq ';' || $x->{lit} eq '+');
                    push @c, $x;
                }
                next unless @c;
                for my $root (@roots) {
                    my @cw = map {
                        my $x = $_;
                        if (index($x->{lit}, '{}') >= 0) {
                            (my $l = $x->{lit}) =~ s/\{\}/$root->{lit}/g;
                            $x = _word_from($x, $l);
                            $x->{undet} ||= $root->{undet};
                        }
                        $x;
                    } @c;
                    run_cmd(_clone_state($S), \@cw, {}, undef);
                }
                next;
            }
            $write = 1 if $w->{lit} =~ $FIND_WRITE;
            push @rest, $w;
        }
        check_args($S, \@rest) if $write;
        return;
    }
    return sed_cmd($S, $args, $body) if $name eq 'sed';
}

# sed: 文(-e の値か、-e が無ければ最初のオプションでない引数)の w と W のあとのパスを見て、
# e のあとの文を Bash のコマンドとして読む。-i と -f と、知らないオプションがあれば、
# 引数とヒアドキュメントの本文のパスらしい部分をすべて見る
sub sed_cmd {
    my ($S, $args, $body) = @_;
    my (@scripts, @ops, $write, $have_e);
    my @a = @$args;
    my $next_lit = sub {
        my $x = shift @a;
        $write = 1 if !$x || $x->{undet};
        return $x ? $x->{lit} : '';
    };
    while (@a) {
        my $w = shift @a;
        if ($w->{undet}) { $write = 1; push @ops, $w; next }
        my $l = $w->{lit};
        if ($l eq '--') { push @ops, @a; last }
        if ($l =~ /\A--([^=]+)(?:=(.*))?\z/s) {
            my ($n, $v) = ($1, $2);
            my @m = grep { index($_, $n) == 0 } ('expression', 'line-length', keys %SED_LONG_FLAGS);
            if ($n eq 'expression' || (@m == 1 && $m[0] eq 'expression')) {
                $have_e = 1;
                push @scripts, defined $v ? $v : $next_lit->();
            }
            elsif ($n eq 'line-length' || (@m == 1 && $m[0] eq 'line-length')) { shift @a unless defined $v }
            elsif (!$SED_LONG_FLAGS{$n} && @m != 1) { $write = 1 }
            next;
        }
        if ($l =~ /\A-(.+)\z/s) {
            my $cl = $1;
            while (length $cl) {
                my $ch = substr($cl, 0, 1, '');
                next if index('nrEsuz', $ch) >= 0;
                if ($ch eq 'e') { $have_e = 1; push @scripts, $cl ne '' ? $cl : $next_lit->() }
                elsif ($ch eq 'l') { shift @a if $cl eq '' }
                else { $write = 1 }
                last;
            }
            next;
        }
        push @ops, $w;
    }
    if (!$have_e && @ops) {
        my $x = shift @ops;
        $write = 1 if $x->{undet};
        push @scripts, $x->{lit};
    }
    for my $sc (@scripts) {
        # s コマンドの e のフラグは、置き換えたあとの行をコマンドとして動かす
        # (置き換えの文の \ を外して、Bash のコマンドとして読む)
        $write = 1 if $sc =~ /[\/|,#:!\@%][gpiImM0-9]*e[gpiImMe0-9]*[ \t]*(?:[;\}\n]|\z)/;
        while ($sc =~ /s(.)((?:\\.|(?!\1).)*)\1((?:\\.|(?!\1).)*)\1([gpiImMe0-9]*)/gs) {
            my ($repl, $fl) = ($3, $4);
            next unless $fl =~ /e/;
            (my $c = $repl) =~ s/\\(.)/$1/gs;
            eval { eval_text(_clone_state($S), 'bash', $c); 1 } or token_scan($S, $c);
        }
        while ($sc =~ /[wW](?=[ \t]*([^\n]*))/g) {
            my $c = $1;
            check_path($S, $c) if $c ne '';
        }
        while ($sc =~ /e(?=[ \t]*([^\n]*))/g) {
            my $c = $1;
            next unless $c =~ /\S/;
            eval { eval_text(_clone_state($S), 'bash', $c); 1 } or token_scan($S, $c);
        }
    }
    token_scan($S, (map { $_->{lit} } @$args), $body) if $write;
}

# bash と sh: -c の文は Bash のコマンドとして読む。動かすスクリプトのパスは見ない。
# スクリプトも -c も無ければ、ヒアドキュメントの本文を Bash のコマンドとして読む
sub run_shell {
    my ($S, $name, $args, $body) = @_;
    my @a = @$args;
    if ($name eq 'source' || $name eq '.') {
        my $script = shift @a;
        return if !$script || is_gate_work($S, $script);
        return check_args($S, \@a);
    }
    my ($has_c, $has_s) = (0, 0);
    while (@a && !$a[0]{undet}) {
        my $l = $a[0]{lit};
        if ($l eq '--' || $l eq '-') { shift @a; last }
        if ($l =~ /\A--(?:rcfile|init-file)\z/) { splice @a, 0, 2; next }
        if ($l =~ /\A--/) { shift @a; next }
        if ($l =~ /\A[-+][A-Za-z]+\z/) {
            $has_c = 1 if $l =~ /\A-[A-Za-z]*c/;
            $has_s = 1 if $l =~ /\A-[A-Za-z]*s/;
            shift @a;
            # まとめて書いたオプションの o と O は、1つずつ後ろの語を値に取る(-eo pipefail など)
            my $n = () = $l =~ /[oO]/g;
            splice @a, 0, $n;
            next;
        }
        last;
    }
    if ($has_c) {
        my $code = shift @a;
        eval_text(_clone_state($S), 'bash', $code->{lit}) if $code;
        return check_args($S, \@a);
    }
    if (@a && !$has_s) {
        my $script = shift @a;
        return if is_gate_work($S, $script);
        return check_args($S, \@a);
    }
    eval_text(_clone_state($S), 'bash', $body) if defined $body;
    check_args($S, \@a);
}

my %PWSH_VALUE_PARAMS = map { $_ => 1 } qw(ep executionpolicy wd workingdirectory of outputformat if inputformat
    config configurationname settingsfile windowstyle w psconsolefile version v custompipename);

# pwsh と powershell: -Command の文と、引数の残りを PowerShell のコマンドとして読む
sub run_pwsh {
    my ($S, $args) = @_;
    my @a = @$args;
    my $T = _clone_state($S);
    while (@a) {
        my $l = $a[0]{undet} ? '' : lc $a[0]{lit};
        last unless $l =~ m{\A[-/]([a-z]+)\z};
        my $p = $1;
        shift @a;
        last if $p eq 'c' || $p eq 'command';
        if ($p eq 'f' || $p eq 'file') {
            my $script = shift @a;
            return check_args($T, \@a);
        }
        # -WorkingDirectory(-wd): 動かす文の場所を変える
        if ($p eq 'wd' || (length($p) >= 2 && index('workingdirectory', $p) == 0)) {
            my $d = shift @a;
            $T->{cwd} = (!$d || $d->{undet}) ? undef
                      : _is_abs(_slashes($d->{lit})) ? norm_path($d->{lit})
                      : defined $T->{cwd} ? norm_path($d->{lit}, $T->{cwd}) : undef;
            next;
        }
        if ($p eq 'e' || $p eq 'ec' || $p eq 'encodedcommand' || $PWSH_VALUE_PARAMS{$p}) { shift @a; next }
    }
    eval_text($T, 'ps', join(' ', map { $_->{lit} } @a));
}

# perl: -e -E -i -p -n があれば、引数とヒアドキュメントの本文のパスらしい部分をすべて見る。
# 無ければ、動かすファイルのパスは見ず、残りの引数を一般の決まりで見る
sub run_perl {
    my ($S, $args, $body) = @_;
    my @a = @$args;
    my $code = 0;
    while (@a) {
        my $l = $a[0]{lit};
        if ($l eq '--') { shift @a; last }
        last if $l eq '-' || $l !~ /\A-(.+)\z/s;
        my $cl = $1;
        shift @a;
        while (length $cl) {
            my $ch = substr($cl, 0, 1, '');
            if ($ch eq 'e' || $ch eq 'E') { $code = 1; shift @a if $cl eq ''; $cl = '' }
            elsif ($ch eq 'i')            { $code = 1; $cl = '' }
            elsif ($ch eq 'p' || $ch eq 'n') { $code = 1 }
            elsif ($ch =~ /[MmI]/)        { shift @a if $cl eq ''; $cl = '' }
            # -l と -0 は、すぐあとの数字だけを取り、残りを別のスイッチとして読む
            elsif ($ch eq 'l')            { $cl =~ s/\A[0-7]*// }
            elsif ($ch eq '0')            { $cl =~ s/\A(?:x[0-9A-Fa-f]*|[0-7]*)// }
            # -a は -n を含み、-F は -a と -n を含む
            elsif ($ch eq 'a')            { $code = 1 }
            elsif ($ch eq 'F')            { $code = 1; $cl = '' }
            elsif ($ch =~ /[-xdDCV]/)     { $cl = '' }
        }
    }
    return token_scan($S, (map { $_->{lit} } @$args), $body) if $code;
    if (@a && $a[0]{lit} ne '-') {
        shift @a;
        return check_args($S, \@a);
    }
    token_scan($S, $body);
    check_args($S, \@a);
}

# cp install ln rsync mv と、PowerShell の Copy-Item と Move-Item。
# 元と分かる引数のほかは、すべて書き先として見る。元と分かるのは、書き先を -t などで決めたときの - で始まらない引数と、
# 決めていないときの最後のほかの - で始まらない引数と、PowerShell の -Path と -LiteralPath の値だけにする。
# 値を取らないと分かっていないオプションのあとの語は、値として書き先と同じに見る。
# 書き先がフォルダなら、フォルダの下の元と同じ名前のパスも見る(cp --parents と rsync -R は、元のパスをそのまま続けたパスも見る)。
# mv と Move-Item は、元も見る
my %PS_COPY_SWITCHES = map { $_ => 1 } qw(recurse force container passthru whatif confirm usetransaction verbose debug);

sub copy_like {
    my ($S, $name, $args) = @_;
    my $ps = $S->{mode} eq 'ps';
    my $flags = $COPY_SHORT_FLAGS{$name} // '';
    my (@pos, @vals, @srcs, @targets);
    my ($explicit, $all_tgt, $parents) = (0, 0, 0);
    my @a = @$args;
    while (@a) {
        my $w = shift @a;
        my $l = $w->{lit};
        if ($ps) {
            unless ($l =~ /\A-([A-Za-z][A-Za-z0-9]*)(:(.*))?\z/s) { push @pos, $w; next }
            my ($p, $has_v, $v) = (lc $1, defined $2, $3);
            my $vw = $has_v ? _word_from($w, $v) : undef;
            if (index('destination', $p) == 0) {
                $explicit = 1;
                push @targets, $has_v ? $vw : @a ? shift @a : ();
                next;
            }
            if ($p eq 'lp' || $p eq 'pspath' || (length($p) >= 3 && index('path', $p) == 0)
                || (length($p) >= 2 && index('literalpath', $p) == 0)) {
                push @srcs, $has_v ? $vw : @a ? shift @a : ();
                next;
            }
            if (grep { index($_, $p) == 0 } keys %PS_COPY_SWITCHES) {
                push @vals, $vw if $has_v;
                next;
            }
            push @vals, $has_v ? $vw : @a ? shift @a : ();
            next;
        }
        if ($w->{undet}) { push @pos, $w; next }
        if ($l eq '--') { push @pos, @a; last }
        if ($l =~ /\A--([^=]+)(=(.*))?\z/s) {
            my ($n, $has_v, $v) = ($1, defined $2, $3);
            if ($name ne 'rsync' && index('target-directory', $n) == 0) {
                $explicit = 1;
                push @targets, $has_v ? _word_from($w, $v) : @a ? shift @a : ();
                next;
            }
            $parents = 1 if ($name eq 'cp' && index('parents', $n) == 0) || ($name eq 'rsync' && index('relative', $n) == 0);
            if ($name eq 'rsync' && $RSYNC_NON_PATH_VALUES{$n}) { shift @a unless $has_v; next }
            if ($has_v) { push @vals, _word_from($w, $v); next }
            next if $COPY_LONG_FLAGS{$n};
            push @vals, shift @a if @a;
            next;
        }
        if ($l =~ /\A-(.+)\z/s) {
            my $cl = $1;
            check_opt_values($S, $w);
            while (length $cl) {
                my $ch = substr($cl, 0, 1, '');
                if ($ch eq 't' && $name ne 'rsync') {
                    $explicit = 1;
                    push @targets, $cl ne '' ? _word_from($w, $cl) : @a ? shift @a : ();
                    last;
                }
                $all_tgt = 1 if $ch eq 'd' && $name eq 'install';
                $parents = 1 if $ch eq 'R' && $name eq 'rsync';
                next if index($flags, $ch) >= 0;
                push @vals, shift @a if $cl eq '' && @a;
                last;
            }
            next;
        }
        push @pos, $w;
    }
    # オプションかもしれない決まらない語(Bash の $x と、PowerShell の @x)があれば、どれが書き先か分からないため、
    # - で始まらない引数をすべて書き先として見る。PowerShell の $x の値は、オプションにならない
    my $unsure = grep { $_->{undet} && (!$ps || $_->{raw} =~ /\A\@/) } @pos;
    if    ($all_tgt || $unsure) { push @targets, @pos }
    elsif ($explicit) { push @srcs, @pos }
    elsif (($name eq 'ln' || $ps) && @pos + @srcs == 1) {
        # 書き先を書かない ln と Copy-Item は、今の場所に同じ名前で作る
        push @srcs, @pos;
        push @targets, _word_from(_new_word(), '.');
    }
    elsif (@pos) { push @targets, pop @pos; push @srcs, @pos }
    check_word($S, $_) for @vals, @targets;
    for my $target (grep { !$_->{undet} } @targets) {
        for my $tl (expand_word($S, $target)) {
            my $abs = norm_path($tl, $S->{cwd});
            next unless $tl =~ m{[/\\]\z} || $tl eq '.' || (defined $abs && -d $abs);
            (my $t = $tl) =~ s{(?<=.)[/\\]+\z}{};
            for my $src (grep { !$_->{undet} } @srcs) {
                for my $sl (expand_word($S, $src)) {
                    check_path($S, "$t/$sl") if $parents && !_is_abs(_slashes($sl));
                    (my $b = $sl) =~ s{[/\\]+\z}{};
                    $b =~ s{\A.*[/\\]}{};
                    next if $b eq '' || $b eq '.' || $b eq '..';
                    check_path($S, "$t/$b");
                }
            }
        }
    }
    if ($MOVE_NAMES{$name}) { check_word($S, $_) for @srcs }
}

# ---------------------------------------------------------------------
# git の決まり
#
# git のコマンドは、読むだけのコマンドの一覧の決まりを当てはめず、ここの決まりだけで止めるか通すかを決める。
# git_judge は、コマンドを次のどれかに分ける
#   {pass => 1}                          作業ツリーの保護のパスを変えない
#   {deny => 理由}                       決まった形で止める
#   {restore => 1, approved => 0|1, ...} 行き先のコミットの保護のパスの組を、場所の点検の候補と比べた
#   {fetch => 1}                         refspec の書き先が守る ref でない fetch

# 空の木。--orphan の行き先は、保護のパスが無い組になる
my $GIT_EMPTY = 'empty';

# git の前に付く、値を取らない広域のオプション
my %GIT_GLOBAL_FLAGS = map { $_ => 1 } qw(--no-pager -p --paginate -P --no-replace-objects --literal-pathspecs
    --glob-pathspecs --noglob-pathspecs --no-optional-locks --no-lazy-fetch --no-advice --bare);
# git の前に付く、値を取る広域のオプション(-C は場所を変えるので別に扱う)
my %GIT_GLOBAL_VALUES = map { $_ => 1 } qw(--namespace --super-prefix --attr-source);
# 広域のオプションのうち、表示とロックだけを変えるもの。ほかは git の見る中身か作業ツリーを変えうる
my %GIT_GLOBAL_SAFE = map { $_ => 1 } qw(--no-pager -p --paginate -P --no-optional-locks --no-advice);

# -c と --config-env で付けてよい設定の名前(表示だけを変えるもの)
my $GIT_SAFE_CONFIG = qr/\A(?:color\.[\w.-]+|core\.quotepath|advice\.[\w-]+|column\.[\w-]+|i18n\.[\w-]+|user\.(?:name|email)|log\.[\w-]+|status\.[\w-]+|init\.defaultbranch|merge\.conflictstyle|diff\.(?:renames|algorithm|noprefix|mnemonicprefix|relative|context|interhunkcontext|indentheuristic|statgraphwidth|colormoved|colormovedws|dirstat|suppressblankempty))\z/i;

# 作業ツリーを変えない git のサブコマンド。diff log show の --output の書き先は書き換えの点検で見る
my %GIT_PASS = map { $_ => 1 } qw(status diff log show rev-parse ls-files merge-base add commit);
# 行き先を見込んで判定する git のサブコマンド。環境変数と広域のオプションで見込みが外れるので、git_judge で別に見る
my %GIT_PREDICTED = map { $_ => 1 } qw(switch checkout restore reset stash merge fetch push pull update-index);
# 行き先を見込む git を、同じコマンドのほかの部分のために見込めないときの理由
my $GIT_UNSURE_WHY = 'コマンドの中に、環境変数を変えうるコマンドか形、または場所か git の状態を変えうるコマンドか形'
    . '(NAME=値、export、変数や置き換えを含む字句、読むだけでないコマンド、関数やループ、|| と &、今は無いフォルダへの cd、別の git など)'
    . 'があるので、見張りのプログラムが git の結果を見込めません。git のコマンドを、ほかのコマンドと分けて1つのコマンドとして打ってください。';

my $GIT_RECOVERY = <<'TEXT';
会話の設定とフックを承認された中身にするには、git fetch origin を打ってから git merge origin/main を打ちます。
古いブランチは、先にほかの場所で main を取り込んでから取り出します。
TEXT

sub git_message {
    my ($cmd, $why) = @_;
    return "見張りのプログラムが git のコマンドを止めました。コマンド: $cmd\n理由: $why\n$GIT_RECOVERY";
}

# git の引数を、場所を変える -C と、広域のオプションと、サブコマンドとその引数に分ける。
# 返す値: {dirs => [-C の字句], sub => 名前, args => [字句]}。決まらないときは {unknown => 理由}
sub parse_git {
    my ($args) = @_;
    my @a = @$args;
    my @dirs;
    my @risky;
    while (@a) {
        my $w = $a[0];
        return { unknown => 'git の広域のオプションが変数で決まりません。' } if $w->{undet};
        my $l = $w->{lit};
        last unless $l =~ /\A-/;
        shift @a;
        if ($l eq '-C') {
            return { unknown => 'git -C の値がありません。' } unless @a;
            push @dirs, shift @a;
            next;
        }
        if ($l =~ /\A-C(.+)\z/s) { push @dirs, _word_from($w, $1); next }
        # -c と --config-env の設定は、動きを変えないと分かっている名前のほかは止める
        if ($l eq '-c' || $l eq '--config-env' || $l =~ /\A--config-env=/) {
            my $v = $l =~ /=/ ? _word_from($w, substr($l, 13)) : shift @a;
            return { unknown => "git $l の値がありません。" } unless $v;
            return { unknown => "git $l の値が変数で決まりません。" } if $v->{undet};
            (my $key = $v->{lit}) =~ s/=.*\z//s;
            return { unknown => "git $l $key は、git の動きを変えるので、見張りのプログラムが結果を見込めません。" }
                unless $key =~ $GIT_SAFE_CONFIG;
            next;
        }
        # --git-dir と --work-tree は、見張りのプログラムが見る場所とは別の場所を git に使わせる。
        # --exec-path=<フォルダ> は、git が動かすほかのプログラムを、そのフォルダから探させる
        if ($l =~ /\A(--git-dir|--work-tree|--exec-path=)/) {
            return { unknown => "git $1 の付いた呼び出しは、見張りのプログラムが結果を見込めません。" };
        }
        # --exec-path だけ、--version、--help は、表示して終わる
        return { pass => 1 } if $l =~ /\A(?:--exec-path|--version|-v|--help|-h|--html-path|--man-path|--info-path)\z/;
        push @risky, $l unless $GIT_GLOBAL_SAFE{$l};
        next if $GIT_GLOBAL_FLAGS{$l};
        if ($GIT_GLOBAL_VALUES{$l}) { shift @a; next }
        next if $l =~ /\A--[^=]+=/ && $GIT_GLOBAL_VALUES{ ($l =~ /\A([^=]+)=/)[0] };
        return { unknown => "知らない git の広域のオプション $l があります。" };
    }
    return { pass => 1 } unless @a;
    my $sub = shift @a;
    return { unknown => 'git のサブコマンドが変数で決まりません。' } if $sub->{undet};
    return { dirs => \@dirs, sub => $sub->{lit}, args => \@a, risky => \@risky };
}

# git のコマンドが動くフォルダ。決まらないときは undef
sub git_dir_of {
    my ($S, $dirs) = @_;
    my $cwd = $S->{cwd};
    for my $w (@$dirs) {
        return undef if !defined $cwd || $w->{undet};
        my $l = $w->{lit};
        next if $l eq '';
        $cwd = _is_abs(_slashes($l)) ? norm_path($l) : norm_path($l, $cwd);
    }
    return $cwd;
}

# 場所の点検と同じ基準。会話の場所なら場所の点検の基準、ほかの worktree なら、移るときと同じく
# 今の cwd の場所の基準と、その worktree の基準の新しいほう
sub git_place_base {
    my ($ctx, $wt) = @_;
    return $ctx->{place_result}{$wt}{base} if $ctx->{place_result}{$wt};
    my $from = defined $ctx->{cwd_place} && $ctx->{place_result}{ $ctx->{cwd_place} }
        ? $ctx->{place_result}{ $ctx->{cwd_place} }{base} : undef;
    return newer($ctx, $from, own_base($ctx, $wt));
}

# 比べる相手の候補: 基準のコミットから origin/main までの保護のパスに触れたコミットと、基準のコミット
sub place_candidates {
    my ($ctx, $dir, $base) = @_;
    my ($ok, $log) = git_out('-C', $dir, 'log', '--format=%H', "$base..$ORIGIN_MAIN", '--', protected_paths($ctx));
    die "git log が失敗した: $dir\n" unless $ok;
    return ((grep { $_ ne '' } split /\r?\n/, $log), $base);
}

# 保護のパスに当たる、場所の最上位からの相対のパスか
sub is_protected_rel {
    my ($ctx, $rel) = @_;
    $rel = list_path($rel);
    for my $e (@{ $ctx->{list}{protected} }) {
        my $p = list_path($e->{path});
        if ($p =~ s{/+\z}{}) {
            return 1 if $rel eq $p || index($rel, "$p/") == 0;
        } elsif ($rel eq $p) {
            return 1;
        }
    }
    return 0;
}

# コミットか木の、保護のパスのファイルを {パス => blob} で返す
sub tree_blobs {
    my ($ctx, $dir, $tree) = @_;
    return {} if $tree eq $GIT_EMPTY;
    my ($ok, $out) = git_out('-C', $dir, 'ls-tree', '-r', '-z', '--full-tree', $tree, '--', protected_paths($ctx));
    die "git ls-tree が失敗した: $tree\n" unless $ok;
    my %m;
    for my $rec (grep { $_ ne '' } split /\0/, $out) {
        $m{$2} = $1 if $rec =~ /\A\S+ blob (\S+)\t(.*)\z/s;
    }
    return \%m;
}

# 索引の、保護のパスのファイルを {パス => blob} で返す
sub index_blobs {
    my ($ctx, $dir) = @_;
    my ($ok, $out) = git_out('-C', $dir, 'ls-files', '-s', '-z', '--', protected_paths($ctx));
    die "git ls-files が失敗した: $dir\n" unless $ok;
    my %m;
    for my $rec (grep { $_ ne '' } split /\0/, $out) {
        $m{$2} = $1 if $rec =~ /\A\S+ (\S+) \d+\t(.*)\z/s;
    }
    return \%m;
}

# 作業ツリーの、保護のパスのファイル(git で追われていないものも含む)を {パス => blob} で返す
sub worktree_blobs {
    my ($ctx, $dir) = @_;
    my @files;
    for my $mode ([], ['--others']) {
        my ($ok, $out) = git_out('-C', $dir, 'ls-files', '-z', @$mode, '--', protected_paths($ctx));
        die "git ls-files が失敗した: $dir\n" unless $ok;
        push @files, grep { $_ ne '' && -f "$dir/$_" } split /\0/, $out;
    }
    my %seen;
    @files = grep { !$seen{$_}++ } @files;
    return {} unless @files;
    my ($ok, $out) = git_out('-C', $dir, 'hash-object', '--', @files);
    die "git hash-object が失敗した: $dir\n" unless $ok;
    my @ids = split /\r?\n/, $out;
    die "git hash-object の出力の数が合わない: $dir\n" unless @ids == @files;
    my %m;
    @m{@files} = @ids;
    return \%m;
}

sub _same_blobs {
    my ($x, $y) = @_;
    return 0 unless keys %$x == keys %$y;
    for my $k (keys %$x) {
        return 0 unless defined $y->{$k} && $y->{$k} eq $x->{$k};
    }
    return 1;
}

# 見込んだ保護のパスの組($blobs)か、コミットか木($tree)の組が、候補のどれかと同じか
sub matches_candidate {
    my ($ctx, $dir, $base, %o) = @_;
    my @paths = protected_paths($ctx);
    for my $c (place_candidates($ctx, $dir, $base)) {
        if (defined $o{blobs}) {
            return 1 if _same_blobs($o{blobs}, tree_blobs($ctx, $dir, $c));
            next;
        }
        if ($o{tree} eq $GIT_EMPTY) {
            return 1 unless %{ tree_blobs($ctx, $dir, $c) };
            next;
        }
        my (undef, undef, $code) = git_out('-C', $dir, 'diff', '--quiet', $o{tree}, $c, '--', @paths);
        return 1 if $code == 0;
        die "git diff が失敗した: $dir\n" unless $code == 1;
    }
    return 0;
}

# 名前をコミットにする。決まらないときは undef
sub git_commit_of {
    my ($dir, $rev) = @_;
    my ($ok, $out) = git_out('-C', $dir, 'rev-parse', '--verify', '--quiet', '--end-of-options', "$rev^{commit}");
    $out =~ s/\s+\z//;
    return $ok && $out ne '' ? $out : undef;
}

# switch と checkout のブランチの名前をコミットにする。手元のブランチ、(detach なら)ほかの名前、
# origin の同じ名前のブランチ(git の --guess と同じ)の順に探す
sub git_branch_commit {
    my ($dir, $name, $detach, $guess) = @_;
    $name = '@{-1}' if $name eq '-';
    my $c = git_commit_of($dir, "refs/heads/$name");
    $c //= git_commit_of($dir, $name) if $detach || $name =~ /\A@/;
    return $c if defined $c;
    return undef unless $guess;
    my ($ok, $out) = git_out('-C', $dir, 'for-each-ref', '--format=%(objectname)', "refs/remotes/*/$name");
    my @ids = grep { $_ ne '' } split /\r?\n/, $out;
    return $ok && @ids == 1 ? $ids[0] : undef;
}

# パスの指定が、見込みを立てられる形(グロブや pathspec の魔法の無い形)か
sub _plain_pathspec { return $_[0] ne '' && $_[0] !~ /[*?\[]/ && $_[0] !~ /\A:/ }

# パスを指定して取り出すコマンドの、取り出したあとの保護のパスの組を見込む。
# $src: コミット、または undef(索引から取り出す)。$no_overlay: 取り出し元に無いファイルを消すか
sub predict_paths {
    my ($ctx, $wtdir, $cwd, $src, $paths, $no_overlay) = @_;
    my %from;
    if (defined $src) {
        my ($ok, $out) = git_out('-C', $cwd, 'ls-tree', '-r', '-z', '--full-name', $src, '--', @$paths);
        die "git ls-tree が失敗した: $src\n" unless $ok;
        for my $rec (grep { $_ ne '' } split /\0/, $out) {
            $from{$2} = $1 if $rec =~ /\A\S+ blob (\S+)\t(.*)\z/s;
        }
    } else {
        my ($ok, $out) = git_out('-C', $cwd, 'ls-files', '-s', '-z', '--full-name', '--', @$paths);
        die "git ls-files が失敗した: $cwd\n" unless $ok;
        for my $rec (grep { $_ ne '' } split /\0/, $out) {
            $from{$2} = $1 if $rec =~ /\A\S+ (\S+) \d+\t(.*)\z/s;
        }
    }
    my %over = map { $_ => $from{$_} } grep { is_protected_rel($ctx, $_) } keys %from;
    if ($no_overlay) {
        my ($ok, $out) = git_out('-C', $cwd, 'ls-files', '-z', '--full-name', '--', @$paths);
        die "git ls-files が失敗した: $cwd\n" unless $ok;
        for my $f (grep { $_ ne '' } split /\0/, $out) {
            $over{$f} = undef if !exists $from{$f} && is_protected_rel($ctx, $f);
        }
    }
    return undef unless %over;
    my %now = %{ worktree_blobs($ctx, $wtdir) };
    for my $f (keys %over) {
        if (defined $over{$f}) { $now{$f} = $over{$f} } else { delete $now{$f} }
    }
    return \%now;
}

# 字句の一覧を文字にする。変数で決まらない字句があれば undef
sub _lits {
    my ($ws) = @_;
    return undef if grep { $_->{undet} } @$ws;
    return [ map { $_->{lit} } @$ws ];
}

sub _cannot { return { deny => "$_[0]ので、見張りのプログラムが結果を見込めません。" } }

# switch と checkout <ブランチかコミット> の行き先
sub _git_goto {
    my ($dir, $name, $create, $detach, $guess) = @_;
    my $c = defined $create ? git_commit_of($dir, defined $name ? $name : 'HEAD')
          : git_branch_commit($dir, $name, $detach, $guess);
    return defined $c ? { target => $c } : _cannot('行き先のコミットが決まらない');
}

my %SWITCH_FLAGS = map { $_ => 1 } qw(-d --detach -f --force --discard-changes -m --merge -q --quiet --progress
    --no-progress --guess --no-guess --ignore-other-worktrees --recurse-submodules --no-recurse-submodules
    -t --track --no-track);

sub git_switch {
    my ($dir, $a) = @_;
    my ($create, $orphan, $detach, $guess, $force, @pos) = (undef, 0, 0, 1, 0);
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { push @pos, @$a; last }
        if ($l =~ /\A(?:-[cC]|--create|--force-create)\z/) { $create = shift @$a; next }
        if ($l =~ /\A-[cC](.+)\z/s || $l =~ /\A--(?:create|force-create)=(.*)\z/s) { $create = $1; next }
        if ($l eq '--orphan' || $l =~ /\A--orphan=/) { shift @$a if $l eq '--orphan'; $orphan = 1; next }
        if ($l =~ /\A-[dfmqt]+\z/) { $detach = 1 if $l =~ /d/; $force = 1 if $l =~ /f/; next }
        if ($l =~ /\A--(?:conflict|track)=/) { next }
        if ($SWITCH_FLAGS{$l}) {
            $detach = 1 if $l eq '--detach';
            $force = 1 if $l eq '--force' || $l eq '--discard-changes';
            $guess = 0 if $l eq '--no-guess';
            next;
        }
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @pos, $l;
    }
    return { target => $GIT_EMPTY } if $orphan;
    # 行き先の無い switch -f --detach は、作業ツリーと index を HEAD の中身に戻す
    return _git_goto($dir, undef, 'stay', 0, 0) if $force && $detach && !@pos && !defined $create;
    return { pass => 1 } if !defined $create && !@pos;
    return _git_goto($dir, $pos[0], $create, $detach, $guess);
}

my %CHECKOUT_FLAGS = map { $_ => 1 } qw(-q --quiet -f --force -m --merge -d --detach --progress --no-progress
    --guess --no-guess --ignore-skip-worktree-bits --ignore-other-worktrees --recurse-submodules
    --no-recurse-submodules --overwrite-ignore --no-overwrite-ignore -t --track --no-track -l --pathspec-file-nul);

sub git_checkout {
    my ($dir, $a) = @_;
    my ($create, $detach, $guess, $no_overlay, $orphan, $dd, $cannot, $force) = (undef, 0, 1, 0, 0, 0, undef, 0);
    my (@pre, @post);
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { $dd = 1; @post = @$a; last }
        if ($l =~ /\A-[bB]\z/) { $create = shift @$a; next }
        if ($l =~ /\A-[bB](.+)\z/s) { $create = $1; next }
        if ($l eq '--orphan' || $l =~ /\A--orphan=/) { shift @$a if $l eq '--orphan'; $orphan = 1; next }
        if ($l =~ /\A-[qfmdlt]+\z/) { $detach = 1 if $l =~ /d/; $force = 1 if $l =~ /f/; next }
        if ($l eq '--no-overlay') { $no_overlay = 1; next }
        if ($l eq '--overlay') { $no_overlay = 0; next }
        if ($l =~ /\A--(?:conflict|track)=/) { next }
        if ($l =~ /\A(?:-p|--patch|--ours|--theirs|-2|-3|--pathspec-from-file(?:=.*)?)\z/s) { $cannot = $l; next }
        if ($CHECKOUT_FLAGS{$l}) {
            $detach = 1 if $l eq '--detach';
            $force = 1 if $l eq '--force';
            $guess = 0 if $l eq '--no-guess';
            next;
        }
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @pre, $l;
    }
    return _cannot("$cannot がある") if defined $cannot;
    # checkout --orphan は、始まりのコミット(無ければ HEAD)の中身を作業ツリーに出す。switch --orphan と違い、空にはしない
    if ($orphan) {
        return _cannot('checkout --orphan に -- か、2つ以上の引数がある') if $dd || @pre > 1;
        return _git_goto($dir, $pre[0], 'orphan', 0, 0);
    }
    return _git_goto($dir, $pre[0], $create, $detach, $guess) if defined $create;
    my ($src, @paths);
    # 行き先の無い checkout -f は、作業ツリーと index を HEAD の中身に戻す
    my $stay = $force ? _git_goto($dir, undef, 'stay', 0, 0) : { pass => 1 };
    if ($dd) {
        return _cannot('取り出し元のコミットが2つ以上ある') if @pre > 1;
        $src = $pre[0];
        @paths = @post;
        # checkout は、ブランチでないコミットを渡されると自分で HEAD を切り離すので、detach として探す
        return _git_goto($dir, $src, undef, 1, $guess) if !@paths && defined $src;
        return $stay unless @paths;
    } else {
        return $stay unless @pre;
        my $c = git_branch_commit($dir, $pre[0], 1, $guess);
        if (defined $c && @pre == 1) {
            return _cannot("$cannot がある") if defined $cannot;
            return { target => $c };
        }
        if (defined $c) { ($src, @paths) = @pre } else { @paths = @pre }
    }
    return _cannot("$cannot がある") if defined $cannot;
    return { paths => \@paths, src => $src, no_overlay => $no_overlay };
}

sub git_restore {
    my ($dir, $a) = @_;
    my ($src, $staged, $worktree, $no_overlay, $cannot, @paths) = (undef, 0, 0, 1, undef);
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { push @paths, @$a; last }
        if ($l eq '-s' || $l eq '--source') { $src = shift @$a; next }
        if ($l =~ /\A(?:-s|--source=)(.+)\z/s) { $src = $1; next }
        if ($l =~ /\A-[SWq]+\z/) { $staged = 1 if $l =~ /S/; $worktree = 1 if $l =~ /W/; next }
        if ($l eq '--staged') { $staged = 1; next }
        if ($l eq '--worktree') { $worktree = 1; next }
        if ($l eq '--overlay') { $no_overlay = 0; next }
        if ($l eq '--no-overlay') { $no_overlay = 1; next }
        if ($l =~ /\A(?:--quiet|--progress|--no-progress|--ignore-unmerged|--ignore-skip-worktree-bits|--recurse-submodules|--no-recurse-submodules|--pathspec-file-nul|--conflict=.*)\z/s) { next }
        if ($l =~ /\A(?:-p|--patch|--ours|--theirs|-m|--merge|-2|-3|--pathspec-from-file(?:=.*)?)\z/s) { $cannot = $l; next }
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @paths, $l;
    }
    $worktree = 1 unless $staged;
    return { pass => 1 } unless $worktree;
    return _cannot("$cannot がある") if defined $cannot;
    $src = 'HEAD' if !defined $src && $staged;
    return { paths => \@paths, src => $src, no_overlay => $no_overlay };
}

sub git_reset {
    my ($dir, $a) = @_;
    my ($hard, @pos) = (0);
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { last }
        if ($l =~ /\A--(?:hard|keep|merge)\z/) { $hard = 1; next }
        # git は長いオプションの縮めた書き方(--har など)も受け付けるので、知っている書き方のほかは止める
        next if $l =~ /\A(?:--soft|--mixed|-[qNp]+|--quiet|--no-quiet|--intent-to-add|--patch|--no-refresh|--refresh|--recurse-submodules(?:=.*)?|--no-recurse-submodules|--pathspec-file-nul|--pathspec-from-file=.*)\z/s;
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @pos, $l;
    }
    return { pass => 1 } unless $hard;
    my $c = git_commit_of($dir, @pos ? $pos[0] : 'HEAD');
    return defined $c ? { target => $c } : _cannot('行き先のコミットが決まらない');
}

sub git_stash {
    my ($dir, $a) = @_;
    my $sub = @$a && $a->[0] !~ /\A-/ ? shift @$a : 'push';
    return { pass => 1 } unless $sub eq 'push' || $sub eq 'save';
    my ($keep, $untracked, $cannot, @paths) = (0, 0, undef);
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { push @paths, @$a; last }
        if ($l eq '-m' || $l eq '--message') { shift @$a; next }
        if ($l =~ /\A(?:-m.+|--message=.*)\z/s) { next }
        if ($l eq '-k' || $l eq '--keep-index') { $keep = 1; next }
        if ($l eq '--no-keep-index') { $keep = 0; next }
        if ($l =~ /\A(?:-u|--include-untracked|-a|--all)\z/) { $untracked = 1; next }
        if ($l =~ /\A(?:-q|--quiet|--no-include-untracked|--pathspec-file-nul)\z/) { next }
        if ($l =~ /\A(?:-p|--patch|-S|--staged|--pathspec-from-file(?:=.*)?)\z/s) { $cannot = $l; next }
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @paths, $l;
    }
    return _cannot("$cannot がある") if defined $cannot;
    @paths = () if $sub eq 'save';
    return { paths => \@paths, src => 'HEAD', no_overlay => 1 } if @paths;
    return { target => 'HEAD', keep_index => $keep, untracked => $untracked };
}

my %MERGE_FLAGS = map { $_ => 1 } qw(--ff --no-ff --ff-only --commit --no-commit --squash --no-squash -e --edit
    --no-edit --stat -n --no-stat --log --no-log --signoff --no-signoff -q --quiet -v --verbose --progress
    --no-progress --autostash --no-autostash --allow-unrelated-histories --rerere-autoupdate
    --no-rerere-autoupdate --verify --no-verify --no-gpg-sign --overwrite-ignore --no-overwrite-ignore
    --verify-signatures --no-verify-signatures --summary --no-summary);

sub git_merge {
    my ($dir, $a, $ctx) = @_;
    my ($unrelated, @pos) = (0);
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { push @pos, @$a; last }
        return { pass => 1 } if $l eq '--continue' || $l eq '--quit';
        if ($l eq '--abort') { return { target => 'HEAD' } }
        if ($l =~ /\A(?:-m|-F|--file|--message|--into-name)\z/) { shift @$a; next }
        if ($l =~ /\A(?:-[mF].+|--(?:file|message|into-name|log|cleanup|gpg-sign)=.*|-S.*)\z/s) { next }
        if ($l =~ /\A(?:-s|-X|--strategy|--strategy-option)(?:=.*|.+)?\z/s) { return _cannot("$l がある") }
        if ($MERGE_FLAGS{$l} || $l eq '--gpg-sign') {
            $unrelated = 1 if $l eq '--allow-unrelated-histories';
            next;
        }
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @pos, $l;
    }
    return _cannot('取り込むコミットが2つ以上ある') if @pos > 1;
    my $c = git_commit_of($dir, @pos ? $pos[0] : '@{upstream}');
    return _cannot('取り込むコミットが決まらない') unless defined $c;
    my ($ok, $out, $code) = git_out('-C', $dir, 'merge-tree', '--write-tree', '--name-only', '--no-messages',
        ($unrelated ? '--allow-unrelated-histories' : ()), 'HEAD', $c);
    return _cannot('git merge-tree が取り込んだあとの木を作れない') unless $code == 0 || $code == 1;
    my ($tree, @conflicts) = grep { $_ ne '' } split /\r?\n/, $out;
    return _cannot('git merge-tree が取り込んだあとの木を作れない') unless defined $tree && $tree =~ /\A[0-9a-f]+\z/;
    for my $f (@conflicts) {
        return { deny => "取り込むと、保護のパス $f が衝突します。" } if is_protected_rel($ctx, $f);
    }
    return { target => $tree };
}

# fetch の refspec の書き先が、守る ref(refs/remotes/origin/ と refs/heads/)か
sub _fetch_dst_guarded {
    my ($spec) = @_;
    $spec =~ s/\A\+//;
    return 0 unless $spec =~ /:(.*)\z/s;
    my $dst = $1;
    return 0 if $dst eq '';
    # Windows と macOS では、ref のファイルの名前の大文字と小文字が同じに扱われる
    $dst = lc $dst if folds_case();
    $dst =~ s{/+}{/}g;
    return 1 if $dst !~ m{\Arefs/};
    # 書き先に * があると、取ってくる ref の名前で書き先が決まる。* より前の部分が守る ref の前の部分と
    # 重なるなら(refs/ refs/remotes/ refs/remotes/o なども)、守る ref に書けるので止める
    if ($dst =~ /\A([^*]*)\*/) {
        my $pre = $1;
        for my $g ('refs/heads/', 'refs/remotes/origin/') {
            return 1 if index($g, $pre) == 0 || index($pre, $g) == 0;
        }
        return 0;
    }
    return $dst =~ m{\Arefs/(?:heads|remotes/origin)(?:/|\z)} ? 1 : 0;
}

my %FETCH_VALUES = map { $_ => 1 } qw(--depth --deepen --shallow-since --shallow-exclude -j --jobs
    --negotiation-tip -o --server-option --filter --submodule-prefix --recurse-submodules-default);
my %FETCH_FLAGS = map { $_ => 1 } qw(--all --multiple --append --atomic --unshallow --update-shallow --negotiate-only
    --dry-run --porcelain --write-fetch-head --no-write-fetch-head --force --keep --auto-maintenance
    --no-auto-maintenance --auto-gc --no-auto-gc --write-commit-graph --no-write-commit-graph --prefetch --prune
    --no-prune --prune-tags --no-tags --tags --refetch --recurse-submodules --no-recurse-submodules --set-upstream
    --quiet --verbose --progress --no-progress --show-forced-updates --no-show-forced-updates --ipv4 --ipv6
    --update-head-ok);

sub git_fetch {
    my ($a) = @_;
    my ($multiple, @pos) = (0);
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { push @pos, @$a; last }
        if ($l eq '--upload-pack' || $l =~ /\A--upload-pack=/) {
            return { deny => 'git fetch --upload-pack は、別のコマンドを動かします。' };
        }
        if ($l eq '--refmap' || $l =~ /\A--refmap=/) {
            my $v = $l eq '--refmap' ? (shift(@$a) // '') : substr($l, 9);
            return { deny => "refspec $v の書き先が、refs/remotes/origin/ か refs/heads/ の ref です。" }
                if _fetch_dst_guarded($v);
            next;
        }
        if ($FETCH_VALUES{$l}) { shift @$a; next }
        $multiple = 1 if $l eq '--multiple' || $l eq '--all';
        # git は長いオプションの縮めた書き方(--upl --refm など)も受け付けるので、知っている書き方のほかは止める
        next if $FETCH_FLAGS{$l} || $l =~ /\A(?:-[aAfkmnpPqtuv46]+|-[jo].+|--(?:depth|deepen|shallow-since|shallow-exclude|jobs|negotiation-tip|server-option|filter|submodule-prefix|recurse-submodules-default|recurse-submodules)=.*)\z/s;
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @pos, $l;
    }
    shift @pos unless $multiple;
    for my $spec (grep { defined } @pos) {
        return { deny => "refspec $spec の書き先が、refs/remotes/origin/ か refs/heads/ の ref です。" }
            if !$multiple && _fetch_dst_guarded($spec);
    }
    return { fetch => 1 };
}

my %PUSH_FLAGS = map { $_ => 1 } qw(--all --branches --mirror --tags --follow-tags --no-follow-tags --atomic --no-atomic
    --dry-run --porcelain --delete --force --no-force-with-lease --force-with-lease --force-if-includes
    --no-force-if-includes --set-upstream --quiet --verbose --progress --no-progress --prune --no-verify --verify
    --signed --no-signed --no-recurse-submodules --thin --no-thin --ipv4 --ipv6);

# push: 書き先は、登録された送り先(origin など)だけにする。パスの送り先(. など)は、この clone の
# refs/remotes/origin/main を書けるので止める。--receive-pack と --exec は、別のコマンドを動かすので止める
sub git_push {
    my ($dir, $a) = @_;
    my @pos;
    while (@$a) {
        my $l = shift @$a;
        if ($l eq '--') { push @pos, @$a; last }
        if ($l eq '-o' || $l eq '--push-option') { shift @$a; next }
        if ($l eq '--repo') { unshift @pos, shift(@$a) // ''; next }
        if ($l =~ /\A--repo=(.*)\z/s) { unshift @pos, $1; next }
        next if $PUSH_FLAGS{$l} || $l =~ /\A(?:-[ndfuqv46]+|-o.+|--push-option=.*|--force-with-lease=.*|--signed=.*|--recurse-submodules=.*)\z/s;
        return _cannot("知らないオプション $l がある") if $l =~ /\A-./;
        push @pos, $l;
    }
    return { pass => 1 } unless @pos;
    my $remote = $pos[0];
    return _cannot('git push が動く場所が決まらない') unless defined $dir;
    my ($ok, $out) = git_out('-C', $dir, 'remote');
    return _cannot('送り先の一覧が読めない') unless $ok;
    return { pass => 1 } if grep { $_ eq $remote } split /\r?\n/, $out;
    return { deny => "git push の送り先 $remote は、登録された送り先(origin など)ではありません。" };
}

# git のコマンドを判定する。$S は Bash と PowerShell の点検の状態
sub git_judge {
    my ($S, $args) = @_;
    my $ctx = $S->{ctx};
    my $g = parse_git($args);
    return { deny => $g->{unknown} } if $g->{unknown};
    return $g if $g->{pass};
    my $sub = $g->{sub};
    # 同じコマンドの git を種類ごとに数える。check_command が、行き先を見込む git とほかの git の組み合わせを見る。
    # 引数が origin だけの git fetch origin は、ref を origin の中身(承認の基準)にするだけなので、見込む git に数えない
    {
        my $lits = _lits($g->{args});
        my $plain_fetch = $sub eq 'fetch' && $lits && "@$lits" =~ /\A(?:(?:-q|--quiet|-p|--prune) )*origin\z/;
        my $ro = $sub =~ /\A(?:status|diff|log|show|rev-parse|ls-files|merge-base)\z/ || $plain_fetch
            || ($sub eq 'branch' && $lits && !grep { !/\A(?:-[alrvq]+|--list|--all|--remotes|--verbose)\z/ } @$lits);
        if ($GIT_PREDICTED{$sub} && !$plain_fetch) {
            $S->{res}{git_predicted}++;
            $S->{res}{predicted_cmd} //= join ' ', 'git', $sub, @{ $lits || [] };
            # 同じコマンドの git fetch origin が ref を動かしても、origin/main を取り込むだけなら結果は承認された中身になる
            $S->{res}{predicted_not_main}++
                unless $sub eq 'merge' && $lits && "@$lits" =~ m{\A(?:(?:--ff-only|--no-edit|-q|--quiet) )*origin/main\z};
        } elsif (!$ro) {
            $S->{res}{git_writes}++;
        }
        $S->{res}{plain_fetch}++ if $plain_fetch;
    }
    # 行き先を見込む git では、環境変数(GIT_DIR GIT_ICASE_PATHSPECS など)と、見る中身を変える広域のオプションが
    # 見込みを外させる。環境変数の名前は文字で組み立てられるので、名前では見ず、環境変数を変えうるコマンドや形が
    # あったか(eval_cmd が付ける state_unsure)で見る。ここでは git より前のものを見て、後ろのものは check_command が見る
    if ($GIT_PREDICTED{$sub}) {
        return { deny => $GIT_UNSURE_WHY } if $S->{res}{state_unsure};
        return _cannot("git の広域のオプション $g->{risky}[0] が、git の見る中身か作業ツリーを変える")
            if @{ $g->{risky} };
    }
    my $a = _lits($g->{args});
    my $dir = git_dir_of($S, $g->{dirs});

    if ($GIT_PASS{$sub}) {
        # diff log show の --output の書き先を見る
        if (($sub eq 'diff' || $sub eq 'log' || $sub eq 'show') && defined $dir) {
            my $T = { %$S, cwd => $dir };
            my @w = @{ $g->{args} };
            while (@w) {
                my $w = shift @w;
                last if !$w->{undet} && $w->{lit} eq '--';
                if (!$w->{undet} && $w->{lit} eq '--output') { check_word($T, shift @w); next }
                check_word($T, _word_from($w, $1)) if $w->{lit} =~ /\A--output=(.*)\z/s;
            }
            return { deny => undef, msg => $T->{res}{msg} } if defined $T->{res}{msg};
        }
        return { pass => 1 };
    }
    return { pass => 1 } if $sub eq 'branch' && !grep { !/\A(?:-[alrvq]+|--list|--all|--remotes|--verbose|--color(?:=.*)?|--no-color|--column(?:=.*)?|--sort=.*|--contains|--merged|--no-merged|--points-at|--format=.*)\z/s } @{ $a || [] };
    return { pass => 1 } if $sub eq 'worktree' && $a && @$a && $a->[0] =~ /\A(?:remove|prune|list)\z/;
    if ($sub eq 'pull') {
        return { deny => 'git pull は、取ってきた中身をそのまま取り込みます。git fetch origin と git merge origin/main に分けて打ってください。' };
    }
    if ($sub eq 'push') {
        return _cannot('git push の引数が変数で決まらない') unless $a;
        return git_push($dir, [@$a]);
    }
    if ($sub eq 'fetch') {
        return _cannot('git fetch の引数が変数で決まらない') unless $a;
        return git_fetch([@$a]);
    }
    if ($sub eq 'update-index') {
        return { deny => 'git update-index は、場所の点検が比べるファイルを、比べる対象から外せます。' };
    }
    my %rules = (switch => \&git_switch, checkout => \&git_checkout, restore => \&git_restore,
        reset => \&git_reset, stash => \&git_stash, merge => \&git_merge);
    my $rule = $rules{$sub};
    return { pass => 1 } unless $rule;
    return _cannot("git $sub の引数が変数で決まらない") unless $a;
    return _cannot("git $sub が動く場所が決まらない") unless defined $dir;
    my $wt = worktree_of($ctx, $dir);
    return { pass => 1 } if !defined $wt || is_outside_folder($ctx, $wt);
    my $wtdir = place_dir($ctx, $wt);
    my $gdir = $dir eq $wt ? $wtdir : $dir;
    my $r = $rule->($gdir, [@$a], $ctx);
    return $r if $r->{pass} || $r->{deny};
    my $base = git_place_base($ctx, $wt);
    my $ok;
    if ($r->{paths}) {
        return { pass => 1 } unless @{ $r->{paths} };
        return _cannot('パスの指定にグロブか pathspec の魔法がある') if grep { !_plain_pathspec($_) } @{ $r->{paths} };
        my $src;
        if (defined $r->{src}) {
            $src = git_commit_of($gdir, $r->{src});
            return _cannot('取り出し元のコミットが決まらない') unless defined $src;
        }
        my $blobs = predict_paths($ctx, $wtdir, $gdir, $src, $r->{paths}, $r->{no_overlay});
        return { pass => 1 } unless $blobs;
        $ok = matches_candidate($ctx, $wtdir, $base, blobs => $blobs);
    } else {
        my $t = $r->{target};
        if ($t eq 'HEAD') {
            $t = git_commit_of($wtdir, 'HEAD');
            return _cannot('HEAD のコミットが決まらない') unless defined $t;
        }
        if ($r->{keep_index}) {
            my $idx = index_blobs($ctx, $wtdir);
            $ok = matches_candidate($ctx, $wtdir, $base, blobs => $idx);
        } else {
            $ok = matches_candidate($ctx, $wtdir, $base, tree => $t);
        }
        if ($ok && exists $r->{untracked} && !$r->{untracked}) {
            my ($ook, $others) = git_out('-C', $wtdir, 'ls-files', '--others', '-z', '--', protected_paths($ctx));
            die "git ls-files が失敗した: $wt\n" unless $ook;
            $ok = 0 if $others ne '';
        }
    }
    return { restore => 1, approved => $ok ? 1 : 0 };
}

# 書き換えの点検の中の git のコマンド
sub git_cmd {
    my ($S, $words) = @_;
    my $j = git_judge($S, [ @$words[1 .. $#$words] ]);
    return if $j->{pass} || $j->{fetch} || ($j->{restore} && $j->{approved});
    return if defined $S->{res}{msg};
    my $cmd = join ' ', map { $_->{raw} ne '' ? $_->{raw} : $_->{lit} } @$words;
    if (defined $j->{msg}) { $S->{res}{msg} = $j->{msg}; return }
    my $why = $j->{restore}
        ? '行き先の会話の設定とフックが、承認された中身(origin/main に入った中身)と違います。'
        : $j->{deny};
    $S->{res}{msg} = git_message($cmd, $why);
}

# Bash と PowerShell のコマンドの書き換えの点検。止めるときは理由の文を、通すときは undef を返す
sub check_command {
    my ($ctx, $input) = @_;
    my $tool = $input->{tool_name};
    my $ti = ref $input->{tool_input} eq 'HASH' ? $input->{tool_input} : {};
    my $cmd = $ti->{command};
    die "$tool の入力に command が無い\n" unless defined $cmd && !ref $cmd;
    my $cwd = norm_path($input->{cwd});
    die "フックの入力の cwd を絶対のパスにできない\n" unless defined $cwd;
    my $mode = $tool eq 'PowerShell' ? 'ps' : 'bash';
    my $S = new_state($ctx, $mode, $cwd);
    eval_text($S, $mode, $cmd);
    my $r = $S->{res};
    # 関数とループと || などは、書いた順と動く順をずらす。行き先を見込む git があるときは、位置によらず、
    # 入力のどこかに見込みを外させるものがあれば止める。見込む git が2つ以上あるか、見込む git のほかに
    # 読むだけでない git があるときも、HEAD と index と設定が変わりうるので止める。git fetch origin は ref を動かすので、
    # 同じコマンドの見込む git が git merge origin/main のほかのときも止める
    if (!defined $r->{msg} && ($r->{git_predicted} || $r->{plain_fetch})) {
        my $writes = $r->{git_writes} || 0;
        my $bad = $r->{state_unsure}
            || ($r->{git_predicted} && $r->{git_predicted} + $writes > 1)
            || ($r->{plain_fetch} && ($writes || $r->{predicted_not_main}));
        $r->{msg} = git_message($r->{predicted_cmd} // 'git fetch origin', $GIT_UNSURE_WHY) if $bad;
    }
    return $r->{msg};
}

# 承認された中身の場所への cd だけのコマンドか。cd と pushd と popd(PowerShell は Set-Location なども)だけを
# 区切りでつないだコマンドで、移った先がどれも承認された中身の worktree のときだけ 1 を返す。
# | でつないだものと、括弧とリダイレクトと置き換えを含むものは通さない。移った先は、今の cwd の場所の基準と比べる
sub is_cd_to_approved {
    my ($ctx, $input) = @_;
    my $tool = $input->{tool_name};
    return 0 unless $tool eq 'Bash' || $tool eq 'PowerShell';
    my $ti  = ref $input->{tool_input} eq 'HASH' ? $input->{tool_input} : {};
    my $cmd = $ti->{command};
    return 0 unless defined $cmd && !ref $cmd;
    my $mode  = $tool eq 'PowerShell' ? 'ps' : 'bash';
    my $items = eval { parse_cmds(lex_text($cmd, $mode), $mode) } or return 0;
    my $S = new_state($ctx, $mode, norm_path($input->{cwd}));
    my $moves = 0;
    for my $it (@$items) {
        return 0 if @{ $it->{elems} } != 1;
        my $e = $it->{elems}[0];
        return 0 if $e->{group} || @{ $e->{redirs} };
        my @words = @{ $e->{words} };
        return 0 if grep { @{ $_->{subs} } } @words;
        my %tmp;
        if ($mode eq 'bash') {
            while (@words && $words[0]{raw} =~ /\A([A-Za-z_][A-Za-z0-9_]*)=/) {
                my $name = $1;
                my $w = shift @words;
                return 0 if $w->{undet};
                (my $v = $w->{lit}) =~ s/\A[^=]*=//;
                $tmp{$name} = $v;
            }
        }
        return 0 unless @words && !$words[0]{undet};
        my $name = _cmd_name($S, $words[0]);
        return 0 unless $CD_NAMES{$mode}{$name};
        apply_cd($S, $name, [ @words[1 .. $#words] ], \%tmp);
        my $cur = $S->{cwd};
        return 0 unless defined $cur;
        my $wt = worktree_of($ctx, $cur);
        return 0 unless defined $wt && evaluate_move($ctx, $wt)->{approved};
        $moves++;
    }
    return $moves ? 1 : 0;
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
    return 1 if is_git_restore($ctx, $input);
    return 0;
}

# 元に戻す git のコマンドか。cd と git のコマンドだけを区切りでつないだコマンドで、git のコマンドのどれもが、
# 結果が承認された中身になると見込める取り出し(switch checkout reset stash push merge restore)か、
# 守る ref を書かない fetch で、取り出しがちょうど1つのときだけ 1 を返す。
# | でつないだものと、|| と & の区切りと、括弧とリダイレクトと置き換えと、変数で決まらない字句を含むものは通さない。
# cd と git のほかのコマンドと、git の前の NAME=値 を通さないので、環境変数を変えうる形はここに来ない。
# 取り出しが2つ以上あるときと、今は無いフォルダへの cd は、git の状態と場所の見込みが外れるので通さない。
# fetch があるときは、取り出しが git merge origin/main のときだけ通す
sub is_git_restore {
    my ($ctx, $input) = @_;
    my $tool = $input->{tool_name};
    return 0 unless $tool eq 'Bash' || $tool eq 'PowerShell';
    my $ti  = ref $input->{tool_input} eq 'HASH' ? $input->{tool_input} : {};
    my $cmd = $ti->{command};
    return 0 unless defined $cmd && !ref $cmd;
    my $mode  = $tool eq 'PowerShell' ? 'ps' : 'bash';
    my $items = eval { parse_cmds(lex_text($cmd, $mode), $mode) } or return 0;
    my $S = new_state($ctx, $mode, norm_path($input->{cwd}));
    my ($restores, $fetches) = (0, 0);
    for my $it (@$items) {
        return 0 if @{ $it->{elems} } != 1 || $it->{sep} eq '||' || $it->{sep} eq '&';
        my $e = $it->{elems}[0];
        return 0 if $e->{group} || @{ $e->{redirs} };
        my @words = @{ $e->{words} };
        return 0 if !@words || grep { @{ $_->{subs} } || $_->{undet} } @words;
        my $name = _cmd_name($S, $words[0]);
        if ($CD_NAMES{$mode}{$name}) {
            apply_cd($S, $name, [ @words[1 .. $#words] ], {});
            return 0 unless defined $S->{cwd} && -d $S->{cwd};
            next;
        }
        return 0 unless $name eq 'git';
        my $j = eval { git_judge($S, [ @words[1 .. $#words] ]) } or return 0;
        if ($j->{restore} && $j->{approved}) { $restores++; next }
        if ($j->{fetch}) { $fetches++; next }
        return 0;
    }
    # fetch は ref を動かすので、同じコマンドに fetch があるときは、引数が origin だけの git fetch origin と
    # git merge origin/main の組だけを通す(git_judge が数えた predicted_not_main は、それ以外の fetch も数える)
    return 0 if $fetches && $S->{res}{predicted_not_main};
    return $restores == 1 ? 1 : 0;
}

my $PLACE_RECOVERY = <<'TEXT';
戻し方(どちらか):
  1. git fetch origin を打って手元の origin/main を新しくし、git merge origin/main を打って、会話の設定とフックを承認された中身にする
  2. 会話の設定とフックが承認された中身である場所に移る
止めている間も、読むだけのツールと、git fetch origin と、承認された中身の場所への cd だけのコマンドと、
結果が承認された中身になると見込める git のコマンド(git merge origin/main や git checkout -- <パス> など)は通る。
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
    return check_command($ctx, $input) if $tool eq 'Bash' || $tool eq 'PowerShell';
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
