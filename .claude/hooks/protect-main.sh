#!/bin/bash
# =====================================================================
# PreToolUse(Bash と PowerShell) hook: mainブランチ保護と、commit / push の書き方の固定
#
# mainブランチ上での git commit / git push、および強制pushを
# 実行前にブロックする(exit 2 = ブロック)。
# git と commit / push の間に git の全体の指定(-C <path>、-c <name>=<value>、
# --git-dir=<path>、--no-pager など)を置いた形も捕捉する。
# mainへの直接pushは、push の行き先が main か refs/heads/main のときだけ止め、
# 名前に main を含むほかのブランチ(feat/main-page など)は止めない。
#
# あわせて、git commit / git push は次の形の単独のコマンドだけを通す。
#   git commit -F <メッセージのファイル>
#   git push -u origin <ブランチ名>
#   git push origin <ブランチ名>
# この形は .claude/settings.json の許可ルール(Bash(git commit *) /
# Bash(git push -u origin *) / Bash(git push origin *))にそのまま当たる。
# 形がずれると許可ルールに当たらず、auto mode の判定に回って止められる
# ことがある(2026-09-28 と 09-29 に `git push -q -u origin` で発生)。
# 他のコマンドと && などでつないだ場合も、全体が判定に回る。
#
# PowerShell の道具で打ったコマンドも、同じ決まりで判定する。PowerShell だけの書き方
# (git.exe、& "C:\...\git.exe"、行末の ` での行の継ぎ足し、$x = git ...、
# pwsh -Command "..." など)は、判定の前に Bash の書き方に直す。
#
# 前提: bash と perl(JSON::PP)。jqには依存しない。
# Windowsでは Git for Windows(Git Bash同梱)がこれらを提供する。macOS/Linuxは標準。
# =====================================================================
set -u

# shellcheck source=.claude/hooks/hook-json.sh
. "$(dirname "$0")/hook-json.sh"

command=$(extract tool_input command)
[ -z "$command" ] && exit 0
# 下の判定はどれも commit か push の語に当たるときだけ止める。どちらの語も無いコマンドは、perl を起動せずに通す(#1089)
case "$command" in *commit* | *push*) ;; *) exit 0 ;; esac

# 通す形かどうかは、打たれたとおりのコマンド($typed)で見る。下で直したあとの形だけが合うコマンドを通さないためである
typed=$command
if [ "$(extract tool_name)" = PowerShell ]; then
    command=$(printf '%s' "$command" | perl -e '
        local $/; my $c = <STDIN>;
        $c =~ s/\r\n/\n/g;
        # 行末の ` は、次の行に続けることを表す
        $c =~ s/`\n/ /g;
        # 文字列をコマンドとして動かすものは、文字列の前までを区切りに替え、文字列の中身を見る
        $c =~ s/\b(?:pwsh|powershell)(?:\.exe)?\s+(?:-(?!c(?:om\w*)?\s)\w+\s+(?:[^-\s"\x27{]\S*\s+)?)*(?:-c(?:om\w*)?\s+["\x27{]?|["\x27])\s*/;/gi;
        $c =~ s/\bcmd(?:\.exe)?\s+(?:\/\w+\s+)*\/[ck]\s*["\x27]?\s*/;/gi;
        $c =~ s/\b(?:iex|Invoke-Expression)\s+(?:-Command\s+)?\(?\s*["\x27]\s*/;/gi;
        # git の書き方(大文字、.exe、フォルダの付いた名前、& か . で動かす形)を git にそろえる
        my $head = qr/(?<![^\s;|&({=])/;
        my $bare = qr/(?:[^\s"\x27;|&(){}=]*[\\\/])?git(?:\.exe)?/i;
        my $quoted = qr/"(?:[^"\n]*[\\\/])?git(?:\.exe)?"|\x27(?:[^\x27\n]*[\\\/])?git(?:\.exe)?\x27/i;
        $c =~ s/$head(?:(?<!&)&|\.)\s*(?:$quoted|$bare)(?=\s)/;git/g;
        $c =~ s/$head$bare(?=\s)/git/g;
        # 結果を変数に入れる形は、代入の前までを区切りに替える
        $c =~ s/\$[\w:.\[\]]+\s*\+?=\s*(?=git\s)/;/g;
        print $c;
    ')
fi

# git と、commit / push の間に置ける git の全体の指定を読み飛ばす共通パターン(perl の正規表現)。
# 引数を別の語で取る指定(-C -c --git-dir --work-tree --namespace --attr-source --config-env)は
# 引数ごと読み飛ばす。引数は、引用符で囲んだ空白入りの形も読み飛ばす。
# それ以外の - で始まる語(--no-pager、-P、--git-dir=<path> など)は1語として読み飛ばす。
# 指定の一覧: https://git-scm.com/docs/git#_options
# 正規表現は引用符と \ を含むので、シェルに解釈させないよう、引用符付きのヒアドキュメントで読む。
read -r -d '' GIT_RE <<'RE'
git((?:\s+(?:(?:-C|-c|--git-dir|--work-tree|--namespace|--attr-source|--config-env)\s+(?:"[^"]*"|'[^']*'|[^\s"';&|]+)+|-[^\s;&|]*))*)\s+
RE
export GIT_RE

# コマンドの文字列が、perl の正規表現 $1 に当たるかを返す(0 = 当たる)。
# 正規表現の中の {GIT} は GIT_RE に置き換え、行ごとに ^ と $ を当てる。
matches() {
    printf '%s' "$command" | perl -e '
        local $/; my $c = <STDIN>;
        my $re = $ARGV[0]; $re =~ s/\{GIT\}/$ENV{GIT_RE}/g;
        exit($c =~ /$re/m ? 0 : 1);
    ' -- "$1"
}

# 強制pushは常にブロック
if matches '{GIT}push\b.*(?:\s--force(?:\s|$)|--force-with-lease|\s-f(?:\s|$))'; then
    echo "強制push(--force / -f)はブロックされています。履歴の書き換えが必要な場合は人間に相談してください。" >&2
    exit 2
fi

# git commit / git push はカレントブランチを確認
if matches '(?:^|\s|&&|;){GIT}(?:commit|push)\b'; then
    # -C <path> が指定されていればそのリポジトリのブランチを見る。
    # -C を2つ以上並べたときは、git と同じく、相対の場所を前の場所につなげる。
    cpath=$(printf '%s' "$command" | perl -e '
        local $/; my $c = <STDIN>; my $g = $ENV{GIT_RE};
        exit 0 unless $c =~ /(?:^|\s|&&|;)$g(?:commit|push)\b/m;
        my $opts = $1; my $p = "";
        while ($opts =~ /(?:^|\s)-C\s+((?:"[^"]*"|\x27[^\x27]*\x27|[^\s"\x27;&|]+)+)/g) {
            (my $d = $1) =~ s/["\x27]//g;
            $p = ($p eq "" || $d =~ m{\A(?:/|[A-Za-z]:|\\)}) ? $d : "$p/$d";
        }
        print $p;
    ')
    if [ -n "$cpath" ]; then
        cpath=${cpath//\\//}
        branch=$(git -C "$cpath" branch --show-current 2>/dev/null)
    else
        cwd=$(extract cwd)
        cwd=${cwd//\\//}
        if [ -n "$cwd" ] && [ -d "$cwd" ]; then
            cd "$cwd" || exit 0
        fi
        branch=$(git branch --show-current 2>/dev/null)
    fi
    if [ "$branch" = "main" ]; then
        echo "mainブランチでのcommit/pushはブロックされています。.branch_name_template に従ってfeatureブランチを作成してください(例: git switch -c feat/xxx)。" >&2
        exit 2
    fi
    # mainへの直接push(他ブランチからの明示指定)もブロック。
    # push の後ろの語のうち、行き先が main か refs/heads/main の語
    # (main、+main、HEAD:main、x:refs/heads/main など)だけを見る。
    to_main=$(printf '%s' "$command" | perl -e '
        local $/; my $c = <STDIN>; my $g = $ENV{GIT_RE};
        while ($c =~ /(?:^|\s|&&|;)${g}push\b([^\n;&|)]*)/mg) {
            for my $t (split /\s+/, $2) {
                $t =~ s/["\x27]//g;
                if ($t =~ m{(?:\A\+?|:)(?:refs/)?(?:heads/)?main\z}) { print "main"; exit 0 }
            }
        }
    ')
    if [ "$to_main" = "main" ]; then
        echo "mainブランチへの直接pushはブロックされています。featureブランチをpushしてPR経由でマージしてください。" >&2
        exit 2
    fi
fi

# commit / push の書き方を固定する。
# コマンドの先頭か区切り(&& || ; | 改行 ( { $( ` と、sh -c の引用符の直後)に
# git commit / git push があるときだけ調べる。区切りの後の do / then / if /
# command / env / time などの前置きと、変数の代入(X=1)は読み飛ばす。
# git と commit / push の間の git の全体の指定も読み飛ばして見つける。
# 引用符の中の文字列(grep "git push" など)は対象にしない。
# コマンドの文字を見るだけなので、安全境界ではない(別のプログラムの中から
# 起動する push などは見逃す)。目的は、形のずれによる事故を止めること。
# 打たれたとおりのコマンドと直したコマンドは、NUL で区切って標準入力で渡す。長いコマンドを環境変数で渡すと、Linux で perl が起動しない。
verdict=$(printf '%s\0%s' "$typed" "$command" | perl -e '
    local $/; my ($t, $c) = split /\0/, scalar(<STDIN>), 2;
    my $git = qr/$ENV{GIT_RE}(?:commit|push)\b/;
    my $sep = qr/\A|&&|\|\||[;|\n(`{]|\$\(|\b(?:ba|z)?sh\s+-c\s+["\x27]/;
    my $pre = qr/(?:(?:do|then|else|elif|if|while|until|!|command|builtin|exec|env|time|nice|nohup|xargs)\s+(?:-\S+\s+)*)*/;
    exit 0 unless $c =~ /(?:$sep)\s*$pre(?:\w+=\S*\s+)*$git/;
    $t =~ s/\A\s+//; $t =~ s/\s+\z//;
    exit 0 if $t =~ /\Agit commit -F (?:"[^"\n]+"|\x27[^\x27\n]+\x27|[^\s"\x27;&|`\$()<>]+)\z/;
    exit 0 if $t =~ /\Agit push (?:-u )?origin [A-Za-z0-9._\/-]+\z/;
    print "ng";
')
if [ "$verdict" = "ng" ]; then
    cat >&2 <<'MSG'
git commit / git push は、次の形の単独のコマンドで実行してください(他のコマンドと && ; | でつながない、オプションを足さない)。
  git commit -F <メッセージのファイル>
  git push -u origin <ブランチ名>
  git push origin <ブランチ名>
この形は .claude/settings.json の許可ルールにそのまま当たります。形がずれると auto mode の判定に回り、止められることがあります。
git add や git log などは、別のコマンドとして先に(または後に)実行してください。
MSG
    exit 2
fi

exit 0
