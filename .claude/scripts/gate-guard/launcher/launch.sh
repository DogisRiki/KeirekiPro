#!/bin/bash
# =====================================================================
# 起動のプログラム(雛形)
#
# 呼び出し方: bash "<管理者の設定のフォルダ>/keirekipro-gate-guard/launch.sh" <PreToolUse|UserPromptSubmit|ConfigChange>
#   標準入力はフックの入力の JSON。管理者の設定 keirekipro-gate-guard.json のフックが動かす。
#   install-launcher.sh が、このファイルを各 PC の管理者の設定のフォルダに写す。
#
# 起動のプログラムは、止めるか通すかを自分で決めない。フックの入力が登録した clone に関わるときだけ、
# その clone の手元の refs/remotes/origin/main から見張りのプログラムを取り出して動かし、
# 見張りのプログラムの終了コードと出力をそのまま返す。
# ただし、見張りのプログラムを取り出せないときと、見張りのプログラムが異常に終わったときは止める。
#
# 登録した clone は、同じフォルダの clones.txt に書く。1行は、共通の git のフォルダと本体のフォルダを
# タブで区切った組である。
#
# テストは .claude/scripts/gate-guard/tests/test-launch.sh。
# 前提: bash 3.2 以上と perl(JSON::PP)と git
# =====================================================================
set -u
# Windows の Git Bash は、git に渡す「refs/remotes/origin/main:<パス>」の引数を、パスの並びとして書き換えてしまう。
# このプロジェクトの会話の設定が効かない会話からも呼ばれるので、ここで止める。見張りのプログラムが動かす git にも効く。
# ほかの OS では何も起きない
export MSYS2_ARG_CONV_EXCL="*"

EVENT="${1:-}"
CLONES="$(dirname "$0")/clones.txt"

# 登録した clone が無ければ、何も調べずに終わる
[ -s "$CLONES" ] || exit 0

case "$EVENT" in
    PreToolUse | UserPromptSubmit | ConfigChange) ;;
    *)
        printf '起動のプログラムが、知らないイベントで呼ばれたので止めました: %s\n' "$EVENT" >&2
        exit 2
        ;;
esac

RECOVERY='戻し方:
  1. git fetch origin を打って、手元の origin/main を新しくする
  2. それでも止まるときは、管理者の権限で bash .claude/scripts/gate-guard/install-launcher.sh install を打って、起動の部品を入れ直す'

FETCH_ONLY=0
SOURCE=''

# 止める。ただし、PreToolUse の git fetch origin だけのコマンドと、ConfigChange の local_settings の変化は通す。
# UserPromptSubmit は依頼を止めずに、理由を会話の文脈に足す
refuse() { # <理由>
    case "$EVENT" in
        PreToolUse) [ "$FETCH_ONLY" = 1 ] && exit 0 ;;
        ConfigChange) [ "$SOURCE" = local_settings ] && exit 0 ;;
        UserPromptSubmit)
            printf '%s\n%s\n' "$1" "$RECOVERY"
            exit 0
            ;;
    esac
    printf '%s\n%s\n' "$1" "$RECOVERY" >&2
    exit 2
}

TMP=$(mktemp -d) || refuse '起動のプログラムが一時的なフォルダを作れなかったので止めました。'
trap 'rm -rf "$TMP"' EXIT
cat >"$TMP/input.json"

# フックの入力を読み、見張りのプログラムを動かす clone を選ぶ。
# 出力の1行目は「git fetch origin だけか(0 か 1)」と ConfigChange の source をタブで区切った組、
# 2行目は READ_ONLY(読むだけのツールなので見張りを動かさない)か CHECK、3行目からは選んだ共通の git のフォルダ
IFS= read -r -d '' SELECT <<'PERL' || true
use strict;
use warnings;
use JSON::PP ();

my ($clones_file, $input_file) = @ARGV;

sub norm {
    my ($p) = @_;
    $p = lc $p;
    $p =~ tr{\\}{/};
    # 二重引用符の中の C:\\Users\\... や C:/a//b のように、続いた区切りも1つの区切りとして見る
    $p =~ s{/+}{/}g;
    $p =~ s{/+\z}{};
    return $p;
}

sub read_lines {
    my ($file) = @_;
    open my $fh, '<', $file or return;
    my @lines;
    while (my $l = <$fh>) {
        $l =~ s/\r?\n\z//;
        push @lines, $l if $l ne '';
    }
    close $fh;
    return @lines;
}

# 文字の値と鍵をすべて集める
sub strings {
    my ($v, $out) = @_;
    if (ref $v eq 'HASH') {
        for my $k (keys %$v) { push @$out, $k; strings($v->{$k}, $out) }
    } elsif (ref $v eq 'ARRAY') {
        strings($_, $out) for @$v;
    } elsif (defined $v && !ref $v) {
        push @$out, "$v";
    }
}

# git の共通のフォルダを、正規化した形で返す。求められなければ undef
sub common_dir {
    my ($dir) = @_;
    return undef unless defined $dir && $dir ne '' && -d $dir;
    open my $fh, '-|', 'git', '-C', $dir, 'rev-parse', '--path-format=absolute', '--git-common-dir' or return undef;
    my $out = do { local $/; <$fh> };
    close $fh or return undef;
    return undef unless defined $out && $out =~ /\S/;
    $out =~ s/\s+\z//;
    return norm($out);
}

my @clones;
for my $line (read_lines($clones_file)) {
    my ($common, $main) = split /\t/, $line, 2;
    next unless defined $common && $common ne '';
    push @clones, { common => $common, main => (defined $main ? $main : '') };
}

# JSON::PP が返す文字の値を、UTF-8 のバイトの値に直す。clones.txt と worktrees.txt と git の出力は
# バイトの値なので、そろえないと日本語などを含むパスが当たらない。見張りのプログラムの to_bytes と同じ処理
sub to_bytes {
    my ($v) = @_;
    if (ref $v eq 'HASH') { return { map { to_bytes($_) => to_bytes($v->{$_}) } keys %$v } }
    if (ref $v eq 'ARRAY') { return [ map { to_bytes($_) } @$v ] }
    return $v if ref $v || !defined $v;
    my $s = "$v";
    utf8::encode($s) if utf8::is_utf8($s);
    return $s;
}

my $raw = do { open my $fh, '<:raw', $input_file or die "input: $!\n"; local $/; <$fh> };
my $input = to_bytes(JSON::PP->new->utf8->decode($raw));
die "input is not an object\n" unless ref $input eq 'HASH';

my $tool = defined $input->{tool_name} && !ref $input->{tool_name} ? $input->{tool_name} : '';
my $cmd  = ref $input->{tool_input} eq 'HASH' ? $input->{tool_input}{command} : undef;
my $fetch_only = ($tool eq 'Bash' || $tool eq 'PowerShell') && defined $cmd && !ref $cmd
    && $cmd =~ /\A[ \t]*git[ \t]+fetch[ \t]+origin[ \t\r\n]*\z/ ? 1 : 0;
my $source = defined $input->{source} && !ref $input->{source} ? $input->{source} : '';
$source =~ tr/\t\r\n/   /;
print "$fetch_only\t$source\n";

# 読むだけのツールは、記録の一覧を持つ登録した clone のすべてが読むだけと書いているときだけ見張りを動かさない
if ($tool ne '') {
    my ($seen, $all) = (0, 1);
    for my $c (@clones) {
        my @tools = read_lines("$c->{common}/keirekipro-gate-guard/read-only-tools.txt");
        next unless @tools;
        $seen = 1;
        $all = 0 unless grep { $_ eq $tool } @tools;
    }
    if ($seen && $all) {
        print "READ_ONLY\n";
        exit 0;
    }
}
print "CHECK\n";

# 入力の文字を、区切りと大文字と小文字をそろえて1つにつなぐ
my @texts;
strings($input, \@texts);
my $text = join("\n", map { norm($_) } @texts);

my %cwd_common;
for my $d ($input->{cwd}, $ENV{CLAUDE_PROJECT_DIR}) {
    next if !defined $d || ref $d;
    my $c = common_dir($d);
    $cwd_common{$c} = 1 if defined $c;
}

my %done;
for my $c (@clones) {
    my $key = norm($c->{common});
    next if $done{$key};
    my $hit = $cwd_common{$key} ? 1 : 0;
    unless ($hit) {
        my @paths = ($c->{main}, read_lines("$c->{common}/keirekipro-gate-guard/worktrees.txt"));
        for my $p (@paths) {
            next unless defined $p && $p ne '';
            my $n = norm($p);
            next if $n eq '';
            my @forms = ($n);
            # Git Bash の /c/... の書き方も同じパスとして見る
            push @forms, "/$1$2" if $n =~ m{\A([a-z]):(/.*)\z};
            if (grep { index($text, $_) >= 0 } @forms) { $hit = 1; last }
        }
    }
    next unless $hit;
    $done{$key} = 1;
    print "$c->{common}\n";
}
PERL

if ! perl -e "$SELECT" "$CLONES" "$TMP/input.json" >"$TMP/select.txt" 2>"$TMP/select-err.txt"; then
    # 入力を読めないときは、登録したすべての clone で見張りを動かす。見張りのプログラムが入力を読めずに止める
    {
        printf '0\t\n'
        printf 'CHECK\n'
        while IFS="$(printf '\t')" read -r common _ || [ -n "$common" ]; do
            [ -n "$common" ] && printf '%s\n' "$common"
        done <"$CLONES"
    } >"$TMP/select.txt"
fi

{
    IFS="$(printf '\t')" read -r FETCH_ONLY SOURCE
    read -r MODE
    : >"$TMP/selected.txt"
    while IFS= read -r line; do
        printf '%s\n' "$line" >>"$TMP/selected.txt"
    done
} <"$TMP/select.txt"

[ "$MODE" = READ_ONLY ] && exit 0

# UserPromptSubmit で、見張りのプログラムの出力と止められなかった理由を、1つの JSON にまとめる。
# 引数は clone ごとの出力のファイル。出力が hookSpecificOutput.additionalContext を持つ JSON ならその文字を、
# そうでなければ出力の文字を、そのまま会話の文脈に足す文として使う
IFS= read -r -d '' MERGE <<'PERL' || true
use strict;
use warnings;
use JSON::PP ();
my @texts;
for my $file (@ARGV) {
    open my $fh, '<:raw', $file or next;
    my $raw = do { local $/; <$fh> };
    close $fh;
    next unless defined $raw && $raw =~ /\S/;
    my $j = eval { JSON::PP->new->utf8->decode($raw) };
    my $ctx = ref $j eq 'HASH' && ref $j->{hookSpecificOutput} eq 'HASH' ? $j->{hookSpecificOutput}{additionalContext} : undef;
    if (defined $ctx && !ref $ctx) {
        push @texts, $ctx;
    } else {
        utf8::decode($raw);
        $raw =~ s/\s+\z//;
        push @texts, $raw;
    }
}
exit 0 unless @texts;
print JSON::PP->new->utf8->canonical->encode({
    hookSpecificOutput => { hookEventName => 'UserPromptSubmit', additionalContext => join("\n\n", @texts) },
}), "\n";
PERL

: >"$TMP/all-err.txt"
n=0
while IFS= read -r clone; do
    [ -n "$clone" ] || continue
    n=$((n + 1))
    if ! git --git-dir="$clone" show "refs/remotes/origin/main:.claude/scripts/gate-guard/guard.pl" >"$TMP/guard.pl" 2>/dev/null ||
        [ ! -s "$TMP/guard.pl" ]; then
        reason="見張りのプログラムを、手元の refs/remotes/origin/main から取り出せなかったので止めました(clone: $clone)。git fetch origin を打って、手元の origin/main を新しくしてください。"
        if [ "$EVENT" = UserPromptSubmit ]; then
            # 依頼は止めない。ほかの clone の見張りも動かし、理由を会話の文脈に足す
            printf '%s\n%s\n' "$reason" "$RECOVERY" >"$TMP/out.$n"
            continue
        fi
        refuse "$reason"
    fi
    perl "$TMP/guard.pl" --event "$EVENT" --clone "$clone" <"$TMP/input.json" >"$TMP/out.$n" 2>"$TMP/err.txt"
    rc=$?
    rm -f "$TMP/guard.pl"
    case "$rc" in
        0)
            cat "$TMP/err.txt" >>"$TMP/all-err.txt"
            ;;
        2)
            cat "$TMP/out.$n"
            cat "$TMP/err.txt" >&2
            exit 2
            ;;
        *)
            cat "$TMP/err.txt" >&2
            reason="見張りのプログラムが異常に終わったので止めました(clone: $clone、終了コード: $rc)。"
            if [ "$EVENT" = UserPromptSubmit ]; then
                printf '%s\n%s\n' "$reason" "$RECOVERY" >"$TMP/out.$n"
                continue
            fi
            refuse "$reason"
            ;;
    esac
done <"$TMP/selected.txt"

i=1
outs=()
while [ "$i" -le "$n" ]; do
    outs+=("$TMP/out.$i")
    i=$((i + 1))
done
if [ "$EVENT" = UserPromptSubmit ] && [ "$n" -gt 1 ]; then
    # 2つ以上の clone の出力をつなぐと正しい JSON にならないので、1つにまとめる
    perl -e "$MERGE" "${outs[@]}" || refuse "起動のプログラムが、見張りのプログラムの出力をまとめられませんでした。"
elif [ "$n" -gt 0 ]; then
    cat "${outs[@]}"
fi
cat "$TMP/all-err.txt" >&2
exit 0
