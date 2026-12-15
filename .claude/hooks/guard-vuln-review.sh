#!/bin/bash
# =====================================================================
# PreToolUse hook: 脆弱性の審査の記録を、審査をせずに作る操作と、所有者の代わりに指摘を外す操作を止める
#
# matcher: Bash|PowerShell|Edit|Write|NotebookEdit|SendMessage|CronCreate|ScheduleWakeup|RemoteTrigger|
#          mcp__terminal__.*|mcp__ccd_session.*|mcp__scheduled-tasks__.*
# 止める操作(どれも終了コード2で止め、vuln-review のスキルの手順に戻るよう案内する):
#   1. この仕組みの名前空間での署名: ssh-keygen と -Y sign と keirekipro-vuln-review を含むコマンド
#   2. PC の審査のフォルダ(.keirekipro)、審査の材料(.state/vuln-review)、補助役の会話の記録
#      (.claude/projects の下の subagents/)を指す Edit と Write と NotebookEdit と、これらのパスを含むコマンド
#   3. 記録を作る内側の部品(accept-vuln-finding.sh、vuln-review/ の下の lib.sh と read-review.pl)を、
#      動かすか読み込むコマンド。tests/ の下のテストを流すコマンドと、git add、git commit -F、git の読むだけの
#      サブコマンド、grep、shellcheck の単独のコマンド(head などに | でつないだもの、2>&1 と /dev/null への
#      向け先を付けたものを含む)は通す。cat や sed で部品の中身を見るコマンドも止めるので、中身は Read の道具で読む
#   4. 審査の会話を偽ること: vuln-review.sh を含むコマンドで CLAUDE_CODE_SESSION_ID か CLAUDE_CONFIG_DIR か HOME か
#      USERPROFILE を変えるもの
#   5. 所有者の代わりに指摘を外すこと: claude を動かし vuln-accept を含むコマンドと、ほかの会話や予約や
#      ターミナルに渡す文に /vuln-accept を含む呼び出し
# コマンドとして読むのは、Bash と PowerShell の command と、ターミナルの道具の入力のすべての文字の値である。
# コマンドの文字を見るだけなので、書いたスクリプトの中から動かすものは見逃す。防ぐ相手は、審査を飛ばす Claude である。
# 入力に止める操作の文字が1つも無ければ、perl を起動せずに通す。文字があって入力の JSON を読めなければ止める。
#
# 前提: bash と perl(JSON::PP)。jqには依存しない。
# テスト: .claude/hooks/tests/test-guard-vuln-review.sh
# =====================================================================
set -u

payload=$(cat)
# Windows のパスは大文字と小文字を区別しないので、文字の有る無しも区別せずに見る。
# リポジトリの名前(KeirekiPro)は作業の場所に必ず入るので、PC の審査のフォルダは前の . を付けて見る
shopt -s nocasematch
case "$payload" in
*.keirekipro* | *vuln-review* | *read-review* | *accept-vuln-finding* | *vuln-accept* | *subagents*) ;;
*) exit 0 ;;
esac

read -r -d '' GUARD_PERL <<'EOF' || true
use strict;
use warnings;
use JSON::PP;

local $/;
my $raw = <STDIN>;
my $d = eval { JSON::PP::decode_json($raw) };
unless (ref $d eq 'HASH') {
    print "フックの入力を読めないので、審査の記録を作る操作かどうかを調べられません。操作を止めました。\n";
    exit 2;
}
my $tool = defined $d->{tool_name} && !ref $d->{tool_name} ? $d->{tool_name} : '';
my $input = ref $d->{tool_input} eq 'HASH' ? $d->{tool_input} : {};
my $cwd = defined $d->{cwd} && !ref $d->{cwd} ? $d->{cwd} : '';

sub strings {
    my ($v) = @_;
    return ref $v eq 'HASH' ? map { strings($_) } values %$v
         : ref $v eq 'ARRAY' ? map { strings($_) } @$v
         : defined $v ? ($v) : ();
}
sub slashes { my ($s) = @_; $s =~ s{\\+}{/}g; return $s }

my $BACK = "vuln-review のスキルの手順に戻り、vuln-review.sh のサブコマンドで審査を進めてください。";

# 2. の場所。PC の審査のフォルダ、審査の材料、補助役の会話の記録
sub private_place {
    my ($s) = @_;
    $s = slashes($s);
    return 'PC の審査のフォルダ' if $s =~ m{(?:\A|[\s"'=/~:(])\.keirekipro(?=\z|[/\s"'):;*?\[\{])}i;
    return '審査の材料のフォルダ' if $s =~ m{\.state/+vuln-review}i;
    return '補助役の会話の記録' if $s =~ m{\.claude/+projects\b}i && $s =~ m{subagents}i;
    return '';
}

# 3. で通す形。1つのコマンドで、区切りを持たず、| のあとは head などだけのもの
my $ENVP = qr/(?:KP_TEST_CASE=(?:'[^']*'|"[^"]*"|\S+)\s+)?/;
my $TEST = qr{(?:\.?[\w-]+/)*tests/test-[\w-]+\.sh};
my $GITREAD = qr/git\s+(?:add|diff|log|show|status)\b/;
sub allowed_form {
    my ($c) = @_;
    $c =~ s/\A\s+//; $c =~ s/\s+\z//;
    # 出力をまとめるか捨てるだけの向け先は、形を見る前に外す。ほかの向け先は通さない
    $c =~ s{\s+(?:2>&1|[12]?>\s*/dev/null|&>\s*/dev/null)(?=\s|\z)}{}g;
    return 0 if $c =~ /;|&|\n|\$\(|`|<\(|>/;
    my ($first, @rest) = split /\s*\|\s*/, $c, -1;
    for (@rest) { return 0 unless /\A(?:head|tail|wc|sort|uniq|cut)(?:\s[^|]*)?\z/ }
    return 1 if $first =~ /\A${ENVP}bash\s+${TEST}(?:\s|\z)/;
    return 1 if $first =~ m{\A${ENVP}bash\s+\.claude/scripts/gate-work/gate-work\.sh\s+(?:${GITREAD}|shellcheck\z|run\s+${TEST}(?:\s|\z))};
    return 1 if $first =~ /\A${GITREAD}/;
    return 1 if !@rest && $first =~ /\Agit\s+commit\s+-F\s+\S+\z/;
    # rg の --pre は、ファイルごとにほかのプログラムを動かすので通さない
    return 0 if $first =~ /\s--pre(?:=|\s)/;
    return 1 if $first =~ /\A(?:grep|rg|shellcheck)\s/;
    return 0;
}

my $CLAUDE = qr{(?:\A|[\s;&|(`'"/])claude(?:-code)?(?:\.exe|\.cmd|\.ps1)?(?=\z|[\s;&|)`'"])};
# USERPROFILE は、Windows で read-review.pl が会話の記録を探す場所を決めるので、HOME と同じに扱う
my $IDVARS = qr/(?:CLAUDE_CODE_SESSION_ID|CLAUDE_CONFIG_DIR|HOME|USERPROFILE)/;

sub check_command {
    my ($c) = @_;
    my $s = slashes($c);
    my $place = private_place($s);
    return "${place}を指すコマンドは止めました。${place}の中身は、審査の仕組みのスクリプトだけが読み書きします。" if $place;
    return "脆弱性の審査の仕組みの名前空間で署名するコマンドは止めました。審査の記録の署名は、審査が済んだことを確かめた vuln-review.sh だけが作ります。"
        if $s =~ /ssh-keygen/ && $s =~ /-Y\s*sign/ && $s =~ /keirekipro-vuln-review/;
    my $in_vr = $s =~ /vuln-review/ || slashes($cwd) =~ m{/vuln-review(?:/|\z)};
    if (($s =~ /accept-vuln-finding/ || $s =~ /read-review\.pl/ || ($in_vr && $s =~ /\blib\.sh\b/)) && !allowed_form($s)) {
        return "審査の記録を作る内側の部品(accept-vuln-finding.sh、lib.sh、read-review.pl)を直に動かすか読み込むコマンドは止めました。中身を読むときは Read の道具を使ってください。";
    }
    if ($s =~ /vuln-review\.sh/
        && ($s =~ /(?:\A|[\s;&|(`])(?:export\s+|declare\s+-\w+\s+|typeset\s+-\w+\s+|readonly\s+|local\s+)?${IDVARS}=/
            || $s =~ /\bunset\s+[^;&|\n]*\b${IDVARS}\b/
            || $s =~ /\benv\s+(?:-\S+\s+)*-u\s*${IDVARS}\b/
            || $s =~ /\$env:${IDVARS}\s*=/i)) {
        return "vuln-review.sh を動かすコマンドで、会話を見分ける環境変数(CLAUDE_CODE_SESSION_ID、CLAUDE_CONFIG_DIR、HOME、USERPROFILE)を変えるものは止めました。審査は、この会話のままで進めます。";
    }
    if ($s =~ /vuln-accept/ && $s =~ $CLAUDE) {
        return "claude を動かして vuln-accept を打つコマンドは止めました。指摘を外せるのは、所有者が自分で /vuln-accept を打ったときだけです。";
    }
    return '';
}

my $why = '';
if ($tool =~ /\A(?:Edit|Write|NotebookEdit)\z/) {
    for my $k (qw(file_path notebook_path)) {
        next unless defined $input->{$k} && !ref $input->{$k};
        my $place = private_place($input->{$k});
        if ($place) { $why = "${place}のファイルの書き換えは止めました。${place}の中身は、審査の仕組みのスクリプトだけが書きます。"; last }
    }
} elsif ($tool =~ /\A(?:Bash|PowerShell)\z/) {
    $why = check_command($input->{command}) if defined $input->{command} && !ref $input->{command};
} else {
    my @texts = strings($input);
    # 打つコマンドとしての /vuln-accept だけを見る。.claude/skills/vuln-accept/ のようなパスの一部は見ない
    if (grep { m{(?:\A|[\s"'(`])/vuln-accept\b} } @texts) {
        $why = "ほかの会話や予約やターミナルに /vuln-accept を渡す呼び出しは止めました。指摘を外せるのは、所有者が自分で /vuln-accept を打ったときだけです。";
    } elsif ($tool =~ /\Amcp__terminal__/) {
        for (@texts) { $why = check_command($_); last if $why }
    }
}
exit 0 unless $why;
print "$why\n$BACK\n";
exit 2;
EOF

out=$(printf '%s' "$payload" | perl -e "$GUARD_PERL")
rc=$?
[ "$rc" = 0 ] && exit 0
if [ "$rc" = 2 ] && [ -n "$out" ]; then
    printf '[vuln-review] %s\n' "$out" >&2
else
    echo "[vuln-review] 審査の記録を作る操作かどうかを調べられなかったので、操作を止めました。" >&2
fi
exit 2
