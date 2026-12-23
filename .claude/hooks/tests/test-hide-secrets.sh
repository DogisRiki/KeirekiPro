#!/bin/bash
# =====================================================================
# 開発用の秘密の値を会話に出さないフック(.claude/hooks/hide-secrets.pl)のテスト
#
# 実行: bash .claude/hooks/tests/test-hide-secrets.sh
# 一時フォルダに、見本の値を書いた本体のフォルダと worktree を作り、フックの入力の JSON を渡して確かめる。
# 前提: bash と perl(JSON::PP)。git は使わない。
# =====================================================================
set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/hide-secrets.pl"
SETTINGS="$(cd "$(dirname "$0")/../.." && pwd)/settings.json"
REL=docker/localstack/.env.local

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# フックは Windows ではドライブ文字の形のパスを受け取る
TMP_DIR=$(cd "$TMP" && { pwd -W 2>/dev/null || pwd -P; })
MAIN="$TMP_DIR/main repo"
WT="$MAIN/.claude/worktrees/one"

mkdir -p "$MAIN/.git/worktrees/one" "$MAIN/docker/localstack" "$MAIN/doc" "$WT/docker/localstack" "$WT/doc"
printf 'gitdir: %s\n' "$MAIN/.git/worktrees/one" >"$WT/.git"
printf '%s\n' "$WT/.git" >"$MAIN/.git/worktrees/one/gitdir"
cat >"$MAIN/$REL" <<'ENV'
# 見本の値
GOOGLE_CLIENT_ID=dummy-google-client-id
GOOGLE_CLIENT_SECRET="dummy/main+value=01"
GITHUB_CLIENT_SECRET=copied-from-example
SHORT_TOKEN=test
ENV
printf 'LOCALSTACK_AUTH_TOKEN=dummy-worktree-value-02 # 注釈\r\n' >"$WT/$REL"
printf 'GITHUB_CLIENT_SECRET=copied-from-example\n' >"$MAIN/$REL.example"

printf 'client_secret=dummy/main+value=01&code=1\n' >"$WT/doc/login.log"
printf 'hello\n' >"$WT/doc/safe.txt"

pass=0
fail=0
check() { # <テスト名> <0 なら合格>
    if [ "$2" -eq 0 ]; then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$1"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$1"
        printf '%s\n' "${out:-}" | sed 's/^/    /'
    fi
}

run_hook() { # 標準入力の JSON をフックに渡す。出力は $out、終了コードは $rc
    rc=0
    out=$(CLAUDE_PROJECT_DIR="${PROJECT:-$WT}" perl "$HOOK" 2>&1) || rc=$?
}

command_json() { # <道具の名前> <作業フォルダ> <コマンド>
    perl -MJSON::PP -e '
        my ($tool, $cwd, $command) = map { utf8::decode($_); $_ } @ARGV;
        print JSON::PP->new->utf8->encode({hook_event_name => "PreToolUse", tool_name => $tool, cwd => $cwd,
            tool_input => {command => $command}})' -- "$@"
}

quiet() { [ "$rc" -eq 0 ] && [ -z "$out" ]; } # 何も出さずに終わったか
masked() { [[ $rc -eq 0 && $out == *'[伏せた秘密の値]'* && $out != *dummy* ]]; }  # 値を残さずに伏せたか
leak_told() { [[ $rc -eq 0 && $out == *'"hookEventName":"PostToolUseFailure"'* && $out == *LOCALSTACK_AUTH_TOKEN* && $out == *所有者* && $out != *dummy* ]]; }

stops() { # <道具の名前> <コマンド> [<作業フォルダ>]
    run_hook < <(command_json "$1" "${3:-$WT}" "$2")
    [ "$rc" -eq 2 ] && [[ $out == *'コマンドを止めた'* ]]
    check "止める($1): $2" $?
}

passes() { # <道具の名前> <コマンド> [<作業フォルダ>]
    run_hook < <(command_json "$1" "${3:-$WT}" "$2")
    quiet
    check "通す($1): $2" $?
}

# --- 動かす前に止める ---
stops Bash "cat $REL"
stops Bash "ls; cat ./docker/../$REL | head"
stops Bash "cat \"$MAIN/$REL\""
stops Bash "head -3 docker/localstack/.env*"
stops Bash "cd docker && cat localstack/.env.local"
stops Bash "cat .env.local" "$WT/docker/localstack"
stops Bash "grep SECRET $REL; exit 3"
stops Bash "cat <$REL; exit 1"
stops Bash "cat < $REL"
stops Bash "cat $REL 2>/dev/null"
stops Bash "timeout 5 cat $REL"
stops Bash "env A=1 cat $REL"
stops Bash "xargs -n 1 cat $REL"
stops Bash "bash -c 'cd docker; cat localstack/.env.local'"
stops Bash "find docker -type f | xargs grep x"
stops Bash "find . -name '.env*' -exec cat {} +"
stops Bash "find docker -type f -print0 | xargs -0 -n 1 grep -n x"
stops Bash "grep -rn --exclude=.env.example x docker"
stops Bash "grep -rn --include='*.yaml' --include='.env*' x docker"
stops Bash "perl -pe 1 $REL; exit 1"
stops Bash "python -c 'print(open(\"$REL\").read())'; exit 1"
stops Bash "{ cat $REL; exit 1; }"
stops Bash "F=$REL; cat \"\$F\"; exit 1"
stops Bash "for f in $REL; do cat \$f; done"
stops Bash "<$REL cat"
stops Bash "git diff --no-index /dev/null $REL"
stops Bash "cat doc/login.log; exit 3"
stops Bash "tail -5 doc/*.log"
stops Bash "python -c 'print(1)' doc/login.log"
stops PowerShell "Get-Content doc\\login.log"
stops Monitor "tail -f doc/login.log"
stops Bash "FOO=1 sed -n 1p $REL"
stops Bash "grep -rn google docker/"
stops Bash "grep -rn -iE 'google|github' compose.yaml docker/"
stops Bash "grep --recursive x"
stops Bash "grep -nr x ."
stops Bash "grep -r -e x docker/*"
stops Bash "ls && grep -rn x '$MAIN'"
stops Bash "rg -uu x docker"
stops Monitor "grep -r x docker"
stops PowerShell "Get-Content docker\\localstack\\.env.local"
stops PowerShell "Get-ChildItem docker -Recurse | Select-String google"
stops PowerShell "gc '$MAIN/$REL'"

passes Bash "cat $REL.example"
passes Bash "cat $REL.example > $REL"
passes Bash "sort doc/a >>$REL"
passes Bash "grep -rn docker doc/ 2> /dev/null"
passes Bash "ls -l $REL doc/login.log && wc -l doc/login.log"
passes Bash "test -f $REL && rm doc/login.log"
passes Bash "cat doc/safe.txt; grep -n x doc/safe.txt"
passes Bash "grep -rn $REL doc/safe.txt"
passes Bash "python -c 'print(open(\"$REL.example\").read())'"
passes Bash "find docker -type f"
passes Bash "find docker -name '*.yaml' | xargs grep x"
passes Bash "find docker -type f ! -name '.env*' -exec grep x {} +"
passes Bash "find doc -type f | xargs cat"
passes Bash "timeout 5 bash -c 'ls docker'"
passes Bash "grep -rn docker doc/"
passes Bash "grep -rn --exclude='.env*' x docker"
passes Bash "grep -rn --include='*.yaml' x ."
passes Bash "git grep -n .env.local"
passes Bash "grep -rn .env.local doc"
passes Bash "bash .claude/scripts/parallel/check-oidc.sh $REL 8080"
passes Bash "cp '$MAIN/$REL' $REL"
passes Bash "rg x docker"
passes Bash "cd doc && grep -rn x ."
passes Bash "echo 'grep -r x docker; cat $REL'"
passes Bash $'cat > doc/a.md <<\'E\'\ngrep -r x docker\nE\nls'
passes PowerShell "Get-ChildItem docker -Recurse"
passes PowerShell "Get-Content doc\\a.md"

# --- Monitor の途中の出力を伏せる ---
run_hook < <(command_json Monitor "$WT" "echo 'token=dummy-worktree-value-02'; echo \"it's 日本語\" >&2; exit 4")
rewritten=$(perl -MJSON::PP -e '
    my $i = decode_json($ARGV[0])->{hookSpecificOutput}{updatedInput};
    print JSON::PP->new->utf8->allow_nonref->encode($i->{command}) =~ s/\A"|"\z//gr =~ s/\\(["\\n])/$1 eq "n" ? "\n" : $1/ger' -- "$out")
rc=0
out=$(bash -c "$rewritten") || rc=$?
filtered() { [[ $rc -eq 4 && $out == $'token=[伏せた秘密の値]\nit\'s 日本語' ]]; }
filtered
check "Monitor のコマンドの出力の値を伏せ、終了コードを変えない" $?

# --- 出力を伏せる ---
post() { # <出力の JSON>
    run_hook <<<"{\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Bash\",\"tool_response\":$1}"
}
# 返した JSON の updatedToolOutput が、期待する JSON と同じか
output_is() { # <期待する JSON>
    perl -MJSON::PP -e '
        my $j = JSON::PP->new->utf8->canonical->allow_nonref;
        my $got = eval { $j->decode($ARGV[0])->{hookSpecificOutput} } or exit 1;
        exit 1 unless $got->{hookEventName} eq "PostToolUse" && $got->{additionalContext};
        exit($j->encode($got->{updatedToolOutput}) eq $j->encode($j->decode($ARGV[1])) ? 0 : 1)' -- "$out" "$1"
}

post '{"stdout":"日本語 A=dummy/main+value=01\nB=dummy-worktree-value-02","stderr":"","interrupted":false,"n":3}'
output_is '{"stdout":"日本語 A=[伏せた秘密の値]\nB=[伏せた秘密の値]","stderr":"","interrupted":false,"n":3}'
check "本体と worktree の値を伏せ、ほかの欄を変えない" $?
masked
check "返す JSON に値を残さない" $?

post '{"type":"text","file":{"content":"x dummy-worktree-value-02 y","numLines":1}}'
output_is '{"type":"text","file":{"content":"x [伏せた秘密の値] y","numLines":1}}'
check "入れ子の欄の値を伏せる" $?

post '[{"type":"text","text":"dummy-worktree-value-02"}]'
output_is '[{"type":"text","text":"[伏せた秘密の値]"}]'
check "配列の出力の値を伏せる" $?

post '"dummy-worktree-value-02"'
output_is '"[伏せた秘密の値]"'
check "文字列だけの出力の値を伏せる" $?

PROJECT=$MAIN post '{"stdout":"dummy-worktree-value-02"}'
output_is '{"stdout":"[伏せた秘密の値]"}'
check "本体のフォルダの会話でも、worktree の値を伏せる" $?

post '{"stdout":"dummy-google-client-id copied-from-example test"}'
quiet
check "ID と、見本のファイルにある値と、短い値は伏せない" $?

run_hook <<<'{"hook_event_name":"PostToolUse","tool_input":{"command":"dummy-worktree-value-02"},"tool_response":{"stdout":"ok"}}'
quiet
check "出力に値が無ければ、出力を変えない" $?

post '{"hook_event_name":"PreToolUse","stdout":"dummy-worktree-value-02"}'
masked
check "出力の中にフックの入力の見本があっても、値を伏せる" $?

# --- 失敗した道具 ---
run_hook <<<'{"hook_event_name":"PostToolUseFailure","tool_name":"Bash","error":"Exit code 3\ndummy-worktree-value-02"}'
leak_told
check "失敗した道具の出力に値が出たら、項目の名前を添えて知らせる" $?

run_hook <<<'{"hook_event_name":"PostToolUseFailure","tool_name":"Bash","error":"Exit code 3"}'
quiet
check "失敗した道具の出力に値が無ければ、何も出さない" $?

# --- 道具を止めない場合 ---
run_hook <<<'{"hook_event_name":"PostToolUse","tool_response":"dummy-worktree-value-02'
quiet
check "入力を読めないときは、何も出さない" $?

mkdir -p "$TMP_DIR/empty"
PROJECT="$TMP_DIR/empty" run_hook < <(command_json Bash "$TMP_DIR/empty" "grep -r x .")
quiet
check ".env.local が無いリポジトリでは、何も止めない" $?

# --- 会話の設定 ---
out=$(perl -MJSON::PP -e '
    local $/;
    open my $fh, "<", $ARGV[0] or die;
    my $s = decode_json(<$fh>);
    my %want = (PreToolUse => "Bash|PowerShell|Monitor", PostToolUse => "*", PostToolUseFailure => "*");
    for my $event (sort keys %want) {
        my $n = grep { my $g = $_; ($g->{matcher} // "") eq $want{$event}
            && grep { $_->{command} =~ /hide-secrets\.pl/ && !$_->{async} } @{ $g->{hooks} } } @{ $s->{hooks}{$event} || [] };
        print "$event の登録が無い\n" unless $n;
    }
    print "Read の禁止が無い\n" unless grep { $_ eq "Read(//**/.env.local)" } @{ $s->{permissions}{deny} };
' -- "$SETTINGS")
[ -z "$out" ]
check "会話の設定が、フックと読み取りの禁止を登録している" $?

printf '合格 %d 件、失敗 %d 件\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
