#!/usr/bin/env bash
# =====================================================================
# SessionStart(startup と clear)hook: 脆弱性の審査を待つ、仕組みが作った PR を会話の始めに Claude に知らせる
#
# 開いた PR を gh pr list で1回読み、次のすべてに当てはまり、検査 vuln-review が赤の PR の番号を、
# 審査を裏で始める指示と一緒に additionalContext で Claude に渡す。このフックは審査を始めない。
#   - 仕組みが作った PR である(author.is_bot が真。Dependabot の PR も入る)
#   - このリポジトリのブランチから出した PR である(isCrossRepository が偽)
#   - わざと問題を入れた PR でない(ブランチの名前が canary/ で始まらず、canary のラベルが無い)
# この PC の審査の準備が済み、所有者が認めた PC の一覧(手元の origin/main の一覧)にこの PC があるときだけ動く。
# 環境変数 GITHUB_ACTIONS が true(CI の中)なら何もしない。
# 入力を読めないとき、準備や登録が済んでいないとき、GitHub を読めないときは、会話の始まりを止めないよう、
# 何も出さずに終了コード0で終わる。知らせられなかった赤の PR は、次の会話で知らせる。
#
# 前提: bash・git・gh・perl(JSON::PP)。jqには依存しない。
# テスト: .claude/hooks/tests/test-notify-vuln-review.sh
# =====================================================================
set -uo pipefail

# 入力は先に読み切る。読まずに終わると、入力を書く側が書き込みに失敗することがあるため
payload=$(cat)
[ "${GITHUB_ACTIONS:-}" = true ] && exit 0

LIB="$(cd "$(dirname "$0")" && pwd)/../scripts/vuln-review/lib.sh"

# gh pr list の答えから、知らせる PR の番号を「#<番号>」の形で空白でつないで出す。答えの形が違えば終了コード2で終わる
read -r -d '' PICK_PERL <<'EOF' || true
use strict;
use warnings;
use JSON::PP;
my $prs = eval { JSON::PP->new->decode(do { local $/; <STDIN> }) };
exit 2 unless ref $prs eq 'ARRAY';
my %red = map { $_ => 1 } qw(FAILURE ERROR TIMED_OUT STARTUP_FAILURE);
my @numbers;
for my $pr (@$prs) {
    next unless ref $pr eq 'HASH' && defined $pr->{number} && $pr->{number} =~ /\A[1-9][0-9]*\z/;
    next unless ref $pr->{author} eq 'HASH' && $pr->{author}{is_bot};
    next if !defined $pr->{isCrossRepository} || $pr->{isCrossRepository};
    next if ($pr->{headRefName} // '') =~ m{\Acanary/};
    next if grep { ref $_ eq 'HASH' && ($_->{name} // '') eq 'canary' } @{ ref $pr->{labels} eq 'ARRAY' ? $pr->{labels} : [] };
    my $checks = ref $pr->{statusCheckRollup} eq 'ARRAY' ? $pr->{statusCheckRollup} : [];
    next unless grep {
        ref $_ eq 'HASH' && (($_->{name} // $_->{context} // '') eq 'vuln-review')
            && $red{ $_->{conclusion} || $_->{state} || '' }
    } @$checks;
    push @numbers, "#$pr->{number}";
}
print join(' ', @numbers);
EOF

# Claude に渡す文を、SessionStart の hookSpecificOutput の JSON にして出す
read -r -d '' OUTPUT_PERL <<'EOF' || true
use strict;
use warnings;
use JSON::PP;
my $text = do { local $/; <STDIN> };
print JSON::PP->new->canonical->encode({
    hookSpecificOutput => { hookEventName => 'SessionStart', additionalContext => $text },
}), "\n";
EOF

cwd=$(printf '%s' "$payload" | perl -MJSON::PP -e '
    my $d = eval { JSON::PP->new->decode(do { local $/; <STDIN> }) };
    exit 2 unless ref $d eq "HASH" && defined $d->{cwd} && !ref $d->{cwd} && $d->{cwd} !~ /[\r\n]/;
    print $d->{cwd};
' 2>/dev/null) || exit 0
top=$(cd "$cwd" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$top" 2>/dev/null || exit 0

# shellcheck source=.claude/scripts/vuln-review/lib.sh
. "$LIB" 2>/dev/null || exit 0
registration=$(vr_registration 2>/dev/null) || exit 0
case "$registration" in
owner\ * | developer\ *) ;;
*) exit 0 ;;
esac

list=$(gh pr list --state open --limit 100 --json number,author,isCrossRepository,headRefName,labels,statusCheckRollup 2>/dev/null) || exit 0
numbers=$(printf '%s' "$list" | perl -e "$PICK_PERL" 2>/dev/null) || exit 0
[ -n "$numbers" ] || exit 0

printf '%s' "[vuln-review] 仕組みが作った PR のうち、脆弱性の審査の検査 vuln-review が赤のものがあります。
審査を待つ PR: $numbers
最初の返事で、これらの PR の番号を1文で知らせてください。そのあと、返事を待たずに、vuln-review のスキルの「仕組みが作った PR を審査するとき」に従ってください。会話の相手の依頼を先に進め、審査は裏で動かしてください。" |
    perl -e "$OUTPUT_PERL" 2>/dev/null
exit 0
