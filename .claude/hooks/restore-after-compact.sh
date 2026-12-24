#!/bin/bash
# =====================================================================
# SessionStart(matcher compact)hook: 圧縮の直後に作業の状態を差し込む
#
# 会話が要約された(自動の圧縮か /compact)直後に、作業の状態をファイルから読み直し、
# additionalContext で会話に差し込む。読み直すもの:
#   作業フォルダ  入力の cwd から git -C <cwd> rev-parse --show-toplevel で決める
#   ブランチ      git branch --show-current
#   外の作業フォルダ  会話の設定とフックを変えるために gate-work.sh が作る worktree(work-folder.sh で決める)。
#                 あるときだけ、場所とブランチと、編集と git とテストの動かし方の1行を出す
#   Issue の番号  lib.sh の kp_state_dir の下の issues/*.json のうち、folder がいまの作業フォルダ
#                 (kp_folder_id と同じ比べ方)の記録の issue
# そのあとに、Claude が続け方を誤らないための3つの決まりを足す。
# 動かない場面: 入力の source が compact でないとき、入力に agent_id があるとき(補助役の会話)。
# ファイルを読むだけで書かず、ネットワークに出ない。並行作業の記録(sessions/ と issues/)を書き換えない。
# 作業を止めない: git のリポジトリの外では何も出さない。Issue の記録が無いときは、その項目を飛ばし、
# 飛ばしたことを1行書く。終了コードはいつも0。
# 前提: bash と perl(JSON::PP)と git。jqには依存しない。
# Windowsでは Git for Windows(Git Bash同梱)がこれらを提供する。macOS/Linuxは標準。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
# git status などが索引を書き直さないようにする(読むだけにする)
export GIT_OPTIONAL_LOCKS=0

# shellcheck source=.claude/hooks/hook-json.sh
. "$(dirname "$0")/hook-json.sh"
# shellcheck source=.claude/hooks/work-folder.sh
. "$(dirname "$0")/work-folder.sh"

# 補助役の会話では差し込まない(差し込む決まりは親の会話のスキルの進め方を前提にしている)
[ -z "$(extract agent_id)" ] || exit 0
[ "$(extract source)" = compact ] || exit 0

cwd=$(extract cwd)
[ -n "$cwd" ] || exit 0
cwd=${cwd//\\//}
[ -d "$cwd" ] || exit 0
top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -n "$top" ] || exit 0
cd "$top" 2>/dev/null || exit 0
top=${top//\\//}

lines=()
add() { lines+=("$1"); }

add "[compact] 会話が要約された。ファイルから読み直した作業の状態は次のとおり。"
add "- 作業フォルダ: $top"
branch=$(git branch --show-current 2>/dev/null)
if [ -n "$branch" ]; then
    add "- ブランチ: $branch"
else
    add "- ブランチ: 開いていない(detached HEAD)"
fi
outside=$(kp_gate_work_folder "$top")
if [ -n "$outside" ]; then
    outside_branch=$(git -C "$outside" branch --show-current 2>/dev/null)
    add "- 外の作業フォルダ: $outside(ブランチ: ${outside_branch:-開いていない})。編集は外の作業フォルダの絶対のパスに Edit と Write で行い、git とテストは bash .claude/scripts/gate-work/gate-work.sh で動かす"
fi

issues=""
issues_read=0
lib="$(dirname "$0")/../scripts/parallel/lib.sh"
# shellcheck source=.claude/scripts/parallel/lib.sh
if [ -f "$lib" ] && . "$lib" 2>/dev/null; then
    # lib.sh の関数は失敗すると exit 69 で終わるので、サブシェルで呼ぶ
    if state=$(kp_state_dir 2>/dev/null) && me=$(kp_folder_id 2>/dev/null); then
        issues_read=1
        ic=$(git config --get core.ignorecase 2>/dev/null)
        issues=$(perl -MJSON::PP -e '
            my ($dir, $me, $ic) = @ARGV;
            sub norm { my $p = $_[0] // ""; $p =~ tr/A-Z/a-z/ if $ic eq "true"; $p }
            opendir my $dh, $dir or exit 0;
            my %found;
            for my $name (sort readdir $dh) {
                next unless $name =~ /\.json\z/;
                open my $fh, "<:raw", "$dir/$name" or next;
                local $/; my $text = <$fh>; close $fh;
                my $d = eval { JSON::PP->new->utf8->decode($text) };
                next unless ref $d eq "HASH";
                my $folder = $d->{folder};
                next unless defined $folder && !ref $folder && length $folder;
                utf8::encode($folder) if utf8::is_utf8($folder);
                next unless norm($folder) eq $me;
                my $n = $d->{issue};
                next unless defined $n && !ref $n && $n =~ /\A(vuln-)?([0-9]+)\z/;
                $found{ ($1 // "#") . (0 + $2) } = 1;
            }
            print join(" ", sort { ($a =~ /\Av/) <=> ($b =~ /\Av/) || substr($a, $a =~ /\Av/ ? 5 : 1) <=> substr($b, $b =~ /\Av/ ? 5 : 1) } keys %found);
        ' -- "$state/issues" "$me" "$ic" 2>/dev/null)
    fi
fi
if [ -n "$issues" ]; then
    add "- Issue: $issues"
elif [ "$issues_read" = 1 ]; then
    add "- Issue の記録(並行作業の issues/<N>.json)に、この作業フォルダのものが無いので、Issue の番号を飛ばした"
else
    add "- Issue の記録(並行作業の issues/<N>.json)を読めないので、Issue の番号を飛ばした"
fi

add "決まり1: 要約に実行中のスキルが書かれていれば、そのスキルの .claude/skills/<名前>/SKILL.md を Read で全文読み直してから続ける。圧縮のあとは、スキルの本文が先頭の5,000トークンまでしか戻らないため"
add "決まり2: ここに書かれたことと要約に書かれたことを、所有者に尋ね直さない"
add "決まり3: 要約とここに書かれたことが食い違うときは、ここに書かれたこと(ファイルの状態)を正とする"

printf '%s\n' "${lines[@]}" | perl -MJSON::PP -e '
    local $/; my $ctx = <STDIN>;
    $ctx =~ s/\n\z//;
    utf8::decode($ctx);
    print JSON::PP->new->utf8->canonical->encode({
        hookSpecificOutput => {
            hookEventName => "SessionStart",
            additionalContext => $ctx,
        },
    }), "\n";
' 2>/dev/null

exit 0
