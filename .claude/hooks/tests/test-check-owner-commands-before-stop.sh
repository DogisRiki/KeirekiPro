#!/bin/bash
# =====================================================================
# check-owner-commands-before-stop.sh(所有者に打ってもらうコマンドの書き方を確かめるフック)のテスト
#
# 実行: bash .claude/hooks/tests/test-check-owner-commands-before-stop.sh
# フックに Claude Code の Stop フックの入力(JSON)を渡し、
# 終了コード(0 は通す、2 は止める)と標準エラーを確かめる。
# 前提: bash・perl(JSON::PP)。ホストの Git Bash からも Linux からも流せる。
# =====================================================================
set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/check-owner-commands-before-stop.sh"
FENCE='```'

pass=0
fail=0

# 返事の本文と stop_hook_active から入力の JSON を作り、フックを動かす。CODE と ERR に結果を入れる
run_hook() { # <返事の本文> [<stop_hook_active>]
    local json
    json=$(MSG="$1" ACTIVE="${2:-false}" perl -MJSON::PP -CS -e '
        print JSON::PP->new->canonical->encode({
            hook_event_name => "Stop",
            stop_hook_active => $ENV{ACTIVE} eq "true" ? JSON::PP::true : JSON::PP::false,
            last_assistant_message => do { my $m = $ENV{MSG}; utf8::decode($m); $m },
        });
    ')
    ERR=$(printf '%s' "$json" | bash "$HOOK" 2>&1 >/dev/null)
    CODE=$?
}

expect() { # <テスト名> <期待する終了コード> <標準エラーに含む文字(空なら見ない)> <返事の本文> [<stop_hook_active>]
    local name="$1" want="$2" grep_for="$3"
    run_hook "$4" "${5:-false}"
    if [ "$CODE" = "$want" ] && { [ -z "$grep_for" ] || printf '%s' "$ERR" | grep -qF -- "$grep_for"; }; then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s(終了コード %s、期待 %s)\n' "$name" "$CODE" "$want"
        printf '%s\n' "$ERR" | sed 's/^/    /'
    fi
}

block() { # <言語の名前> <中身>
    printf '%s%s\n%s\n%s\n' "$FENCE" "$1" "$2" "$FENCE"
}

MOVE='場所を変えたままにする'
SPLIT='コードブロックが 2 個ある'

echo "--- 場所を移したままにするコマンド"
expect "PowerShell の cd を止める" 2 "$MOVE" "次を打ってください。
$(block powershell 'cd frontend && git status')"
expect "PowerShell の Set-Location を止める" 2 "$MOVE" "$(block powershell 'Set-Location C:/work; git pull')"
expect "大文字の CD を止める" 2 "$MOVE" "$(block pwsh 'CD frontend')"
expect "PowerShell の丸括弧の中の cd を止める" 2 "$MOVE" "$(block powershell '(cd frontend) && git status')"
expect "PowerShell の & { } の中の cd を止める" 2 "$MOVE" "$(block powershell '& { cd frontend; git status }')"
expect "Pop-Location を finally に書かない Push-Location を止める" 2 "$MOVE" "$(block powershell 'Push-Location frontend; git status; Pop-Location')"
expect "最後に cd で戻る形を止める" 2 "$MOVE" "$(block bash 'cd frontend && git status && cd -')"
expect "&& のあとの cd を止める" 2 "$MOVE" "$(block bash 'git fetch && cd frontend && git status')"
expect "bash の波括弧の中の cd を止める" 2 "$MOVE" "$(block bash '{ cd frontend; git status; }')"
expect "2行目の cd を止める" 2 "$MOVE" "$(block sh 'git fetch
cd frontend')"
expect "cmd の cd を止める" 2 "$MOVE" "$(block cmd 'cd /d C:\work')"
expect "PowerShell の finally の Pop-Location を通す" 0 "" "$(block powershell 'Push-Location frontend; try { git status && git pull } finally { Pop-Location }')"
expect "bash の丸括弧の中の cd を通す" 0 "" "$(block bash '( cd frontend && git status )')"
expect "bash のコマンド置換の中の cd を通す" 0 "" "$(block bash "echo \"\$(cd frontend && pwd)\"")"
expect "bash の丸括弧の途中の cd を通す" 0 "" "$(block bash '( git fetch && cd frontend && git status )')"
expect "bash の開き括弧のあとで改行した cd を通す" 0 "" "$(block bash '(
  cd frontend
  git status
)')"
expect "bash の入れ子の丸括弧の途中の cd を通す" 0 "" "$(block bash '( (git fetch); cd frontend; git status ) && git log')"
expect "bash のコマンド置換の途中の cd を通す" 0 "" "$(block bash "echo \"(\$(git fetch && cd frontend && pwd)\"")"
expect "引用符とコメントの中の括弧があっても、丸括弧の途中の cd を通す" 0 "" "$(block bash "( echo \")\" ')' \\) \"\${HOME}\" # )
  cd frontend )")"
expect "case を含む名前・バッククォート・\${ }・計算式があっても、丸括弧の途中の cd を通す" 0 "" "$(block bash "( git switch fix/case && cd frontend && echo \"\`echo \")\"\`\" \${x#(} \"\${y:-\")\"}\" \$((1 << 2)) )")"
expect "丸括弧の中のヒアドキュメントのあとの cd を通す" 0 "" "$(block bash "(
  cat <<'EOF'
don't )
EOF
  cd frontend
)")"
expect "コマンド置換のすぐあとの # をコメントと読み違えずに cd を止める" 2 "$MOVE" "$(block bash "( echo \$(date)#1 )
cd frontend
echo \$(date)#\$(
  date
)")"
expect "\\ の付いた空白のすぐあとの # をコメントと読み違えずに cd を止める" 2 "$MOVE" "$(block bash "( echo \\ #1 )
cd frontend
echo \\ #\$(
  date
)")"
expect "行の終わりの \\ のあとのコメントを語と読み違えずに cd を止める" 2 "$MOVE" "$(block bash "echo \\
#(
cd frontend
echo \\
#)")"
expect "引用符の中に case の語があっても、丸括弧の途中の cd を通す" 0 "" "$(block bash '( git fetch && cd frontend && git commit -m "fix: the case where login fails" )')"
expect "&& のすぐあとに行の終わりの \\ があっても、丸括弧の途中の cd を通す" 0 "" "$(block bash "( git fetch &&\\
  git status && cd frontend )")"
expect "行の終わりの \\ でつながるヒアドキュメントの終わりを読み違えずに cd を止める" 2 "$MOVE" "$(block bash "cat <<EOF
a \\
EOF
(
EOF
cd frontend
cat <<EOF
b \\
EOF
)
EOF")"
expect "zsh のブロックで、コメントにならない # のあとの括弧にはさまれた cd を止める" 2 "$MOVE" "$(block zsh "( echo a # )
cd frontend
echo b # )")"
expect "計算式の中の # をコメントと読み違えずに cd を止める" 2 "$MOVE" "$(block bash "echo \$((16 #(1
))
cd frontend
echo \$((16 #1)
))")"
expect "case の選択肢の中の cd を止める" 2 "$MOVE" "$(block bash "( date ); case \$x in a)
cd frontend ;; esac; ( date )")"
expect "閉じた丸括弧のあとの cd を止める" 2 "$MOVE" "$(block bash '( git fetch ) && cd frontend && ( git status )')"
expect "丸括弧の中と外の両方にある cd を止める" 2 "$MOVE" "$(block bash '( git fetch && cd frontend ); cd backend')"
expect "二重引用符の中の括弧にはさまれた cd を止める" 2 "$MOVE" "$(block bash 'echo "("; cd frontend; echo ")"')"
expect "一重引用符の中の括弧にはさまれた cd を止める" 2 "$MOVE" "$(block bash "echo '('; cd frontend; echo ')'")"
expect "\\ の付いた括弧にはさまれた cd を止める" 2 "$MOVE" "$(block bash 'echo \(; cd frontend; echo \)')"
expect "コメントの中の括弧にはさまれた cd を止める" 2 "$MOVE" "$(block bash '# (
cd frontend
# )')"
expect "ヒアドキュメントの中の括弧にはさまれた cd を止める" 2 "$MOVE" "$(block bash 'cat <<EOF
(
EOF
cd frontend
cat <<EOF
)
EOF')"
expect "\${ } の中の括弧にはさまれた cd を止める" 2 "$MOVE" "$(block bash ": \${x#(}; cd frontend; : \${x%)}")"
expect "バッククォートの中の括弧にはさまれた cd を止める" 2 "$MOVE" "$(block bash "echo \"\`echo \"(\"\`\"; cd frontend; echo \"\`echo \")\"\`\"")"
expect "閉じていない丸括弧のあとの cd を止める" 2 "$MOVE" "$(block bash '( git fetch
cd frontend')"
expect "PowerShell の丸括弧の途中の cd を止める" 2 "$MOVE" "$(block powershell '(git fetch; cd frontend; git status)')"
expect "git -C を通す" 0 "" "$(block powershell 'git -C frontend status && git -C frontend pull')"
expect "cd を含む別の語を通す" 0 "" "$(block powershell 'abcd --cdrom; git log --format=%cd')"
expect "言語の名前の無いブロックの cd を見ない" 0 "" "$(block '' 'cd frontend')"
expect "引用の中のブロックを見ない" 0 "" "> $FENCE""powershell
> cd frontend
> $FENCE"
expect "文の中の cd を見ない" 0 "" "\`cd frontend\` は使いません。"
expect "stop_hook_active のときも場所の検査をする" 2 "$MOVE" "$(block powershell 'cd frontend')" true

echo "--- シェルのコードブロックの数"
expect "2つのシェルのブロックを止める" 2 "$SPLIT" "$(block powershell 'git fetch')

$(block powershell 'git status')"
expect "bash と PowerShell のブロックを合わせて数える" 2 "$SPLIT" "$(block bash 'git fetch')
$(block powershell 'git status')"
expect "シェルのブロック1つを通す" 0 "" "$(block powershell 'git fetch && git status')"
expect "スラッシュコマンドのブロックとシェルのブロック1つずつを通す" 0 "" "$(block '' '/clear')
$(block powershell 'git status')"
expect "言語の名前の無いブロック2つを通す" 0 "" "$(block '' '/clear')
$(block '' '/start #12')"
expect "stop_hook_active のときはブロックの数を見ない" 0 "" "$(block powershell 'git fetch')
$(block powershell 'git status')" true
expect "4つの柵で囲んだブロックの中の柵を数えない" 0 "" "$FENCE\`powershell
$(block powershell 'git fetch')
$FENCE\`"

echo "--- 入力"
expect "返事が無ければ通す" 0 "" ""
ERR=$(printf 'not json' | bash "$HOOK" 2>&1 >/dev/null)
CODE=$?
if [ "$CODE" = 0 ]; then
    pass=$((pass + 1))
    printf 'ok: JSON でない入力を通す\n'
else
    fail=$((fail + 1))
    printf 'FAIL: JSON でない入力を通す(終了コード %s)\n' "$CODE"
fi

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
