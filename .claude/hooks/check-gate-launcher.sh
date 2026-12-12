#!/bin/bash
# =====================================================================
# UserPromptSubmit hook: この PC に、見張りを呼び出す起動の部品が置かれているかを確かめる
#
# 会話の設定とフックの書き換えを見張る仕組みは、管理者の設定のフォルダに置いた起動の部品から動く。
# 起動の部品が無い PC では見張りが動かないので、このフックは、次の3つのどれかに当たるときに依頼を止め、
# 開発者が打つ .claude/scripts/gate-guard/install-launcher.sh のコマンドを理由に書く。
#   - 起動の部品(起動のプログラムか管理者の設定)が置かれていない
#   - 置かれた中身が、手元の refs/remotes/origin/main の雛形から作った中身と違う
#   - この clone が clones.txt に登録されていない
# このフックは、起動の部品を自分で置かない。置くには管理者の権限が要る。
# refs/remotes/origin/main に雛形が無いときは、比べるものが無いので、何もせずに通す。
#
# 管理者の設定のフォルダは install-launcher.sh と同じで、テストのために KP_GATE_LAUNCHER_DIR で置き換えられる。
# 中身の比べ方は install-launcher.sh の cmd_install の書き方に合わせてある。片方を変えたらもう片方も変える。
#
# 前提: bash と perl(JSON::PP)と git。jqには依存しない。
# Windowsでは Git for Windows(Git Bash同梱)がこれらを提供する。macOS/Linuxは標準。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0
common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
# 理由のコマンドは、先に git fetch origin を打つ。手元の origin/main が古いままだと、ほかの clone が置いた新しい部品を古い中身に戻してしまう。
# 置くスクリプトは、このフックと同じ作業ツリーのものを打ってもらう。本体のフォルダは古いままで、スクリプトが無いことがある
here=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0

from_main() { # <ファイル>
    git show "refs/remotes/origin/main:.claude/scripts/gate-guard/launcher/$1" 2>/dev/null
}
template=$(from_main keirekipro-gate-guard.json)
launch=$(from_main launch.sh)
if [ -z "$template" ] || [ -z "$launch" ]; then
    exit 0
fi

# この OS で開発者が打つコマンドを書いて、依頼を止める
block() { # <止めた理由>
    local how sudo=""
    case "$(uname -s)" in
        MINGW* | MSYS* | CYGWIN*) how="Git Bash を管理者として実行して" ;;
        *)
            how="ターミナルで"
            sudo="sudo "
            ;;
    esac
    cat >&2 <<EOF
${1}。会話の設定とフックの書き換えを見張る仕組みがこの PC で動かないので、依頼を止めました。
${how}、次のコマンドを1回打ってから、もう一度依頼してください。
(cd "$here" && git fetch origin && ${sudo}bash .claude/scripts/gate-guard/install-launcher.sh install)
EOF
    exit 2
}

if [ -n "${KP_GATE_LAUNCHER_DIR:-}" ]; then
    admin="$KP_GATE_LAUNCHER_DIR"
else
    case "$(uname -s)" in
        MINGW* | MSYS* | CYGWIN*) admin="C:/Program Files/ClaudeCode" ;;
        Darwin) admin="/Library/Application Support/ClaudeCode" ;;
        *) admin="/etc/claude-code" ;;
    esac
fi
managed="$admin/managed-settings.d/keirekipro-gate-guard.json"
part="$admin/keirekipro-gate-guard"

if [ ! -f "$managed" ] || [ ! -f "$part/launch.sh" ]; then
    block "この PC に起動の部品が置かれていません"
fi

# 雛形の目印を、置くスクリプトと同じ書き方の管理者の設定のフォルダのパスに置き換えた中身と、置かれた中身を比べる。
# JSON は、キーの順と空白をそろえてから比べる
admin=$(cd "$admin" && { pwd -W 2>/dev/null || pwd; })
IFS= read -r -d '' SAME <<'PERL' || true
use strict;
use warnings;
my ($file, $dir) = @ARGV;
utf8::decode($dir);
my $j = JSON::PP->new->utf8->canonical;
my $walk;
$walk = sub {
    my $v = shift;
    if (ref $v eq 'HASH') { $v->{$_} = $walk->($v->{$_}) for keys %$v; return $v }
    if (ref $v eq 'ARRAY') { $_ = $walk->($_) for @$v; return $v }
    $v =~ s/\@\@LAUNCHER_DIR\@\@/$dir/g if defined $v && !ref $v;
    return $v;
};
local $/;
my $want = $j->encode($walk->($j->decode(scalar <STDIN>)));
open my $fh, '<:raw', $file or exit 1;
my $have = $j->encode($j->decode(scalar <$fh>));
exit($want eq $have ? 0 : 1);
PERL
if [ "$(cat "$part/launch.sh")" != "$launch" ] ||
    ! printf '%s\n' "$template" | perl -MJSON::PP -e "$SAME" "$managed" "$admin" 2>/dev/null; then
    block "この PC に置かれた起動の部品が、今の main の中身と違います"
fi

# clones.txt の行は、共通の git のフォルダと本体のフォルダをタブで区切った組。起動のプログラムと同じく、
# 区切りの \ と /、大文字と小文字の違いは同じに扱う
IFS= read -r -d '' REGISTERED <<'PERL' || true
use strict;
use warnings;
my ($file, $common) = @ARGV;
sub norm { my $p = shift; $p =~ tr{\\}{/}; $p =~ s{/+}{/}g; $p =~ s{/\z}{}; return lc $p }
open my $fh, '<:raw', $file or exit 1;
while (my $line = <$fh>) {
    $line =~ s/\r?\n\z//;
    my ($c) = split /\t/, $line, 2;
    exit 0 if defined $c && length $c && norm($c) eq norm($common);
}
exit 1;
PERL
perl -e "$REGISTERED" "$part/clones.txt" "$common" 2>/dev/null ||
    block "この PC の見張りに、この clone が登録されていません"
exit 0
