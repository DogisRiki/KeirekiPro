#!/bin/bash
# =====================================================================
# 開発用の秘密の値を会話に出さないフック(.claude/hooks/hide-secrets.pl)のテスト
#
# 実行: bash .claude/hooks/tests/test-hide-secrets.sh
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

command_json() {
    perl -MJSON::PP -e '
        my ($tool, $cwd, $command) = map { utf8::decode($_); $_ } @ARGV;
        print JSON::PP->new->utf8->encode({hook_event_name => "PreToolUse", tool_name => $tool, cwd => $cwd,
            tool_input => {command => $command}})' -- "$@"
}

quiet() { [ "$rc" -eq 0 ] && [ -z "$out" ]; }
masked() { [[ $rc -eq 0 && $out == *'[伏せた秘密の値]'* && $out != *dummy* ]]; }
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

# 1行に「道具の名前|コマンド」を書いた一覧を標準入力から読む。@REL@ は .env.local のパスに置き換える
each() { # <stops か passes>
    local tool command
    while IFS='|' read -r tool command; do
        "$1" "$tool" "${command//@REL@/$REL}"
    done
}

each stops <<'CASES'
Bash|echo "$(cat @REL@)"; exit 1
Bash|echo "`cat @REL@`"; exit 1
Bash|echo `cat @REL@`; exit 1
Bash|echo "$(<@REL@)"; exit 1
Bash|echo $(<@REL@); exit 1
Bash|printf '%s' "$(head -3 @REL@)"
Bash|echo "a $(echo "b $(cat @REL@)")"
Bash|echo "$(echo `cat @REL@`)"
Bash|echo "${X:-$(cat @REL@)}"
Bash|cat ${X:-@REL@}
Bash|[ "$(cat @REL@)" = x ]
Bash|X=$(<@REL@); echo "$X"; exit 1
Bash|cat <<<"$(cat @REL@)"
Bash|cat docker/localstack/.env.loca[l]
Bash|cat docker/localstack/.env.loca[!x]
Bash|cat docker/localstack/.env.loca[[:alpha:]]
Bash|cat docker/localstack/{.env.local,x}
Bash|cat docker/{x,localstack}/.env.local
Bash|cat docker/localstack/.env.{x,{l,L}ocal}
Bash|cat docker/localstack/.env.loca\l
Bash|cat $'docker/localstack/.env.local'
Bash|cat<@REL@
Bash|exec 3<@REL@; cat <&3
Bash|cat $PWD/@REL@
Bash|cat "$(pwd)/@REL@"
Bash|cat "$(git rev-parse --show-toplevel)/@REL@"
Bash|cat "$UNKNOWN/@REL@"
Bash|D=$(pwd)/docker/localstack/; cat "${D}.env.local"
Bash|export F=@REL@; cat "$F"
Bash|F="doc/safe.txt @REL@"; cat $F
Bash|(cd docker/localstack && ls); cat @REL@
Bash|(cd doc && ls); grep -rn x docker
Bash|cd nothing; cat @REL@
Bash|cd doc; cd -; grep -rn x docker
Bash|cp @REL@ /dev/stdout
Bash|cp doc/login.log /dev/stderr
Bash|cp @REL@ /proc/self/fd/1
Bash|cp @REL@ doc/copy; cat doc/copy
Bash|cp -t doc @REL@; cat doc/.env.local
Bash|cp -r docker/localstack doc/all; cat doc/all/.env.local
Bash|T=$(mktemp); cp @REL@ "$T"; cat "$T"
Bash|ln @REL@ doc/hard; cat doc/hard
Bash|docker run --rm --env-file @REL@ alpine env
Bash|docker run --rm --env-file=@REL@ alpine env
Bash|docker run --rm -v "$PWD:/w" alpine sh -c 'cat /w/docker/localstack/.env.loca[l]'
Bash|docker run --rm -v "$PWD/@REL@:/x" alpine cat /x
Bash|docker run --rm -i alpine cat <@REL@
Bash|echo $(case x in x) cat @REL@;; esac)
Bash|echo "$(case x in x) cat @REL@;; esac)"
Bash|xargs echo <@REL@
Bash|docker --context default compose config
Bash|docker container exec keirekipro-localstack-1 env
Bash|docker compose config
Bash|docker compose -f compose.yaml config | grep -n localstack
Bash|docker inspect keirekipro-localstack-1
Bash|docker inspect -f '{{json .Config}}' keirekipro-localstack-1
Bash|docker compose exec -T localstack env
Bash|docker compose exec localstack sh -c 'printenv | sort'
Bash|git config -f @REL@ -l
Bash|git -C docker/localstack config --file=.env.local -l
Bash|git stripspace <@REL@
Bash|git grep --no-index x docker
Bash|git grep --untracked --no-exclude-standard x
Bash|git diff --no-index doc docker/localstack
Bash|cp @REL@ doc/copy; python -c 'print(open("doc/copy").read())'
Bash|find docker -name '.env*' -exec cp {} /dev/stdout \;
Bash|xargs --arg-file=@REL@ echo
Bash|eval cat <@REL@
Bash|x='a}'; echo "${x%"}"}"; cat @REL@; echo "a"
Bash|x='a}'; echo ${x%'}'}; cat @REL@; echo 'a'
Bash|docker inspect -f '{{index .Config "Env"}}' keirekipro-localstack-1
Bash|git update-index --add @REL@; git diff --cached
Bash|git stash -a; git stash show -p
Bash|git diff /etc/hosts @REL@
Bash|git diff /etc docker/localstack
Bash|git add -f @REL@; git diff --cached
Bash|git add --pathspec-from-file=@REL@
Bash|git check-attr --stdin text <@REL@
Bash|D=$(mktemp -d); cp @REL@ "$D/copy"; cat "$D"/*
Bash|cat {$PWD/@REL@,doc/safe.txt}
Bash|cat {doc/safe.txt,{x,$PWD/docker/localstack}/.env.local}
Bash|diff -r doc docker/localstack
Bash|dd if=@REL@
Bash|sed 'r @REL@' doc/safe.txt
Bash|awk 'BEGIN{while((getline l<"@REL@")>0) print l}'
Bash|file -f @REL@
Bash|wc --files0-from=@REL@
Bash|echo @REL@ | xargs cat
Bash|find docker -type f | xargs cat
Bash|find docker -type f | xargs -I{} sh -c 'cat {}'
Bash|eval "cat @REL@"
Bash|trap 'cat @REL@' EXIT
Bash|bash <<<'cat @REL@'
Bash|bash -x @REL@
Bash|bash -v <@REL@
Bash|A=(@REL@); cat "${A[0]}"
PowerShell|"$(Get-Content docker\localstack\.env.local)"
PowerShell|gc docker\localstack\.env.loca[l]
PowerShell|gc "$PWD\docker\localstack\.env.local"
PowerShell|gc docker\localstack\.env.lo`cal
PowerShell|gc doc\a.md,docker\localstack\.env.local
PowerShell|1 | ForEach-Object {gc docker\localstack\.env.local}
PowerShell|gci docker\localstack\.env.local | gc
PowerShell|Copy-Item docker\localstack\.env.local doc\c.txt; gc doc\c.txt
PowerShell|[IO.File]::ReadAllText('docker/localstack/.env.local')
PowerShell|<# x #> Get-Content docker\localstack\.env.local
PowerShell|$F='docker/localstack/.env.local'; gc $F
PowerShell|Copy-Item -Destination doc\c.txt docker\localstack\.env.local; gc doc\c.txt
PowerShell|& 'C:/Program Files/Git/usr/bin/find.exe' docker -type f -exec /usr/bin/cat '{}' +
CASES
# \105 は E である。このファイルのヒアドキュメントの始まりと区別するために、E と書かない
stops Bash $'cat <<\105\na \'b\nE; echo $(cat docker/localstack/.env.local)'
stops PowerShell $'$x = @\'\nit\'s\n\'@\nGet-Content docker\\localstack\\.env.local; echo \'x\''
stops Bash $'cat <<\105\n$(cat docker/localstack/.env.local)\nE'
stops Bash $'cat <<-\105\n\t`cat docker/localstack/.env.local`\n\tE'
stops Bash $'bash <<\'E\'\ncat docker/localstack/.env.local\nE'
stops Bash $'python - <<\'E\'\nprint(open("docker/localstack/.env.local").read())\nE'
stops Bash $'cat docker/localstack/\\\n.env.local'
stops Bash $'ls # don\'t\ncat docker/localstack/.env.local\necho \'x\''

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

each passes <<'CASES'
Bash|echo "$(git rev-parse HEAD)" "`date`"
Bash|echo "$(cat @REL@.example)"
Bash|echo '$(cat @REL@)' "\$(cat @REL@)"
Bash|echo $((1<<2)) "$((3 + 4))"
Bash|cat doc/[a-z]afe.txt doc/{safe.txt,a.md}
Bash|cat "$PWD/@REL@.example" "$UNKNOWN" "$UNKNOWN"/*
Bash|cat frontend/.env.local "$UNKNOWN/frontend/.env.local"
Bash|env PATH="$X:$PATH" bash doc/a.sh; ls "$X-$Y"
Bash|if [[ -f "$PWD/@REL@" ]]; then echo ok; fi
Bash|(cd doc && grep -rn x .); cd doc && grep -rn x .
Bash|cp @REL@ doc/copy && ls doc && cat doc/safe.txt
Bash|docker compose --env-file .env up -d localstack
Bash|docker compose --env-file @REL@ up -d
Bash|cp @REL@.example @REL@ && cat @REL@.example
Bash|cp doc/safe.txt doc/b.txt; python -c 'print(open("doc/b.txt").read())'
Bash|cd doc && git diff ../docker
Bash|docker inspect --format '{{json .State.Health}}' keirekipro-localstack-1
Bash|docker image inspect localstack/localstack
Bash|echo "${x:-it's}" "${x#a}"; ls 'b'
Bash|git diff HEAD -- docker
Bash|git diff "$BASE" docker
Bash|git add docker doc/safe.txt
Bash|grep -rn --exclude={.env.local,x} x docker
PowerShell|<# Get-Content docker\localstack\.env.local #> Get-Date
Bash|docker compose config --services
Bash|echo "$(case x in x) cat doc/safe.txt;; esac)" "@REL@"
Bash|xargs echo <doc/safe.txt
Bash|docker inspect -f '{{.State.Status}}' keirekipro-localstack-1
Bash|docker inspect keirekipro-db-1
Bash|docker compose exec -T -e A=1 localstack awslocal s3 ls
Bash|docker compose exec backend env
Bash|docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'grep -o ".*" /w/doc/safe.txt'
Bash|git check-ignore -v @REL@ && git ls-files @REL@ && git status -- @REL@
Bash|git -C "$PWD" log --oneline -3 -- docker
Bash|git diff --no-index doc "$X/doc"
Bash|git grep --no-index x doc
Bash|gh pr create --title x --body "本文 @REL@ の説明"
Bash|sed -i 's/.env.local/x/' doc/safe.txt
Bash|diff -r doc doc
Bash|ls doc | xargs cat; echo doc/safe.txt | xargs cat
Bash|cat doc/safe.txt 2>&1 | tail -5 >&2
Bash|ls # cat @REL@
PowerShell|Test-Path docker\localstack\.env.local
PowerShell|Copy-Item docker\localstack\.env.local doc\c.txt
PowerShell|Write-Output "a $(Get-Date)" | Select-String x
CASES
passes Bash $'cat >doc/a.md <<\'E\'\n$(cat docker/localstack/.env.local)\nE'
passes Bash $'cat >doc/a.md <<\105\ncat docker/localstack/.env.local $(date)\nE'

run_hook < <(command_json Monitor "$WT" "echo 'token=dummy-worktree-value-02'; echo \"it's 日本語\" >&2; exit 4")
rewritten=$(perl -MJSON::PP -e '
    my $i = decode_json($ARGV[0])->{hookSpecificOutput}{updatedInput};
    print JSON::PP->new->utf8->allow_nonref->encode($i->{command}) =~ s/\A"|"\z//gr =~ s/\\(["\\n])/$1 eq "n" ? "\n" : $1/ger' -- "$out")
rc=0
out=$(bash -c "$rewritten") || rc=$?
filtered() { [[ $rc -eq 4 && $out == $'token=[伏せた秘密の値]\nit\'s 日本語' ]]; }
filtered
check "Monitor のコマンドの出力の値を伏せ、終了コードを変えない" $?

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

run_hook <<<'{"hook_event_name":"PostToolUseFailure","tool_name":"Bash","error":"Exit code 3\ndummy-worktree-value-02"}'
leak_told
check "失敗した道具の出力に値が出たら、項目の名前を添えて知らせる" $?

run_hook <<<'{"hook_event_name":"PostToolUseFailure","tool_name":"Bash","error":"Exit code 3"}'
quiet
check "失敗した道具の出力に値が無ければ、何も出さない" $?

run_hook <<<'{"hook_event_name":"PostToolUse","tool_response":"dummy-worktree-value-02'
quiet
check "入力を読めないときは、何も出さない" $?

mkdir -p "$TMP_DIR/empty"
PROJECT="$TMP_DIR/empty" run_hook < <(command_json Bash "$TMP_DIR/empty" "grep -r x .")
quiet
check ".env.local が無いリポジトリでは、何も止めない" $?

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
