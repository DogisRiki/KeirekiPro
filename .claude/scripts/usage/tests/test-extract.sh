#!/bin/bash
# =====================================================================
# extract.pl(会話の記録から数と名前だけを抜き出す部品)のテスト
#
# 実行: bash .claude/scripts/usage/tests/test-extract.sh
# HOME を一時フォルダに替え、その下の .claude/projects に作り物の会話の記録を置いて、
# extract.pl --all を呼ぶ。本物の会話の記録と本物の記録の置き場所は読まず、書かない。
# 一時的な git のリポジトリ(本体)と worktree を作り、git worktree list の見分けに使う。
# Windows の場所の見分けは、git worktree list だけを差し替える偽物の git で確かめる。
# 前提: bash・perl(JSON::PP)・git。
# =====================================================================
set -u

EXTRACT="$(cd "$(dirname "$0")/.." && pwd)/extract.pl"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git が返すパス(Windows では C:/...)と同じ形で比べられるようにする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# Windows の Git Bash では USERPROFILE も記録の置き場所の候補になるので、両方を替える
HOME="$WORK/home"
USERPROFILE="$HOME"
# デスクトップアプリの手元の記録の置き場所の候補も、本物を読まないように替える
LOCALAPPDATA="$HOME/AppData/Local"
export HOME USERPROFILE LOCALAPPDATA
PROJ="$HOME/.claude/projects"
mkdir -p "$PROJ"

pass=0
failn=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
ng() { failn=$((failn + 1)); printf 'NG   %s\n' "$1"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1 (want [$3] got [$2])"; fi; }

# JSON のファイルの欄の値を1つ読む。$1 はファイル、$2 は欄の名前
jfile() {
    perl -MJSON::PP -e 'local $/; open my $f, "<", $ARGV[1] or do { print "nofile"; exit }; my $d = JSON::PP->new->utf8->decode(<$f>); my $v = $d->{$ARGV[0]}; print defined $v ? $v : "undef"' "$2" "$1"
}
# 抜き出した記録の、k が $2 の行の数。ファイルが無ければ nofile
kcount() {
    [ -f "$1" ] || { printf 'nofile'; return; }
    perl -MJSON::PP -ne 'BEGIN { $want = shift; $n = 0 } my $d = eval { decode_json($_) }; $n++ if $d && ($d->{k} // "") eq $want; END { print $n }' "$2" <"$1"
}
fsize() { perl -e 'print -s $ARGV[0]' "$1"; }
# 抜き出した記録の、k が $2 の行のうち $3 番目(1から)の行の、欄 $4 の値。真偽は true か false
kfield() {
    [ -f "$1" ] || { printf 'nofile'; return; }
    perl -MJSON::PP -ne 'BEGIN { ($want, $nth, $field) = splice @ARGV, 0, 3; $i = 0; binmode STDOUT, ":utf8" } my $d = eval { decode_json($_) } or next; next unless ($d->{k} // "") eq $want; next unless ++$i == $nth; my $v = $d->{$field}; print !defined $v ? "undef" : JSON::PP::is_bool($v) ? ($v ? "true" : "false") : $v; END { print "noline" if $i < $nth }' "$2" "$3" "$4" <"$1"
}

# 抜き出した記録の、k が $2 の行の欄 $3 の値を、行の順に , でつなぐ。欄の無い行は undef
kall() {
    [ -f "$1" ] || { printf 'nofile'; return; }
    perl -MJSON::PP -ne 'BEGIN { ($want, $field) = splice @ARGV, 0, 2; binmode STDOUT, ":utf8" } my $d = eval { decode_json($_) } or next; next unless ($d->{k} // "") eq $want; my $v = $d->{$field}; push @v, !exists $d->{$field} ? "undef" : !defined $v ? "null" : JSON::PP::is_bool($v) ? ($v ? "true" : "false") : $v; END { print join ",", @v }' "$2" "$3" <"$1"
}

# 作り物の会話の記録を書く: mkrec <ファイル> <cwd> <cwd の無い行の数>
# 最初に cwd の無い行を置き、cwd を持つ user の行と assistant の行を続ける
mkrec() {
    mkdir -p "$(dirname "$1")"
    perl -MJSON::PP -e '
        my ($file, $cwd, $n) = @ARGV;
        utf8::decode($cwd);
        my $j = JSON::PP->new->utf8->canonical;
        (my $sid = $file) =~ s{.*/}{}; $sid =~ s{\.jsonl$}{};
        open my $f, ">", $file or die "$file: $!";
        print $f $j->encode({type => "permission-mode", permissionMode => "default", sessionId => $sid}), "\n" for 1 .. $n;
        print $f $j->encode({type => "user", cwd => $cwd, sessionId => $sid, timestamp => "2026-10-26T00:00:00.000Z", message => {role => "user", content => "hi"}}), "\n";
        print $f $j->encode({type => "assistant", cwd => $cwd, sessionId => $sid, timestamp => "2026-10-26T00:00:01.000Z", message => {id => "m1", model => "claude-opus-5-5", content => [], usage => {input_tokens => 1, output_tokens => 1}}}), "\n";
    ' "$1" "$2" "$3"
}
# 行を足す: addline <ファイル> <行>(改行を付ける)
addline() { printf '%s\n' "$2" >>"$1"; }

REPO="$WORK/repo"
git init -q "$REPO"
git -C "$REPO" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
OUTWT="$WORK/outside-wt"
git -C "$REPO" worktree add -q -b wt1 "$OUTWT" 2>/dev/null
OUTWT=$(git -C "$REPO" worktree list --porcelain | sed -n 's/^worktree //p' | grep -v "^$REPO\$" | head -n 1)

STATE="$WORK/state"
EX="$STATE/extract"
run_all() { perl "$EXTRACT" --state "$STATE" --all --skip-locked --repo "$REPO"; }

D="$PROJ/proj-a"
mkrec "$D/s-main.jsonl" "$REPO" 3
mkrec "$D/s-sub.jsonl" "$REPO/frontend/src" 0
mkrec "$D/s-outwt.jsonl" "$OUTWT" 2
mkrec "$D/s-gone.jsonl" "$REPO/.claude/worktrees/gone-worktree" 1
mkrec "$PROJ/proj-b/s-other.jsonl" "$WORK/other" 0
mkrec "$PROJ/proj-b/s-prefix.jsonl" "${REPO}-other" 0
# 最初の cwd は外で、あとの行の cwd が本体のもの: 最初の cwd で決まるので抜き出さない
mkrec "$PROJ/proj-b/s-later.jsonl" "$WORK/other" 0
addline "$PROJ/proj-b/s-later.jsonl" "{\"type\":\"user\",\"cwd\":\"$REPO\",\"sessionId\":\"s-later\"}"
# cwd の行が1つも無い記録は、まだ見分けられないので抜き出さない
mkdir -p "$PROJ/proj-c"
addline "$PROJ/proj-c/s-nocwd.jsonl" '{"type":"permission-mode","permissionMode":"default"}'
mkrec "$D/s-main/subagents/agent-a1.jsonl" "$REPO" 0

printf '== このリポジトリの会話の見分け方\n'
run_all
check "--all は 0 で終わる" "$?" "0"
check "最初の数行に cwd が無い記録を、cwd を持つ最初の行で見分ける" "$(kcount "$EX/s-main.jsonl" meta)" "1"
check "meta の行の session" "$(perl -MJSON::PP -ne 'my $d = decode_json($_); print $d->{session} if $d->{k} eq "meta"' "$EX/s-main.jsonl")" "s-main"
check "本体の作業フォルダの下の cwd の記録を抜き出す" "$(kcount "$EX/s-sub.jsonl" meta)" "1"
check "git worktree list に載った本体の外の worktree の記録を抜き出す" "$(kcount "$EX/s-outwt.jsonl" meta)" "1"
check "git worktree list に無い .claude/worktrees/<名前> の記録を抜き出す" "$(kcount "$EX/s-gone.jsonl" meta)" "1"
check "ほかの作業フォルダの記録を抜き出さない" "$(kcount "$EX/s-other.jsonl" meta)" "nofile"
check "本体の名前を頭に持つだけの別のフォルダの記録を抜き出さない" "$(kcount "$EX/s-prefix.jsonl" meta)" "nofile"
check "あとの行だけ cwd が本体の記録を抜き出さない" "$(kcount "$EX/s-later.jsonl" meta)" "nofile"
check "cwd の行が無い記録を抜き出さない" "$(kcount "$EX/s-nocwd.jsonl" meta)" "nofile"
check "見分けなかった記録に .pos を作らない" "$( [ -e "$EX/s-other.pos" ] && echo yes || echo no)" "no"
check "補助役の記録を本体の会話として読まず、本体の会話の記録の鍵の下で読む" "$( [ -e "$EX/agent-a1.pos" ] && echo yes || echo no)/$(kcount "$EX/s-main.agent-a1.jsonl" meta)" "no/1"
check ".pos の offset が記録の大きさ" "$(jfile "$EX/s-main.pos" offset)" "$(fsize "$D/s-main.jsonl")"
check ".pos の size が記録の大きさ" "$(jfile "$EX/s-main.pos" size)" "$(fsize "$D/s-main.jsonl")"
check ".pos の skipped が 0" "$(jfile "$EX/s-main.pos" skipped)" "0"
VER=$(jfile "$EX/s-main.pos" version)
check ".pos が版の番号を持つ" "$( [ "$VER" != undef ] && [ -n "$VER" ] && echo yes || echo no)" "yes"

printf '== Windows の区切りと大文字と小文字\n'
# 偽物の git: worktree list だけに、Windows の Git が返す / 区切りの場所で答える
mkdir -p "$TMP_ROOT/gitbin"
cat >"$TMP_ROOT/gitbin/git" <<'EOF'
#!/usr/bin/env bash
for a in "$@"; do
    if [ "$a" = worktree ]; then
        printf 'worktree C:/Users/T/Repo\nHEAD 0000000000000000000000000000000000000000\nbranch refs/heads/main\n\n'
        printf 'worktree D:/wt/Outside\nHEAD 0000000000000000000000000000000000000000\nbranch refs/heads/x\n'
        exit 0
    fi
done
echo "fatal: fake git" >&2
exit 1
EOF
chmod +x "$TMP_ROOT/gitbin/git"
WSTATE="$WORK/wstate"
WP="$WORK/whome/.claude/projects/C--Users-T-Repo"
mkrec "$WP/w-main.jsonl" 'C:\Users\T\REPO\src' 3
mkrec "$WP/w-outwt.jsonl" 'd:\WT\outside' 2
mkrec "$WP/w-outwt-not.jsonl" 'D:\wt\Outside-not' 0
mkrec "$WP/w-prefix.jsonl" 'C:\Users\T\Repository' 0
mkrec "$WP/w-gone.jsonl" 'c:\users\t\repo\.claude\worktrees\gone' 1
HOME="$WORK/whome" USERPROFILE="$WORK/whome" PATH="$TMP_ROOT/gitbin:$PATH" \
    perl "$EXTRACT" --state "$WSTATE" --all --wait --repo 'C:/Users/T/Repo'
check "--all --wait は 0 で終わる" "$?" "0"
check "\\ で区切り大文字の違う cwd を、/ で区切った本体と同じ作業フォルダと見分ける" "$(kcount "$WSTATE/extract/w-main.jsonl" meta)" "1"
check "\\ で区切った cwd を、git worktree list の / で区切った worktree と見分ける" "$(kcount "$WSTATE/extract/w-outwt.jsonl" meta)" "1"
check "Windows の場所でも、worktree の名前を頭に持つだけのフォルダを抜き出さない" "$(kcount "$WSTATE/extract/w-outwt-not.jsonl" meta)" "nofile"
check "Windows の場所でも、本体の名前を頭に持つだけのフォルダを抜き出さない" "$(kcount "$WSTATE/extract/w-prefix.jsonl" meta)" "nofile"
check "Windows の場所の、消した worktree の記録を抜き出す" "$(kcount "$WSTATE/extract/w-gone.jsonl" meta)" "1"

printf '== 本体の場所の文字と、記録の置き場所の候補\n'
mkdir -p "$TMP_ROOT/failgit"
printf '#!/usr/bin/env bash\nexit 1\n' >"$TMP_ROOT/failgit/git"
chmod +x "$TMP_ROOT/failgit/git"
JA_REPO="$WORK/リポジトリ"
mkrec "$WORK/jhome/.claude/projects/j/j-main.jsonl" "$JA_REPO/src" 0
HOME="$WORK/jhome" USERPROFILE="$WORK/jhome" PATH="$TMP_ROOT/failgit:$PATH" \
    perl "$EXTRACT" --state "$WORK/jstate" --all --wait --repo "$JA_REPO" 2>/dev/null
check "git worktree list に失敗しても 0 で終わる" "$?" "0"
check "日本語を含む本体の作業フォルダの下の cwd の記録を抜き出す" "$(kcount "$WORK/jstate/extract/j-main.jsonl" meta)" "1"
case "$(perl -e 'print $^O')" in msys | cygwin) IS_WIN=1 ;; *) IS_WIN=0 ;; esac
if [ "$IS_WIN" = 1 ]; then
    mkrec "$WORK/uprofile/.claude/projects/u/u-main.jsonl" "$REPO" 0
    mkdir -p "$WORK/uhome"
    HOME="$WORK/uhome" USERPROFILE="$WORK/uprofile" perl "$EXTRACT" --state "$WORK/ustate" --all --wait --repo "$REPO"
    check "Windows では USERPROFILE の下の会話の記録も読む" "$(kcount "$WORK/ustate/extract/u-main.jsonl" meta)" "1"
fi

printf '== 2回続けて呼ぶ・ファイルが短くなる\n'
addline "$D/s-main.jsonl" '{"type":"user","sessionId":"s-main","message":{"role":"user","content":"more"}}'
run_all
check "2回目も 0 で終わる" "$?" "0"
check "2回続けて呼んでも meta の行が重ならない" "$(kcount "$EX/s-main.jsonl" meta)" "1"
check "2回目は足した行の終わりまで読む" "$(jfile "$EX/s-main.pos" offset)" "$(fsize "$D/s-main.jsonl")"
run_all
check "足した行が無い3回目でも meta の行が重ならない" "$(kcount "$EX/s-main.jsonl" meta)" "1"
addline "$EX/s-main.jsonl" '{"k":"keep"}'
addline "$D/s-main.jsonl" '{"type":"user","sessionId":"s-main","message":{"role":"user","content":"more2"}}'
run_all
check "続きを読むときは、前に抜き出した記録を消さずに書き足す" "$(kcount "$EX/s-main.jsonl" keep)/$(kcount "$EX/s-main.jsonl" meta)" "1/1"
# 書きかけの最後の行を残して読み、記録を読んだところより後ろで短くする: 前の size より小さいので読み直す
mkrec "$D/s-shrink.jsonl" "$REPO" 0
printf '%s' '{"type":"user","sessionId":"s-shrink","mess' >>"$D/s-shrink.jsonl"
run_all
SHRINK_OFF=$(jfile "$EX/s-shrink.pos" offset)
addline "$EX/s-shrink.jsonl" '{"k":"marker"}'
mkrec "$D/s-shrink.jsonl" "$REPO" 0
printf '%s' '{"t' >>"$D/s-shrink.jsonl"
check "(前提)短くした記録も、前に読んだところより大きい" "$( [ "$(fsize "$D/s-shrink.jsonl")" -gt "$SHRINK_OFF" ] && echo yes || echo no)" "yes"
run_all
check "前の size より小さくなった記録を最初から読み直す" "$(kcount "$EX/s-shrink.jsonl" marker)/$(kcount "$EX/s-shrink.jsonl" meta)" "0/1"
addline "$EX/s-main.jsonl" '{"k":"marker"}'
mkrec "$D/s-main.jsonl" "$REPO" 0
run_all
check "短くなった記録を最初から読み直し、前に抜き出した記録を消す" "$(kcount "$EX/s-main.jsonl" marker)" "0"
check "読み直したあとの meta の行は1つ" "$(kcount "$EX/s-main.jsonl" meta)" "1"
check "読み直したあとの offset は短くなった記録の大きさ" "$(jfile "$EX/s-main.pos" offset)" "$(fsize "$D/s-main.jsonl")"
check "読み直したあとの size は短くなった記録の大きさ" "$(jfile "$EX/s-main.pos" size)" "$(fsize "$D/s-main.jsonl")"

printf '== 壊れた行\n'
mkrec "$D/s-broken.jsonl" "$REPO" 0
addline "$D/s-broken.jsonl" '{"type":"user", broken'
addline "$D/s-broken.jsonl" 'not json at all'
addline "$D/s-broken.jsonl" '[1,2,3]'
addline "$D/s-broken.jsonl" '{"type":"user","sessionId":"s-broken"}'
# 最後の行は書きかけ(改行が無い): まだ読まない
PART='{"type":"user","sessi'
printf '%s' "$PART" >>"$D/s-broken.jsonl"
run_all
check "壊れた行があっても 0 で終わる" "$?" "0"
check "壊れた行と知らない形の行の数を .pos に残す" "$(jfile "$EX/s-broken.pos" skipped)" "3"
check "書きかけの最後の行の手前で止まる" "$(jfile "$EX/s-broken.pos" offset)" "$(( $(fsize "$D/s-broken.jsonl") - ${#PART} ))"
printf 'onId":"s-broken"}\n' >>"$D/s-broken.jsonl"
run_all
check "書き終わった行を次の呼び出しで読む" "$(jfile "$EX/s-broken.pos" offset)" "$(fsize "$D/s-broken.jsonl")"
check "書き終わった行を壊れた行に数えない" "$(jfile "$EX/s-broken.pos" skipped)" "3"
check "壊れた行があっても meta の行は1つ" "$(kcount "$EX/s-broken.jsonl" meta)" "1"

printf '== 版の番号\n'
perl -MJSON::PP -i -0pe '$_ = do { my $d = decode_json($_); $d->{version} = "old-version"; encode_json($d) }' "$EX/s-sub.pos"
addline "$EX/s-sub.jsonl" '{"k":"marker"}'
run_all
check "版の番号が違う記録の鍵の、前に抜き出した記録を消す" "$(kcount "$EX/s-sub.jsonl" marker)" "0"
check "版の番号が違う記録の鍵を、最初から読み直す" "$(kcount "$EX/s-sub.jsonl" meta)" "1"
check "版の番号を今の番号に書き直す" "$(jfile "$EX/s-sub.pos" version)" "$VER"
check "読み直したあとの offset は記録の大きさ" "$(jfile "$EX/s-sub.pos" offset)" "$(fsize "$D/s-sub.jsonl")"
# 会話の記録のファイルが無い記録の鍵: 版の番号が違っても消さない
perl -MJSON::PP -i -0pe '$_ = do { my $d = decode_json($_); $d->{version} = "old-version"; encode_json($d) }' "$EX/s-outwt.pos"
addline "$EX/s-outwt.jsonl" '{"k":"marker"}'
rm -f "$D/s-outwt.jsonl"
run_all
check "記録のファイルが無い記録の鍵の、抜き出した記録が残る" "$(kcount "$EX/s-outwt.jsonl" marker)/$(kcount "$EX/s-outwt.jsonl" meta)" "1/1"
check "記録のファイルが無い記録の鍵の、.pos が残る" "$(jfile "$EX/s-outwt.pos" version)" "old-version"

printf '== 応答の行と、上限と再試行の行\n'
# 作り物の会話の記録: mkmsgrec <ファイル> <entrypoint>
# 会話の文・コマンドの文字列・ファイルの中身には SECRET を含む文字列を入れ、抜き出した記録に入らないことを確かめる
mkmsgrec() {
    mkdir -p "$(dirname "$1")"
    perl -MJSON::PP -e '
        my ($file, $cwd, $ep) = @ARGV;
        my $j = JSON::PP->new->utf8->canonical;
        (my $sid = $file) =~ s{.*/}{}; $sid =~ s{\.jsonl$}{};
        my %c = (cwd => $cwd, sessionId => $sid, entrypoint => $ep);
        my $u1 = {input_tokens => 10, cache_creation_input_tokens => 300, cache_read_input_tokens => 50, output_tokens => 7,
            cache_creation => {ephemeral_5m_input_tokens => 100, ephemeral_1h_input_tokens => 200},
            server_tool_use => {web_search_requests => 2, web_fetch_requests => 0}, speed => "fast", inference_geo => "us"};
        my $u2 = {input_tokens => 1, cache_creation_input_tokens => 0, cache_read_input_tokens => 0, output_tokens => 3,
            cache_creation => {ephemeral_5m_input_tokens => 0, ephemeral_1h_input_tokens => 0},
            server_tool_use => {web_search_requests => 0, web_fetch_requests => 0}, speed => "standard", inference_geo => "global"};
        my $z = {input_tokens => 0, cache_creation_input_tokens => 0, cache_read_input_tokens => 0, output_tokens => 0,
            cache_creation => {ephemeral_5m_input_tokens => 0, ephemeral_1h_input_tokens => 0}, speed => undef, inference_geo => undef};
        my @l = (
            {%c, type => "user", gitBranch => "feat/a", timestamp => "2026-10-26T00:00:00.000Z", message => {role => "user", content => "SECRET-USER-TEXT"}},
            {%c, type => "assistant", gitBranch => "feat/a", timestamp => "2026-10-26T00:00:01.500Z",
                message => {id => "msg_1", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => $u1,
                    content => [{type => "tool_use", id => "toolu_1", name => "Bash", input => {command => "echo SECRET-COMMAND"}}]}},
            {%c, type => "assistant", gitBranch => "feat/a", timestamp => "2026-10-26T00:00:01.600Z",
                message => {id => "msg_1", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => $u1,
                    content => [{type => "text", text => "SECRET-ASSISTANT-TEXT"}]}},
            {%c, type => "user", gitBranch => "feat/a", timestamp => "2026-10-26T00:00:02.000Z",
                message => {role => "user", content => [{type => "tool_result", tool_use_id => "toolu_1", content => "SECRET-FILE-CONTENT"}]}},
            {%c, type => "assistant", gitBranch => "feat/b", timestamp => "2026-10-26T00:00:03.000Z",
                message => {id => "msg_2", model => "claude-fable-5-1", role => "assistant", stop_reason => "end_turn", usage => $u2,
                    content => [{type => "text", text => "SECRET-ASSISTANT-TEXT"}]}},
            {%c, type => "assistant", gitBranch => "feat/b", timestamp => "2026-10-26T00:00:04.000Z", error => "rate_limit", isApiErrorMessage => JSON::PP::true,
                quotaLimits => {resetsAt => 1792990800, rateLimitType => "five_hour", status => "rejected"},
                message => {id => "syn_1", model => "<synthetic>", role => "assistant", stop_reason => "stop_sequence", usage => $z,
                    content => [{type => "text", text => "SECRET-LIMIT-TEXT"}]}},
            {%c, type => "assistant", gitBranch => "feat/b", timestamp => "2026-10-26T00:00:05.000Z", error => "server_error", isApiErrorMessage => JSON::PP::true,
                message => {id => "syn_2", model => "<synthetic>", role => "assistant", stop_reason => "stop_sequence", usage => $z,
                    content => [{type => "text", text => "SECRET-ERROR-TEXT"}]}},
            {%c, type => "system", subtype => "api_error", gitBranch => "feat/b", timestamp => "2026-10-26T00:00:06.250Z",
                retryInMs => 603, retryAttempt => 1, maxRetries => 10, level => "error", error => {message => "SECRET-ERROR-TEXT"}},
            {type => "pr-link", sessionId => $sid, timestamp => "2026-10-26T00:00:07.000Z", prNumber => 626,
                prRepository => "o/r", prUrl => "https://github.com/o/r/pull/626", message => {}},
        );
        open my $f, ">", $file or die "$file: $!";
        print $f $j->encode($_), "\n" for @l;
    ' "$1" "$REPO" "$2"
}
mkmsgrec "$D/s-msg.jsonl" cli
mkmsgrec "$D/s-desk.jsonl" claude-desktop
run_all
check "応答の行を抜き出して 0 で終わる" "$?" "0"
M="$EX/s-msg.jsonl"
check "同じ message.id の2行と synthetic の行から、トークン数を1回だけ抜き出す" "$(kcount "$M" msg)" "2"
check "msg の時刻は UNIX 秒" "$(kfield "$M" msg 1 ts)" "1792972801.5"
check "msg の id" "$(kfield "$M" msg 1 id)" "msg_1"
check "msg のモデル" "$(kfield "$M" msg 1 model)/$(kfield "$M" msg 2 model)" "claude-opus-5-5/claude-fable-5-1"
check "msg の入力と読み込みと出力のトークン数" "$(kfield "$M" msg 1 in)/$(kfield "$M" msg 1 cr)/$(kfield "$M" msg 1 out)" "10/50/7"
check "書き込みのトークン数を5分と1時間に分ける" "$(kfield "$M" msg 1 cw5)/$(kfield "$M" msg 1 cw1h)" "100/200"
check "Web 検索の回数" "$(kfield "$M" msg 1 ws)/$(kfield "$M" msg 2 ws)" "2/0"
check "speed と inference_geo が fast と us になる" "$(kfield "$M" msg 1 fast)/$(kfield "$M" msg 1 us)" "true/true"
check "standard と global は fast と us にならない" "$(kfield "$M" msg 2 fast)/$(kfield "$M" msg 2 us)" "false/false"
check "end_turn が msg.end になる" "$(kfield "$M" msg 1 end)/$(kfield "$M" msg 2 end)" "false/true"
check "上限の印を抜き出す" "$(kcount "$M" limit)/$(kfield "$M" limit 1 ts)/$(kfield "$M" limit 1 resets_at)" "1/1792972804/1792990800"
check "API の再試行の時間を抜き出す" "$(kcount "$M" retry)/$(kfield "$M" retry 1 ts)/$(kfield "$M" retry 1 ms)" "1/1792972806.25/603"
check "gitBranch が変わった時刻と値を抜き出す" "$(kcount "$M" branch)/$(kfield "$M" branch 1 name)/$(kfield "$M" branch 2 name)/$(kfield "$M" branch 2 ts)" "2/feat/a/feat/b/1792972803"
check "prNumber を抜き出す" "$(kcount "$M" pr)/$(kfield "$M" pr 1 number)/$(kfield "$M" pr 1 ts)" "1/626/1792972807"
check "抜き出した記録に、会話の文、コマンドの文字列、ファイルの中身が入らない" "$(grep -c SECRET "$M")" "0"
check "entrypoint が cli の記録と claude-desktop の記録から、同じ形の行を抜き出す" \
    "$(grep -v '"k":"meta"' "$M" | cksum)" "$(grep -v '"k":"meta"' "$EX/s-desk.jsonl" | cksum)"
addline "$D/s-msg.jsonl" "$(sed -n '5p' "$D/s-msg.jsonl" | sed 's/00:00:03.000Z/00:00:03.100Z/')"
run_all
check "前の呼び出しで抜き出した message.id の行を、続きで重ねて抜き出さない" "$(kcount "$M" msg)" "2"
check "gitBranch が変わらない続きの行で、branch の行を足さない" "$(kcount "$M" branch)" "2"
addline "$D/s-msg.jsonl" "$(sed -n '5p' "$D/s-msg.jsonl" | sed 's/msg_2/msg_3/')"
run_all
check "新しい message.id の行を続きで抜き出す" "$(kcount "$M" msg)/$(kfield "$M" msg 3 id)" "3/msg_3"
# 書き足したあと .pos を書く前に止まった状態をまねる: .pos の offset を1行目の直後に戻す
# 読み直す行には、同じ message.id の行、gitBranch が変わる行、上限と再試行と PR の行が入る
setoffset() { perl -MJSON::PP -i -pe 'my $d = decode_json($_); $d->{offset} = $ENV{OFF}; $_ = encode_json($d) . "\n"' "$1"; }
before=$(cksum <"$M")
OFF=$(head -n 1 "$D/s-msg.jsonl" | wc -c | tr -d ' ') setoffset "$EX/s-msg.pos"
run_all
check "止まったあとに読み直しても、抜き出した記録に行が重ならない" "$(cksum <"$M")" "$before"
check "止まったあとに読み直しても、行の数が変わらない" \
    "$(kcount "$M" msg)/$(kcount "$M" branch)/$(kcount "$M" limit)/$(kcount "$M" retry)/$(kcount "$M" pr)" "3/2/1/1/1"
# 書き足しの途中で止まった状態をまねる: 抜き出した記録の最後の15バイトを切り、書きかけの行を残す
perl -e 'truncate($ARGV[0], (-s $ARGV[0]) - 15) or exit 1' "$M"
OFF=$(head -n 1 "$D/s-msg.jsonl" | wc -c | tr -d ' ') setoffset "$EX/s-msg.pos"
run_all
check "書きかけの行が残っていても、読み直したあとの抜き出した記録は止まる前と同じ" "$(cksum <"$M")" "$before"
check "書きかけの行が残っていても、抜き出した記録の行はすべて JSON として読める" \
    "$(perl -MJSON::PP -ne 'eval { decode_json($_); 1 } or $n++; END { print $n // 0 }' "$M")" "0"
# 読み直す位置の直前の gitBranch が、64KB より長い行にあっても読める
big=$(perl -e 'print "x" x 100000')
addline "$D/s-big.jsonl" "{\"type\":\"user\",\"cwd\":\"$REPO\",\"sessionId\":\"s-big\",\"gitBranch\":\"feat/big\",\"timestamp\":\"2026-10-26T00:00:00.000Z\",\"message\":{\"role\":\"user\",\"content\":\"$big\"}}"
addline "$D/s-big.jsonl" "{\"type\":\"user\",\"cwd\":\"$REPO\",\"sessionId\":\"s-big\",\"gitBranch\":\"feat/big\",\"timestamp\":\"2026-10-26T00:00:01.000Z\",\"message\":{\"role\":\"user\",\"content\":\"y\"}}"
run_all
OFF=$(head -n 1 "$D/s-big.jsonl" | wc -c | tr -d ' ') setoffset "$EX/s-big.pos"
run_all
check "長い行の gitBranch を読み、読み直しで branch の行を足さない" "$(kcount "$EX/s-big.jsonl" branch)" "1"
# 外の作業フォルダを開いた会話の作業フォルダは、ブランチを取り出していないので、gitBranch が HEAD になる
# gate-work.sh の履歴をまねて足す: gaterec <ブランチ> <会話の作業フォルダ> <作った時刻>
GATE="$REPO/.git/keirekipro-gate-work"
mkdir -p "$GATE"
gaterec() { printf '{"branch":"%s","origin_folder":"%s","created_at":"%s"}\n' "$1" "$2" "$3" >>"$GATE/history.jsonl"; }
# headline <記録の名前> <cwd> <時刻の分と秒> [<gitBranch>]
headline() {
    addline "$D/$1.jsonl" "{\"type\":\"user\",\"cwd\":\"$2\",\"sessionId\":\"$1\",\"gitBranch\":\"${4:-HEAD}\",\"timestamp\":\"2026-10-26T00:$3.000Z\",\"message\":{\"role\":\"user\",\"content\":\"y\"}}"
}
gaterec chore/gate-a "$REPO" 2026-10-26T00:10:00Z
gaterec chore/gate-b "$REPO" 2026-10-26T00:20:00Z
gaterec chore/gate-c "$REPO/.claude/worktrees/other" 2026-10-26T00:00:00Z
printf 'broken\n' >>"$GATE/history.jsonl"
headline s-head "$REPO" 05:00
headline s-head "$REPO" 10:00
headline s-head "$REPO/backend" 11:00
headline s-head "$REPO" 20:30
headline s-head "$REPO" 21:00 feat/after
headline s-wt "$REPO/.claude/worktrees/none" 30:00
headline s-wt "$REPO/.claude/worktrees/other/frontend" 31:00
run_all
H="$EX/s-head.jsonl"
check "gitBranch が HEAD の行のブランチを、その時刻までに開いた外の作業フォルダのうち最も新しいもののブランチにする" \
    "$(kall "$H" branch name)|$(kall "$H" branch ts)" \
    "HEAD,chore/gate-a,chore/gate-b,feat/after|1792973100,1792973400,1792974030,1792974060"
check "本体の作業フォルダの下にある、ほかの worktree の HEAD の行には、その worktree から開いた外の作業フォルダのブランチだけを使う" \
    "$(kall "$EX/s-wt.jsonl" branch name)" "HEAD,chore/gate-c"
headline s-head "$REPO" 22:00
headline s-head "$REPO" 23:00
run_all
check "続きの HEAD の行でも、外の作業フォルダのブランチを1回だけ足す" "$(kall "$H" branch name)" \
    "HEAD,chore/gate-a,chore/gate-b,feat/after,chore/gate-b"
headline s-head "$REPO" 24:00
run_all
check "読み直した位置の直前が HEAD の行のとき、同じブランチの行を足さない" "$(kcount "$H" branch)" "5"
check "開いた外の作業フォルダが変わるたびに、gate の行を branch の行より先に1回だけ足し、読み直しても重ねない" \
    "$(kall "$H" gate name)|$(kall "$H" gate at)|$(perl -ne 'print $1 eq "gate" ? "g" : "b" if /"k":"(gate|branch)"/' "$H")" \
    "chore/gate-a,chore/gate-b|1792973400,1792974000|bgbgbbb"
# 会話の作業フォルダが前の Issue のブランチを取り出したまま、外の作業フォルダを開く
gaterec chore/gate-d "$REPO/.claude/worktrees/kept" 2026-10-26T00:10:00Z
headline s-kept "$REPO/.claude/worktrees/kept" 05:00 feat/before
headline s-kept "$REPO/.claude/worktrees/kept" 11:00 feat/before
run_all
headline s-kept "$REPO/.claude/worktrees/kept" 12:00 feat/before
run_all
check "会話の作業フォルダが別のブランチを取り出したままでも、外の作業フォルダを開いたあとの最初の行の時刻で gate の行を足し、branch の行は変えない" \
    "$(kall "$EX/s-kept.jsonl" branch name)|$(kall "$EX/s-kept.jsonl" gate name)|$(kall "$EX/s-kept.jsonl" gate ts)" \
    "feat/before|chore/gate-d|1792973460"
# 外の作業フォルダを開いたあと、2つの作業フォルダの作業を行き来する
# toolline <記録の名前> <時刻の分と秒> <道具の名前> <引数の JSON> [<gitBranch>]
KEPT="$REPO/.claude/worktrees/kept"
KG="$KEPT/.claude/worktrees/gate-work-chore-gate-d"
toolline() {
    addline "$D/$1.jsonl" "{\"type\":\"assistant\",\"cwd\":\"$KEPT\",\"sessionId\":\"$1\",\"gitBranch\":\"${5:-feat/before}\",\"timestamp\":\"2026-10-26T00:$2.000Z\",\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"tool_use\",\"id\":\"p$2\",\"name\":\"$3\",\"input\":$4}]}}"
}
headline s-place "$KEPT" 05:00 feat/before
toolline s-place 06:00 Edit "{\"file_path\":\"$KEPT/a.txt\"}"
headline s-place "$KEPT" 11:00 feat/before
toolline s-place 12:01 Edit "{\"file_path\":\"$KG/a.txt\"}"
toolline s-place 12:02 Read "{\"file_path\":\"$KEPT/a.txt\"}"
toolline s-place 12:03 Bash '{"command":"git fetch origin main"}'
toolline s-place 12:04 Edit "{\"file_path\":\"$KEPT/a.txt\"}"
toolline s-place 12:05 Read "{\"file_path\":\"$KG/a.txt\"}"
toolline s-place 12:06 Bash '{"command":"git add a.txt && git commit -F m.txt"}'
toolline s-place 12:07 Bash '{"command":"bash .claude/scripts/gate-work/gate-work.sh commit -F m.txt"}'
toolline s-place 12:08 Bash '{"command":"echo \"git push\""}'
toolline s-place 12:09 Bash '{"command":"bash .claude/scripts/parallel/run-check.sh frontend pnpm test"}'
toolline s-place 12:10 Write "{\"file_path\":\"$REPO/.claude/worktrees/x/a.txt\"}"
toolline s-place 12:11 Edit "{\"file_path\":\"$KEPT/a.txt\"}" HEAD
run_all
check "外の作業フォルダを開いている間の書き込みと出荷のコマンドから、どちらの作業フォルダの作業かの行を足し、どちらとも言えない呼び出しと、開く前と、ブランチを取り出していないときには足さない" \
    "$(kall "$EX/s-place.jsonl" place at)|$(kall "$EX/s-place.jsonl" place ts)" \
    "gate,session,gate,session,gate,session|1792973521,1792973524,1792973525,1792973526,1792973527,1792973529"
check "どちらの作業フォルダの作業かの行に、ファイルの場所とコマンドを書かない" \
    "$(grep '"k":"place"' "$EX/s-place.jsonl" | grep -c 'txt\|git\|run-check')" "0"
# 引き継いだあとは、引き継いだ側の行だけをそのブランチにする。同じ秒の行は、あとから足した行を先にする
gaterec feat/taken "$REPO/.claude/worktrees/from" 2026-10-26T00:40:00Z
gaterec feat/taken "$REPO/.claude/worktrees/to" 2026-10-26T00:50:00Z
gaterec feat/same "$REPO/.claude/worktrees/from2" 2026-10-26T00:40:00Z
gaterec feat/same "$REPO/.claude/worktrees/to2" 2026-10-26T00:40:00Z
headline s-from "$REPO/.claude/worktrees/from" 45:00
headline s-from "$REPO/.claude/worktrees/from" 55:00
headline s-to "$REPO/.claude/worktrees/to" 45:00
headline s-to "$REPO/.claude/worktrees/to" 55:00
headline s-from2 "$REPO/.claude/worktrees/from2" 41:00
headline s-to2 "$REPO/.claude/worktrees/to2" 41:00
run_all
check "外の作業フォルダを引き継ぐと、引き継いだ時刻から、引き継いだ側の HEAD の行だけをそのブランチにする" \
    "$(kall "$EX/s-from.jsonl" branch name)|$(kall "$EX/s-to.jsonl" branch name)" "feat/taken,HEAD|HEAD,feat/taken"
check "外の作業フォルダを引き継がれると、引き継がれた側に、名前の無い gate の行を足す" \
    "$(kall "$EX/s-from.jsonl" gate name)|$(kall "$EX/s-to.jsonl" gate name)" "feat/taken,null|feat/taken"
check "開いたのと同じ秒に引き継いだときも、引き継いだ側の HEAD の行だけをそのブランチにする" \
    "$(kall "$EX/s-from2.jsonl" branch name)|$(kall "$EX/s-to2.jsonl" branch name)" "HEAD|feat/same"
rm -rf "$GATE"
addline "$D/s-nocc.jsonl" "{\"type\":\"assistant\",\"cwd\":\"$REPO\",\"sessionId\":\"s-nocc\",\"timestamp\":\"2026-10-26T00:00:01.000Z\",\"message\":{\"id\":\"msg_n\",\"model\":\"claude-opus-5-5\",\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":1,\"cache_creation_input_tokens\":40,\"output_tokens\":2}}}"
run_all
check "内訳の無い書き込みは5分に数える" "$(kfield "$EX/s-nocc.jsonl" msg 1 cw5)/$(kfield "$EX/s-nocc.jsonl" msg 1 cw1h)" "40/0"

printf '== 会話の相手と道具の行\n'
# 作り物の会話の記録: mktoolrec <ファイル>
# 会話の文・コマンドの文字列・道具の引数と結果の中身には SECRET を含む文字列を入れる
mktoolrec() {
    mkdir -p "$(dirname "$1")"
    perl -MJSON::PP -e '
        my ($file, $cwd) = @ARGV;
        my $j = JSON::PP->new->utf8->canonical;
        (my $sid = $file) =~ s{.*/}{}; $sid =~ s{\.jsonl$}{};
        my $n = 0;
        my $c = sub { $n++; return (cwd => $cwd, sessionId => $sid, timestamp => sprintf("2026-10-26T00:01:%02d.000Z", $n)) };
        my $u = sub { my ($origin, $content) = @_; return {$c->(), type => "user", (defined $origin ? (turnOrigin => $origin) : ()), message => {role => "user", content => $content}} };
        my $call = sub { my ($mid, $id, $name, $input) = @_; return {$c->(), type => "assistant",
            message => {id => $mid, model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => {input_tokens => 1, output_tokens => 1},
                content => [{type => "tool_use", id => $id, name => $name, input => $input}]}} };
        my $res = sub { my ($id, %o) = @_; return {$c->(), type => "user",
            ($o{perm} ? (permissionDecision => {decision => "allow", source => $o{perm}}) : ()),
            ($o{tur} ? (toolUseResult => $o{tur}) : ()),
            message => {role => "user", content => [{type => "tool_result", tool_use_id => $id, content => "SECRET-FILE-CONTENT", ($o{err} ? (is_error => JSON::PP::true) : ())}]}} };
        my @l = (
            $u->("human", "SECRET-USER-TEXT"),
            $u->("peer", "SECRET-PEER-TEXT"),
            $u->("scheduled", "SECRET-SCHEDULED-TEXT"),
            $u->("sdk", "SECRET-SDK-TEXT"),
            $u->("task_notification", "<task-notification>\n<task-id>a0123456789abcdef</task-id>\nSECRET-NOTICE-TEXT</task-notification>"),
            $u->("task_notification", [{type => "text", text => "[resume-after-usage-limit] SECRET-RESUME-TEXT"}]),
            $u->("brand_new-1", "SECRET-NEW-TEXT"),
            $u->("y" x 40, "SECRET-40-TEXT"),
            $u->("z" x 41, "SECRET-41-TEXT"),
            $u->("has space!", "SECRET-SPACE-TEXT"),
            $u->(undef, "<command-name>/model</command-name>"),
            $call->("msg_t1", "toolu_a", "Bash", {command => "bash .claude/scripts/parallel/run-check.sh frontend pnpm test SECRET-COMMAND"}),
            $res->("toolu_a", perm => "user_temporary"),
            $call->("msg_t2", "toolu_b", "Bash", {command => "sleep 30 # SECRET-COMMAND", run_in_background => JSON::PP::true}),
            $res->("toolu_b", perm => "config", tur => {backgroundTaskId => "b12345678", stdout => "SECRET-FILE-CONTENT"}),
            $call->("msg_t3", "toolu_c", "Agent", {prompt => "SECRET-PROMPT", run_in_background => "true", subagent_type => "general-purpose"}),
            $res->("toolu_c", tur => {agentId => "a0123456789abcdef", status => "async_launched"}),
            $call->("msg_t4", "toolu_d", "AskUserQuestion", {questions => "SECRET-QUESTION"}),
            $call->("msg_t4", "toolu_e", "Monitor", {command => "SECRET-COMMAND"}),
            $call->("msg_t4", "toolu_f", "SomeNewTool", {}),
            $res->("toolu_d", err => 1),
            $res->("toolu_e", perm => "hook"),
            $res->("toolu_f"),
            $call->("msg_t5", "toolu_g", "ExitPlanMode", {plan => "SECRET-PLAN"}),
            $call->("msg_t5", "toolu_h", "PowerShell", {command => "docker compose ps # SECRET-COMMAND"}),
            $res->("toolu_h"),
            $res->("toolu_g", perm => "user_permanent"),
            {$c->(), type => "assistant", message => {id => "msg_t6", model => "claude-opus-5-5", role => "assistant", stop_reason => "end_turn",
                usage => {input_tokens => 1, output_tokens => 1}, content => [{type => "text", text => "SECRET-ASSISTANT-TEXT"}]}},
            $u->("host_synthetic", "SECRET-HOST-TEXT"),
            $u->("auto_continuation", "SECRET-AUTO-TEXT"),
        );
        open my $f, ">", $file or die "$file: $!";
        print $f $j->encode($_), "\n" for @l;
    ' "$1" "$REPO"
}
mktoolrec "$D/s-tool.jsonl"
run_all
check "会話の相手と道具の行を抜き出して 0 で終わる" "$?" "0"
T="$EX/s-tool.jsonl"
check "turnOrigin の値が owner・peer・notice・limit・host になり、一覧に無い値が unknown と raw になり、41文字以上と記号を含む値の raw が空になる" \
    "$(kall "$T" turn from)|$(kall "$T" turn raw)" \
    "owner,peer,notice,notice,notice,limit,unknown,unknown,unknown,unknown,host,host|undef,undef,undef,undef,undef,undef,brand_new-1,$(perl -e 'print "y" x 40'),,,undef,undef"
check "turn の時刻は UNIX 秒" "$(kfield "$T" turn 1 ts)" "1792972861"
check "task_notification の知らせの元の仕事の識別子が turn.job になる" "$(kall "$T" turn job)" "null,null,null,null,a0123456789abcdef,null,null,null,null,null,null,null"
check "turnOrigin が task_notification で文が [resume-after-usage-limit] を含む行が、turn.from が limit の行になり、文が手元の記録に残らない" \
    "$(kfield "$T" turn 6 from)/$(grep -c -e SECRET-RESUME-TEXT -e 'resume-after-usage-limit' "$T")" "limit/0"
check "permissionDecision.source が user_ で始まる道具の perm が user になる" "$(kall "$T" tool perm)" "user,other,other,other,other,other,other,user"
check "品質チェックのコマンドの道具が、その分類の名前で抜き出され、コマンドの文字列が残らない" \
    "$(kfield "$T" tool 1 cat)/$(grep -c -e SECRET-COMMAND -e 'run-check' "$T")" "品質チェック/0"
check "待ちの分類の名前が、道具の種類とコマンドで決まる" "$(kall "$T" tool cat)" "品質チェック,待つだけのコマンド,,,待つだけの道具,,Docker,"
check "道具の名前が tool.kind になり、知らない名前が other になり、裏で動かした仕事の識別子が抜き出される" \
    "$(kall "$T" tool kind)|$(kall "$T" result job)|$(kall "$T" result job_kind)" \
    "shell,shell,agent,ask,wait,other,shell,ask|null,b12345678,a0123456789abcdef,null,null,null,null,null|null,other,agent,null,null,null,null,null"
check "道具の行は結果が届いた順に並び、tool_use_id を持つ" "$(kall "$T" tool id)" "toolu_a,toolu_b,toolu_c,toolu_d,toolu_e,toolu_f,toolu_h,toolu_g"
check "裏で動かしたかどうかが tool.bg になる" "$(kall "$T" tool bg)" "false,true,true,false,false,false,false,false"
check "tool の時刻は呼び出しの時刻、result の時刻は結果の時刻" "$(kfield "$T" tool 1 ts)/$(kfield "$T" result 1 ts)" "1792972872/1792972873"
check "失敗した道具の結果が result.err になる" "$(kall "$T" result err)" "false,false,false,true,false,false,false,false"
check "抜き出した行に、元の欄の名前が残らない" \
    "$(grep -c -e SECRET -e turnOrigin -e permissionDecision -e tool_use -e tool_result -e toolUseResult -e run_in_background -e agentId -e backgroundTaskId -e is_error -e task_notification -e human -e '"Bash"' -e '"Agent"' -e AskUserQuestion -e Monitor -e ExitPlanMode -e PowerShell -e SomeNewTool -e host_synthetic -e auto_continuation -e user_temporary -e '"source"' "$T")" "0"
# 1行ずつ書き足しながら呼ぶ: 呼び出しと結果が別の呼び出しで読まれても、一度に読んだときと同じ行になる
FULL="$D/s-tool.jsonl"
lines=$(wc -l <"$FULL" | tr -d ' ')
i=1
while [ "$i" -le "$lines" ]; do
    head -n "$i" "$FULL" | sed 's/"s-tool"/"s-inc"/g' >"$D/s-inc.jsonl"
    run_all
    i=$((i + 1))
done
check "1行ずつ書き足しながら読んでも、一度に読んだときと同じ行になる" \
    "$(grep -v '"k":"meta"' "$EX/s-inc.jsonl" | cksum)" "$(grep -v '"k":"meta"' "$T" | cksum)"
before=$(cksum <"$T")
OFF=$(head -n 13 "$FULL" | wc -c | tr -d ' ') setoffset "$EX/s-tool.pos"
run_all
check "止まったあとに道具の結果の行から読み直しても、抜き出した記録が変わらない" "$(cksum <"$T")" "$before"
# v2.1.275 までの記録: turnOrigin が無く、同じ値を origin.kind に - でつないで書く
perl -MJSON::PP -e '
    my ($file, $cwd) = @ARGV;
    my $j = JSON::PP->new->utf8->canonical;
    my $n = 0;
    my $c = sub { $n++; return (cwd => $cwd, sessionId => "s-old", timestamp => sprintf("2026-10-26T00:02:%02d.000Z", $n)) };
    my $u = sub { my ($origin, $content, %o) = @_; return {$c->(), type => "user", origin => $origin, %o, message => {role => "user", content => $content}} };
    my @l = (
        $u->({kind => "human"}, "SECRET-OLD-USER-TEXT"),
        $u->({kind => "task-notification"}, "<task-notification>\n<task-id>b87654321</task-id>\nSECRET-OLD-NOTICE-TEXT</task-notification>"),
        $u->({kind => "task-notification"}, "[resume-after-usage-limit] SECRET-OLD-RESUME-TEXT"),
        $u->({kind => "coordinator", body => "SECRET-OLD-BODY", from => "SECRET-OLD-FROM"}, "SECRET-OLD-COORDINATOR-TEXT"),
        $u->({kind => "human"}, "SECRET-OLD-PEER-TEXT", turnOrigin => "peer"),
        $u->({kind => {nested => "human"}}, "SECRET-OLD-NESTED-TEXT"),
        $u->({kind => "task-notification"}, "<task-notification>\n<task-id>not an id!</task-id>\nSECRET-OLD-BADID-TEXT</task-notification>"),
        {$c->(), type => "assistant", message => {id => "msg_o1", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => {input_tokens => 1, output_tokens => 1},
            content => [{type => "tool_use", id => "toolu_o", name => "Bash", input => {command => "ls # SECRET-COMMAND"}}]}},
        {$c->(), type => "user", permissionDecision => {decision => "allow", source => "auto_user"},
            message => {role => "user", content => [{type => "tool_result", tool_use_id => "toolu_o", content => "SECRET-FILE-CONTENT"}]}},
    );
    open my $f, ">", $file or die "$file: $!";
    print $f $j->encode($_), "\n" for @l;
' "$D/s-old.jsonl" "$REPO"
run_all
O="$EX/s-old.jsonl"
check "turnOrigin の無い古い版の行は、origin.kind の値を - を _ に替えて turnOrigin の値として読み、turnOrigin があればそちらを読む" \
    "$(kall "$O" turn from)|$(kall "$O" turn raw)|$(kall "$O" turn job)" \
    "owner,notice,limit,peer,peer,notice|undef,undef,undef,undef,undef,undef|null,b87654321,null,null,null,null"
check "知らせの元の仕事の識別子が英字と数字と _ と - だけの形でなければ、turn.job が null になる" "$(kall "$O" turn job | cut -d, -f6)/$(grep -c 'not an id' "$O")" "null/0"
check "古い版の行の origin の欄と会話の文が、抜き出した記録に残らない" \
    "$(grep -c -e SECRET -e '"origin"' -e task-notification -e '"human"' -e '"body"' "$O")" "0"
check "permissionDecision.source が user_ で始まらない値は、user を含んでも perm が other になる" "$(kall "$O" tool perm)" "other"
perl -MJSON::PP -e '
    my ($file, $cwd) = @ARGV;
    my $j = JSON::PP->new->utf8->canonical;
    my $n = 0;
    my $c = sub { $n++; return (sessionId => "s-appr", timestamp => sprintf("2026-10-26T00:04:%02d.000Z", $n)) };
    my $bash = sub { my ($id, $cmd) = @_; return (
        {$c->(), cwd => $cwd, type => "assistant", message => {id => "msg_$id", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => {input_tokens => 1, output_tokens => 1},
            content => [{type => "tool_use", id => $id, name => "Bash", input => {command => $cmd}}]}},
        {$c->(), cwd => $cwd, type => "user", message => {role => "user", content => [{type => "tool_result", tool_use_id => $id, content => "SECRET-OUTPUT"}]}}) };
    my $q = sub { my ($op, $text) = @_; return {$c->(), type => "queue-operation", operation => $op, (defined $text ? (content => $text) : ())} };
    my $end = sub { my ($job, $st) = @_; return "<task-notification>\n<task-id>$job</task-id>\n" . (defined $st ? "<status>$st</status>\n" : "") . "<summary>SECRET-SUMMARY</summary>\n</task-notification>" };
    my @l = (
        $bash->("toolu_w1", "bash .claude/scripts/ship/wait-approval.sh 1190"),
        $bash->("toolu_w2", "bash .claude/scripts/gate-work/gate-work.sh run .claude/scripts/ship/wait-approval.sh 1190"),
        $bash->("toolu_w3", "cd \"C:/w\" && bash \"C:/w/.claude/scripts/ship/wait-approval.sh\" 1190"),
        $bash->("toolu_w4", "cat .claude/scripts/ship/wait-approval.sh"),
        $bash->("toolu_w5", "bash .claude/scripts/ship/wait-checks.sh 1190"),
        $q->("enqueue", $end->("bjob00001", "completed")),
        $q->("remove", $end->("bjob00001", "completed")),
        $q->("enqueue", $end->("bjob00002", "killed")),
        $q->("enqueue", $end->("bjob00003", undef)),
        $q->("enqueue", $end->("not an id!", "completed")),
        $q->("enqueue", "SECRET-QUEUED-TEXT " . $end->("bjob00004", "completed")),
        $q->("dequeue", undef),
    );
    open my $f, ">", $file or die "$file: $!";
    print $f $j->encode($_), "\n" for @l;
' "$D/s-appr.jsonl" "$REPO"
run_all
A="$EX/s-appr.jsonl"
check "所有者の承認を待つコマンドを動かす道具だけが、その分類の名前で抜き出される" \
    "$(kall "$A" tool cat)" "所有者の承認の待ち,所有者の承認の待ち,所有者の承認の待ち,,"
check "裏で動かした仕事の終わりの知らせを待ち行列に入れた行だけが、仕事の識別子と時刻を持つ job_end の行になる" \
    "$(kall "$A" job_end job)|$(kfield "$A" job_end 1 ts)" "bjob00001,bjob00002|1792973051"
check "待ち行列に入れた行の文が、抜き出した記録に残らない" "$(grep -c -e SECRET -e 'not an id' -e task-notification "$A")" "0"
# データのファイルは extract.pl と同じフォルダから読む
mkdir -p "$WORK/nocfg"
cp "$EXTRACT" "$WORK/nocfg/extract.pl"
perl "$WORK/nocfg/extract.pl" --state "$WORK/nocfgstate" --all --skip-locked --repo "$REPO" 2>/dev/null
check "データのファイルが読めないときは 1 で終わり、抜き出した記録を作らない" "$?/$( [ -e "$WORK/nocfgstate/extract/s-tool.jsonl" ] && echo yes || echo no)" "1/no"

printf '== 出来事と補助役の情報\n'
perl -MJSON::PP -e '
    my ($file, $cwd) = @ARGV;
    my $j = JSON::PP->new->utf8->canonical;
    my $n = 0;
    my $c = sub { $n++; return (cwd => $cwd, sessionId => "s-ev", timestamp => sprintf("2026-10-26T00:03:%02d.000Z", $n)) };
    my $u = sub { return {$c->(), type => "user", message => {role => "user", content => $_[0]}} };
    my $call = sub { my ($id, $name, $input) = @_; return {$c->(), type => "assistant",
        message => {id => "msg_$id", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => {input_tokens => 1, output_tokens => 1},
            content => [{type => "tool_use", id => $id, name => $name, input => $input}]}} };
    my $res = sub { my ($id, $content, $err) = @_; return {$c->(), type => "user",
        message => {role => "user", content => [{type => "tool_result", tool_use_id => $id, content => $content, ($err ? (is_error => JSON::PP::true) : ())}]}} };
    my $bash = sub { my ($id, $cmd, $err) = @_; return ($call->($id, "Bash", {command => $cmd}), $res->($id, "SECRET-OUTPUT", $err)) };
    my @l = (
        $u->("<command-message>start</command-message>\n<command-name>/start</command-name>\n<command-args>#42 SECRET-ARGS</command-args>"),
        $u->("<command-message>model</command-message>\n<command-name>/model</command-name>\n<command-args>opus</command-args>"),
        $u->([{type => "text", text => "<command-name>/verify-frontend</command-name>\n            <command-message>verify-frontend</command-message>\n            <command-args>feat-x SECRET-ARGS</command-args>"}]),
        $u->("SECRET-USER-TEXT <command-name>/ship</command-name>"),
        $call->("toolu_s1", "Skill", {skill => "ship-it", args => "feat-x SECRET-ARGS"}),
        $res->("toolu_s1", "Launching skill: ship-it"),
        $call->("toolu_s2", "Skill", {skill => "verify-backend"}),
        $res->("toolu_s2", "Launching skill: verify-backend"),
        $call->("toolu_s3", "Skill", {skill => "verify-"}),
        $res->("toolu_s3", "Launching skill: verify-"),
        $call->("toolu_s4", "Skill", {skill => "simplify", args => "#77"}),
        $res->("toolu_s4", "Launching skill: simplify"),
        $bash->("toolu_b1", "bash .claude/scripts/parallel/session.sh claim 42 --branch feat/x --session SECRET-SESSION"),
        $bash->("toolu_b2", "bash .claude/scripts/parallel/session.sh check-start 43", 1),
        $bash->("toolu_b3", "bash .claude/scripts/parallel/session.sh takeover #44 --branch=feat/y"),
        $call->("toolu_p1", "mcp__ccd_session__start_session", {title => "SECRET-TITLE", prompt => "SECRET-PROMPT"}),
        $res->("toolu_p1", [{type => "text", text => "Started session \"SECRET-TITLE\" (session_id: local_f6786648-d7d9-44d1-841b-cf76b75c4a8f, name: x). SECRET-RESULT"}]),
        $call->("toolu_p2", "mcp__ccd_session__start_session", {title => "SECRET-TITLE"}),
        $res->("toolu_p2", "local_00000000-0000-4000-8000-000000000000 SECRET-RESULT", 1),
    );
    open my $f, ">", $file or die "$file: $!";
    print $f $j->encode($_), "\n" for @l;
' "$D/s-ev.jsonl" "$REPO"
# 作り物の補助役の記録: mkagent <ファイル> <報告の返し方> <meta.json の中身か none>
# 返し方は text(最後の assistant の行の文)か handback(SubagentHandback)
mkagent() {
    mkdir -p "$(dirname "$1")"
    [ "$3" = none ] || printf '%s\n' "$3" >"${1%.jsonl}.meta.json"
    perl -MJSON::PP -e '
        my ($file, $cwd, $how) = @ARGV;
        my $j = JSON::PP->new->utf8->canonical;
        my $n = 0;
        my $c = sub { $n++; return (cwd => $cwd, sessionId => "s-ev", isSidechain => JSON::PP::true, timestamp => sprintf("2026-10-26T00:04:%02d.000Z", $n)) };
        my $say = sub { my ($id, @b) = @_; return {$c->(), type => "assistant", message => {id => $id, model => "claude-opus-5-5", role => "assistant",
            stop_reason => "end_turn", usage => {input_tokens => 1, output_tokens => 1}, content => [@b]}} };
        my $report = "SECRET-REPORT-TEXT\n";
        my @l = (
            {$c->(), type => "user", message => {role => "user", content => "SECRET-PROMPT"}},
            $say->("msg_a1", {type => "text", text => "SECRET-DRAFT\n"}),
        );
        if ($how eq "text") {
            push @l, $say->("msg_a2", {type => "text", text => $report});
        } else {
            push @l, $say->("msg_a2", {type => "tool_use", id => "toolu_h1", name => "SubagentHandback", input => {message => $report}}),
                {$c->(), type => "user", message => {role => "user", content => [{type => "tool_result", tool_use_id => "toolu_h1", content => "SECRET-RESULT"}]}};
        }
        open my $f, ">", $file or die "$file: $!";
        print $f $j->encode($_), "\n" for @l;
    ' "$1" "$REPO" "$2"
}
AG="$D/s-ev/subagents"
mkagent "$AG/agent-atext1.jsonl" text '{"agentType":"acceptance-reviewer","description":"SECRET-DESC","model":"opus","toolUseId":"toolu_x"}'
mkagent "$AG/agent-ahand1.jsonl" handback '{"agentType":"general-purpose","description":"SECRET-DESC"}'
mkagent "$AG/agent-abadname1.jsonl" handback '{"agentType":"SECRET TYPE","model":"SECRET MODEL"}'
mkagent "$AG/agent-anometa.jsonl" text none
mkagent "$PROJ/proj-b/s-other/subagents/agent-aother.jsonl" text none
run_all
check "補助役の記録を読んでも 0 で終わる" "$?" "0"
E="$EX/s-ev.jsonl"
check "stage_marks に載ったスキルの名前だけが段階の印になる" "$(kall "$E" stage name)" "start,verify-frontend,ship-it,verify-backend"
check "段階の印の引数からは Issue の番号だけを取り出す" \
    "$(kall "$E" stage issue)|$(grep -c feat-x "$E")" "42,null,null,null|0"
check "session.sh claim 42 --branch feat/x と /start #42 から、受け持ちの出来事が抜き出される" \
    "$(kall "$E" recv how)|$(kall "$E" recv issue)|$(kall "$E" recv branch)" \
    "claim,takeover|42,44|feat/x,feat/y"
check "失敗した結果の呼び出しからは出来事が抜き出されない" "$(kcount "$E" recv)/$(kcount "$E" spawn)" "2/1"
check "start_session の結果から local_<uuid> が抜き出される" "$(kall "$E" spawn child)" "local_f6786648-d7d9-44d1-841b-cf76b75c4a8f"
check "出来事の行の時刻は呼び出しの時刻" "$(kall "$E" recv ts | cut -d, -f1)" "$(kall "$E" tool ts | cut -d, -f5)"
check "本体の会話の meta の行は補助役の欄を持たない" "$(kall "$E" meta agent_id)|$(kall "$E" meta agent_type)" "null|null"
AT="$EX/s-ev.agent-atext1.jsonl"
AH="$EX/s-ev.agent-ahand1.jsonl"
check "補助役の記録の鍵は、本体の会話の記録の鍵と補助役の記録の名前" "$(kall "$AT" meta session)|$(kall "$AT" meta agent_id)" "s-ev.agent-atext1|atext1"
check "補助役の meta の行に agentType とモデルが入る" "$(kall "$AT" meta agent_type)|$(kall "$AT" meta model)|$(kall "$AH" meta agent_type)|$(kall "$AH" meta model)" \
    "acceptance-reviewer|opus|general-purpose|null"
check "名前の形でない agentType とモデルは null になる" "$(kall "$EX/s-ev.agent-abadname1.jsonl" meta agent_type)|$(kall "$EX/s-ev.agent-abadname1.jsonl" meta model)" "null|null"
check "meta.json の無い補助役の記録も読み、agentType とモデルを null にする" \
    "$(kall "$EX/s-ev.agent-anometa.jsonl" meta agent_type)|$(kall "$EX/s-ev.agent-anometa.jsonl" meta model)|$(kcount "$EX/s-ev.agent-anometa.jsonl" msg)" "null|null|2"
check "このリポジトリでない会話の補助役の記録を読まない" "$(find "$EX" -name '*aother*' | wc -l | tr -d ' ')" "0"
check "会話の文とコマンドと依頼文と報告の文が、抜き出した記録に残らない" "$(cat "$E" "$EX"/s-ev.agent-*.jsonl | grep -c -e SECRET -e Launching -e session_id)" "0"
cp "$AG/agent-atext1.jsonl" "$WORK/split.full"
head -n 2 "$WORK/split.full" >"$AG/agent-asplit.jsonl"
run_all
cp "$WORK/split.full" "$AG/agent-asplit.jsonl"
run_all
run_all
check "補助役の記録を途中まで読み、続きを読み、続きの無いまま読み直しても、応答の行を1回ずつ書く" \
    "$(kcount "$EX/s-ev.agent-asplit.jsonl" msg)/$(kcount "$EX/s-ev.agent-asplit.jsonl" meta)" "2/1"
mkdir -p "$WORK/nomarks"
cp "$EXTRACT" "$WORK/nomarks/extract.pl"
perl -MJSON::PP -e 'local $/; my $d = decode_json(<STDIN>); delete $d->{stage_marks}; print JSON::PP->new->utf8->canonical->encode($d)' \
    <"$(dirname "$EXTRACT")/usage-config.json" >"$WORK/nomarks/usage-config.json"
perl "$WORK/nomarks/extract.pl" --state "$WORK/nomarksstate" --all --skip-locked --repo "$REPO" 2>/dev/null
check "データのファイルに stage_marks が無いときは 1 で終わり、抜き出した記録を作らない" "$?/$( [ -e "$WORK/nomarksstate/extract/s-ev.jsonl" ] && echo yes || echo no)" "1/no"

printf '== 手順の本文を読んだ印と要約の区切り\n'
perl -MJSON::PP -e '
    my ($file, $cwd) = @ARGV;
    my $j = JSON::PP->new->utf8->canonical;
    my $n = 0;
    my $c = sub { $n++; return (cwd => $cwd, sessionId => "s-sk", timestamp => sprintf("2026-10-26T00:05:%02d.000Z", $n)) };
    my $call = sub { my ($id, $name, $input) = @_; return {$c->(), type => "assistant",
        message => {id => "msg_$id", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => {input_tokens => 1, output_tokens => 1},
            content => [{type => "tool_use", id => $id, name => $name, input => $input}]}} };
    my @l = (
        $call->("k1", "Read", {file_path => "C:\\work\\repo\\.claude\\skills\\ship-it\\SKILL.md"}),
        $call->("k2", "Read", {file_path => "/work/repo/.claude/skills/simplify/SKILL.md"}),
        $call->("k3", "Read", {file_path => "/work/repo/.claude/skills/start/README.md"}),
        $call->("k4", "Agent", {subagent_type => "acceptance-reviewer", prompt => "SECRET-PROMPT"}),
        {$c->(), type => "system", subtype => "compact_boundary", content => "SECRET-SUMMARY"},
        $call->("k5", "Edit", {file_path => "/work/repo/.claude/skills/start/SKILL.md", old_string => "SECRET-OLD", new_string => "SECRET-NEW"}),
        $call->("k6", "Write", {file_path => "/work/repo/.claude/skills/simplify/SKILL.md", content => "SECRET-CONTENT"}),
    );
    open my $f, ">", $file or die "$file: $!";
    print $f $j->encode($_), "\n" for @l;
' "$D/s-sk.jsonl" "$REPO"
run_all
SK="$EX/s-sk.jsonl"
check "stage_marks に載ったスキルの SKILL.md を読んだ行だけが、via を付けた段階の印になる" \
    "$(kall "$SK" stage name)|$(kall "$SK" stage via)" "ship-it|read"
check "stage_marks に載ったスキルの SKILL.md を書き換えた行だけが skill_edit の行になり、要約の区切りが compact の行になる" \
    "$(kall "$SK" skill_edit name)|$(kcount "$SK" compact)" "start|1"
check "依頼文と書き換えた文と要約の文が、抜き出した記録に残らない" "$(grep -c SECRET "$SK")" "0"

printf '== ファイルを読んだ印\n'
perl -MJSON::PP -e '
    my ($file, $cwd) = @ARGV;
    my $j = JSON::PP->new->utf8->canonical;
    my $n = 0;
    my $c = sub { $n++; return (cwd => $cwd, sessionId => "s-rd", timestamp => sprintf("2026-10-26T00:06:%02d.000Z", $n)) };
    my $call = sub { my ($id, $name, $input) = @_; return {$c->(), type => "assistant",
        message => {id => "msg_$id", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => {input_tokens => 1, output_tokens => 1},
            content => [{type => "tool_use", id => $id, name => $name, input => $input}]}} };
    my @l = (
        # 1つ目から5つ目は、同じ <REPO>/SecretDir/a.md を読む。1つ目は区切りを \ にする
        $call->("r1", "Read", {file_path => ($cwd =~ tr{/}{\\}r) . "\\SecretDir\\a.md"}),
        $call->("r2", "Read", {file_path => "$cwd/.claude/worktrees/wt1/SecretDir/./x/../a.md"}),
        $call->("r3", "Bash", {command => "sed -n 1,20p SecretDir/a.md | head -n 5"}),
        $call->("r4", "Bash", {command => "cd \"$cwd/..\" && cat \"repo/SecretDir/a.md\" 2>/dev/null"}),
        $call->("r5", "Bash", {command => "if true; then tail -n 3 SecretDir/a.md; fi"}),
        # 6つ目は、別の b.md を読む
        $call->("r6", "Bash", {command => "head -5 SecretDir/b.md"}),
        # 読む印を書かない: sed -i、ヒアドキュメントの本文、リダイレクトの先、変数、読まないコマンド、標準入力
        $call->("r7", "Bash", {command => "sed -i s/x/y/ SecretDir/a.md; cat >SecretDir/c.md <<'"'"'EOF'"'"'\ncat SecretDir/d.md\nEOF\ncat \"\$F\" | grep -n x SecretDir/e.md | head -n 3; ls SecretDir"}),
        $call->("r8", "Grep", {pattern => "x", path => "$cwd/SecretDir/a.md"}),
    );
    open my $f, ">", $file or die "$file: $!";
    print $f $j->encode($_), "\n" for @l;
' "$D/s-rd.jsonl" "$REPO"
run_all
RD="$EX/s-rd.jsonl"
check "Read の file_path と、cat head tail sed の引数のファイルを、場所をそろえて読んだ行にし、sed -i とヒアドキュメントの本文とリダイレクトの先と変数と Grep を読んだ行にしない" \
    "$(kall "$RD" read f | tr ',' '\n' | sort | uniq -c | awk '{print $1}' | sort | tr '\n' ' ')" "1 5 "
check "読んだ行の f は、場所の SHA-1 の先頭16文字である" \
    "$(kfield "$RD" read 1 f)" "$(perl -MDigest::SHA=sha1_hex -e 'my $p = "$ARGV[0]/SecretDir/a.md"; $p = lc $p if $p =~ m{\A[A-Za-z]:}; print substr(sha1_hex($p), 0, 16)' "$REPO")"
check "ファイルの場所が抜き出した記録に残らない" "$(grep -ci secret "$RD")" "0"

printf '== 出荷の始まり(審査と PR の作成)\n'
# 審査は Skill の道具と所有者が打つコマンドの2つの形。p1 から p10 は PR を作り、n1 から n9 は作らない。
# s2 は動かなかった審査。p10 は、PR を作ったあとに、同じコマンドの後ろの処理が失敗する。n9 は、PR がすでにあるので作れない
# b1 は、1つのコマンドで Issue を受け持ち、PR も作る
perl -MJSON::PP -e '
    my ($file, $cwd) = @ARGV;
    my $j = JSON::PP->new->utf8->canonical;
    my $n = 0;
    my $c = sub { $n++; return (cwd => $cwd, sessionId => "s-pr", timestamp => sprintf("2026-10-26T00:07:%02d.000Z", $n)) };
    my $call = sub { my ($id, $name, $input) = @_; return {$c->(), type => "assistant",
        message => {id => "msg_$id", model => "claude-opus-5-5", role => "assistant", stop_reason => "tool_use", usage => {input_tokens => 1, output_tokens => 1},
            content => [{type => "tool_use", id => $id, name => $name, input => $input}]}} };
    my $res = sub { my ($id, $err, $out) = @_; return {$c->(), type => "user", message => {role => "user",
        content => [{type => "tool_result", tool_use_id => $id, content => "SECRET-RESULT" . ($out // ""), ($err ? (is_error => JSON::PP::true) : ())}]}} };
    my $bash = sub { my ($id, $cmd, @r) = @_; return ($call->($id, "Bash", {command => $cmd}), $res->($id, @r)) };
    my @l = (
        $bash->("m1", "sed -n 1,200p .claude/skills/ship-it/SKILL.md"),
        $bash->("m2", "cat .claude/skills/ship-it/SKILL.md .claude/skills/verify-all/SKILL.md"),
        $call->("s1", "Skill", {skill => "code-review", args => "low SECRET-ARGS"}), $res->("s1"),
        {$c->(), type => "user", message => {role => "user", content => "<command-message>code-review</command-message>\n<command-name>/code-review</command-name>\n<command-args>low SECRET-ARGS</command-args>"}},
        $bash->("p1", "gh pr create --title \"SECRET-TITLE\" --body-file SECRET.md"),
        $bash->("p2", "cd SECRET && GH_PAGER= gh pr create --fill"),
        $bash->("p3", "url=\$(gh pr create --fill); echo \"\$url\""),
        $bash->("p4", "gh pr create --title x --body \"\$(cat <<\x27EOF\x27\nSECRET-BODY\nEOF\n)\""),
        $bash->("p5", "git log --oneline -1\ngh  pr  create \\\n  --fill"),
        $bash->("p6", "url=\"\$(gh pr create --fill)\"; echo \"\$url\""),
        $bash->("p7", "gh pr create --title x --body \"\$(cat <<\x27EOF\x27\nSECRET it\x27s :) \"gh pr create --dry-run\" \"--help\"\nEOF\n)\""),
        $bash->("p8", "echo \"a \$( b\"; gh pr create --fill"),
        $bash->("p9", "if gh pr create --fill; then echo ok; fi"),
        $bash->("p10", "gh pr create --fill && gh pr checks", 1, "\nhttps://github.com/SECRET/r/pull/7\nno checks reported"),
        $bash->("n1", "gh pr create --fill", 1),
        $bash->("n2", "grep -rn \"gh pr create\" .claude; echo gh pr create"),
        $bash->("n3", "cat >SECRET.md <<\x27EOF\x27\ngh pr create --fill\nEOF"),
        $bash->("n4", "gh pr create --help"),
        $bash->("n5", "gh pr create --fill --dry-run"),
        $bash->("n6", "gh pr view 1; gh issue create --title x"),
        $bash->("n7", "git commit -m \"\$(cat <<\x27EOF\x27\ngh pr create --fill\nEOF\n)\""),
        $bash->("n8", "echo \"\$(gh pr create --help)\""),
        $bash->("n9", "gh pr create --fill", 1, "\na pull request for branch \"x\" already exists:\nhttps://github.com/SECRET/r/pull/7"),
        $bash->("b1", "bash .claude/scripts/parallel/session.sh claim 42 && gh pr create --fill"),
        $call->("s2", "Skill", {skill => "code-review", args => "low"}), $res->("s2", 1),
    );
    open my $f, ">", $file or die "$file: $!";
    print $f $j->encode($_), "\n" for @l;
' "$D/s-pr.jsonl" "$REPO"
run_all
PRX="$EX/s-pr.jsonl"
check "出荷の手順書を Bash で読んでも段階の印を書かず、審査が動くと、Skill の道具でもコマンドでも段階の印を書く" \
    "$(kall "$PRX" stage name)|$(kall "$PRX" stage via)" "code-review,code-review|undef,undef"
# 呼び出しの時刻で、どの呼び出しから書いたかを見分ける。道具の行は m1 m2 s1 p1 から p10 n1 から n9 b1 s2 の順に並ぶ
check "成功した gh pr create の呼び出しだけを、呼び出しの時刻で PR を作った行にする" \
    "$(kall "$PRX" pr_create ts)" "$(kall "$PRX" tool ts | cut -d, -f4-13,23)"
check "1つのコマンドで Issue を受け持って PR も作ると、受け持ちの行も書く" "$(kall "$PRX" recv issue)" "42"
check "PR を作ったコマンドの文が抜き出した記録に残らない" "$(grep -c SECRET "$PRX")" "0"

printf '== デスクトップアプリの手元の記録\n'
# desktop.jsonl の行を local>session の形にしてつなぐ。ファイルが無ければ nofile
dpairs() {
    [ -f "$1" ] || { printf 'nofile'; return; }
    perl -MJSON::PP -ne 'my $d = decode_json($_); push @p, "$d->{local}>$d->{session}"; END { print join ",", @p }' "$1"
}
# 作り物の手元の記録を書く: mklocal <ファイル> <sessionId> <cliSessionId>
mklocal() {
    mkdir -p "$(dirname "$1")"
    perl -MJSON::PP -e 'my ($f, $l, $c) = @ARGV; open my $h, ">", $f or die; print $h JSON::PP->new->canonical->encode({sessionId => $l, cliSessionId => $c, title => "SECRET TITLE", cwd => "x"})' "$1" "$2" "$3"
}
U1=11111111-1111-4111-8111-111111111111
U2=22222222-2222-4222-8222-222222222222
U3=33333333-3333-4333-8333-333333333333
LA=local_aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa
LB=local_bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb
LC=local_cccccccc-cccc-4ccc-8ccc-cccccccccccc
DHOME="$WORK/dhome"
mkrec "$DHOME/.claude/projects/p/$U1.jsonl" "$REPO" 0
mkrec "$DHOME/.claude/projects/p/$U2.jsonl" "$WORK/other" 0
mkrec "$DHOME/.claude/projects/p/$U3.jsonl" "$REPO" 0
DS="$DHOME/AppData/Local/Claude-Data/claude_x/claude-code-sessions"
mklocal "$DS/g1/g2/$LA.json" "$LA" "$U1"
mklocal "$DS/g1/g2/waiting-input/$LB.json" "$LB" "$U3"
mklocal "$DS/g1/g2/$LC.json" "$LC" "$U2"
mklocal "$DS/g1/g2/local_dddddddd-dddd-4ddd-8ddd-dddddddddddd.json" "not-a-local-id" "$U1"
printf '{broken' >"$DS/g1/g2/local_eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee.json"
drun() { HOME="${3:-$DHOME}" USERPROFILE="${3:-$DHOME}" LOCALAPPDATA="$1" perl "$EXTRACT" --state "$2" --all --skip-locked --repo "$REPO"; }
drun "$DHOME/AppData/Local" "$WORK/dstate"
check "デスクトップアプリの手元の記録があっても 0 で終わる" "$?" "0"
check "デスクトップアプリの記録の cliSessionId から desktop.jsonl に local と session の対応が書かれる" \
    "$(dpairs "$WORK/dstate/extract/desktop.jsonl")" "$LA>$U1,$LB>$U3"
check "desktop.jsonl に手元の記録の文を書かない" "$(grep -c SECRET "$WORK/dstate/extract/desktop.jsonl")" "0"
rm "$DS/g1/g2/waiting-input/$LB.json"
drun "$DHOME/AppData/Local" "$WORK/dstate"
check "読むたびに desktop.jsonl を書き直す" "$(dpairs "$WORK/dstate/extract/desktop.jsonl")" "$LA>$U1"
rm "$DHOME/.claude/projects/p/$U1.jsonl"
drun "$DHOME/AppData/Local" "$WORK/dstate"
check "会話の記録のファイルが消えた鍵でも、手元の記録に残る対応を desktop.jsonl に書く" "$(dpairs "$WORK/dstate/extract/desktop.jsonl")" "$LA>$U1"
run_all
check "デスクトップアプリの手元の記録の置き場所が無い PC で、desktop.jsonl を作らずに 0 で終わる" \
    "$?/$(dpairs "$EX/desktop.jsonl")" "0/nofile"
mkdir -p "$WORK/emptylocal/Claude-Data/claude_y"
mkrec "$WORK/ehome/.claude/projects/p/$U1.jsonl" "$REPO" 0
drun "$WORK/emptylocal" "$WORK/dstate2" "$WORK/ehome"
check "Claude-Data に claude-code-sessions が無いときも、desktop.jsonl を作らずに 0 で終わる" \
    "$?/$(dpairs "$WORK/dstate2/extract/desktop.jsonl")/$(kcount "$WORK/dstate2/extract/$U1.jsonl" meta)" "0/nofile/1"
if [ "$IS_WIN" = 1 ]; then
    mkrec "$DHOME/.claude/projects/p/$U1.jsonl" "$REPO" 0
    HOME="$DHOME" USERPROFILE="$DHOME" perl -e 'delete $ENV{LOCALAPPDATA}; exec @ARGV' \
        perl "$EXTRACT" --state "$WORK/dstate3" --all --skip-locked --repo "$REPO"
    check "Windows では LOCALAPPDATA が無くても USERPROFILE の下の手元の記録を読む" "$(dpairs "$WORK/dstate3/extract/desktop.jsonl")" "$LA>$U1"
fi

printf '== 錠と、知らない値の行の書き直し\n'
LHOME="$WORK/lhome"
LP="$LHOME/.claude/projects/p"
LSTATE="$WORK/lstate"
LLOCK="$LSTATE/locks/extract-lk1"
# lk1 は読むのに時間のかかる長い記録、lk2 と lk3 は短い記録
mkrec "$LP/lk1.jsonl" "$REPO" 0
i=0
while [ "$i" -lt 80 ]; do
    addline "$LP/lk1.jsonl" "$(printf '{"type":"user","sessionId":"lk1","timestamp":"2026-10-26T01:%02d:%02d.000Z","turnOrigin":"human","message":{"role":"user","content":"x"}}' $((i / 60)) $((i % 60)))"
    i=$((i + 1))
done
mkrec "$LP/lk2.jsonl" "$REPO" 0
mkrec "$LP/lk3.jsonl" "$REPO" 0
# テストのための上書きは、呼び出しごとに環境変数で渡す(待つ上限・古いとみなす時間・時刻を直す間隔)
lrun() { HOME="$LHOME" USERPROFILE="$LHOME" LOCALAPPDATA="$WORK/nolocal" perl "$EXTRACT" --state "$LSTATE" --all "$1" --repo "$REPO"; }
# 1行読むたびに少し待つ extract.pl(読んでいる間の錠の扱いを確かめるため)
slowrun() {
    HOME="$LHOME" USERPROFILE="$LHOME" LOCALAPPDATA="$WORK/nolocal" perl -e '
        BEGIN { no warnings "once"; *CORE::GLOBAL::readline = sub { select(undef, undef, undef, 0.1); CORE::readline($_[0]) } }
        $0 = shift; do $0; die $@ if $@; exit 1' "$EXTRACT" --state "$LSTATE" --all --skip-locked --repo "$REPO"
}
exists() { if [ -e "$1" ]; then printf yes; else printf no; fi; }
mkdir -p "$LLOCK"
lrun --skip-locked
check "錠を持つ呼び出しがあるとき、--skip-locked はその記録の鍵を飛ばし、ほかの鍵は読む" \
    "$?/$(exists "$LSTATE/extract/lk1.pos")/$(exists "$LSTATE/extract/lk2.pos")" "0/no/yes"
KP_USAGE_TEST_LOCK_WAIT=30 lrun --wait &
wpid=$!
sleep 2
check "--wait は錠が外れるまで読まずに待つ" "$(exists "$LSTATE/extract/lk1.pos")" "no"
rmdir "$LLOCK"
wait "$wpid"
check "--wait は錠が外れてから最後まで読む" \
    "$?/$(jfile "$LSTATE/extract/lk1.pos" offset)/$(fsize "$LP/lk1.jsonl")/$(exists "$LLOCK")" \
    "0/$(fsize "$LP/lk1.jsonl")/$(fsize "$LP/lk1.jsonl")/no"
addline "$LP/lk3.jsonl" '{"type":"user","sessionId":"lk3","timestamp":"2026-10-26T00:02:00.000Z","turnOrigin":"human","message":{"role":"user","content":"x"}}'
mkdir -p "$LSTATE/locks/extract-lk3"
KP_USAGE_TEST_LOCK_WAIT=1 lrun --wait 2>/dev/null
check "--wait は上限を超えると 1 で終わり、その鍵を読まない" "$?/$(kcount "$LSTATE/extract/lk3.jsonl" turn)" "1/0"
touch -t 202001010000 "$LSTATE/locks/extract-lk3"
lrun --skip-locked
check "古いとみなす時間より古い錠は取り直して読み、読み終えたら錠を外す" \
    "$?/$(kcount "$LSTATE/extract/lk3.jsonl" turn)/$(exists "$LSTATE/locks/extract-lk3")" "0/1/no"
# 読み直させるために lk1 の抜き出した記録を消し、遅い呼び出しが錠を持って読んでいる間に、ほかの呼び出しを動かす
rm -f "$LSTATE/extract/lk1.pos" "$LSTATE/extract/lk1.jsonl"
KP_USAGE_TEST_LOCK_TOUCH=1 KP_USAGE_TEST_LOCK_STALE=3 slowrun &
spid=$!
i=0
while [ ! -d "$LLOCK" ] && [ "$i" -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
done
sleep 4
KP_USAGE_TEST_LOCK_STALE=3 lrun --skip-locked
check "読んでいる間に錠の時刻が直り、古いとみなす時間を過ぎてもほかの呼び出しが錠を取り直さない" \
    "$?/$(exists "$LLOCK")/$(exists "$LSTATE/extract/lk1.pos")" "0/yes/no"
# 全体の錠があると、呼び出しは記録の鍵の錠を見る前に終わるので、全体の錠を外してもう一度動かす
rmdir "$LSTATE/locks/all"
KP_USAGE_TEST_LOCK_STALE=3 lrun --skip-locked
check "全体の錠が無くても、読んでいる記録の鍵の錠をほかの呼び出しが取り直さない" \
    "$?/$(exists "$LLOCK")/$(exists "$LSTATE/extract/lk1.pos")" "0/yes/no"
wait "$spid"
check "錠を持って読んでいた呼び出しは最後まで読む" \
    "$?/$(jfile "$LSTATE/extract/lk1.pos" offset)/$(kcount "$LSTATE/extract/lk1.jsonl" turn)/$(exists "$LLOCK")" \
    "0/$(fsize "$LP/lk1.jsonl")/80/no"
# 古い extract.pl が書いた unknown の行を手で作る。human は今の値の一覧にあり、brand_new は無い
UH='{"from":"unknown","job":null,"k":"turn","raw":"human","ts":1792972980}'
UN='{"from":"unknown","job":null,"k":"turn","raw":"brand_new","ts":1792973040}'
# デスクトップアプリが自分で入れた行を、host_synthetic を値の一覧に足す前の extract.pl が書いた形で作る
UHS='{"from":"unknown","job":null,"k":"turn","raw":"host_synthetic","ts":1792973100}'
# 所有者の新しい書き込みが無いまま会話が続いた行を、auto_continuation を値の一覧に足す前の extract.pl が書いた形で作る
UAC='{"from":"unknown","job":null,"k":"turn","raw":"auto_continuation","ts":1792973160}'
addline "$LSTATE/extract/lk2.jsonl" "$UH"
addline "$LSTATE/extract/lk2.jsonl" "$UN"
addline "$LSTATE/extract/lk2.jsonl" "$UHS"
addline "$LSTATE/extract/lk2.jsonl" "$UAC"
addline "$LSTATE/extract/lk3.jsonl" "$UH"
# lk3 には、UH を書き直した行と同じ行を、UH より後ろにも置く
addline "$LSTATE/extract/lk3.jsonl" '{"from":"owner","job":null,"k":"turn","ts":1792972980}'
rm "$LP/lk3.jsonl"
mkdir -p "$LSTATE/locks/extract-lk2"
lrun --skip-locked
check "錠を取れない記録の鍵では unknown の行を書き直さない" "$(kfield "$LSTATE/extract/lk2.jsonl" turn 1 from)" "unknown"
rmdir "$LSTATE/locks/extract-lk2"
lrun --skip-locked
check "--all で呼ぶと、raw の値が値の一覧にある unknown の行が値の一覧のとおりに書き直される" \
    "$(kfield "$LSTATE/extract/lk2.jsonl" turn 1 from)/$(kfield "$LSTATE/extract/lk2.jsonl" turn 1 raw)/$(kfield "$LSTATE/extract/lk2.jsonl" turn 1 ts)" \
    "owner/undef/1792972980"
check "raw の値が値の一覧に無い unknown の行は書き直さない" \
    "$(kfield "$LSTATE/extract/lk2.jsonl" turn 2 from)/$(kfield "$LSTATE/extract/lk2.jsonl" turn 2 raw)" "unknown/brand_new"
check "raw が host_synthetic の unknown の行は、デスクトップアプリが自分で入れた行の host に書き直される" \
    "$(kfield "$LSTATE/extract/lk2.jsonl" turn 3 from)/$(kfield "$LSTATE/extract/lk2.jsonl" turn 3 raw)" "host/undef"
check "raw が auto_continuation の unknown の行は、Claude Code が自分で入れた行の host に書き直される" \
    "$(kfield "$LSTATE/extract/lk2.jsonl" turn 4 from)/$(kfield "$LSTATE/extract/lk2.jsonl" turn 4 raw)" "host/undef"
check "元の会話の記録のファイルが無い記録の鍵でも、unknown の行が書き直される" \
    "$(kfield "$LSTATE/extract/lk3.jsonl" turn 2 from)/$(kfield "$LSTATE/extract/lk3.jsonl" turn 2 raw)" "owner/undef"
check "書き直した行と同じ行がファイルの後ろにあるときは、同じ行を2つ残さない" "$(kcount "$LSTATE/extract/lk3.jsonl" turn)" "2"

printf '== --jobs で同時に読むとき\n'
JHOME="$WORK/jhome"
JP="$JHOME/.claude/projects/p"
for i in 1 2 3 4 5 6 7 8; do
    mkrec "$JP/jb$i.jsonl" "$REPO" "$i"
done
mkrec "$JP/jb1/subagents/agent-ja1.jsonl" "$REPO" 0
mkrec "$JP/other.jsonl" "$WORK/elsewhere" 0
jrun() { HOME="$JHOME" USERPROFILE="$JHOME" LOCALAPPDATA="$WORK/nolocal" perl "$EXTRACT" --state "$1" --all --wait "${@:2}" --repo "$REPO"; }
jrun "$WORK/jstate1"
r1=$?
jrun "$WORK/jstate4" --jobs 4
r4=$?
same=yes
for f in "$WORK/jstate1/extract/"*.jsonl "$WORK/jstate1/extract/"*.pos; do
    cmp -s "$f" "$WORK/jstate4/extract/$(basename "$f")" || same=no
done
n1=$(find "$WORK/jstate1/extract" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')
n4=$(find "$WORK/jstate4/extract" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')
check "--jobs 4 で読んだ記録は、1本で読んだ記録と同じファイルと中身になる" "$r1/$r4/$same/$n4" "0/0/yes/$n1"
check "--jobs で読んだあとに、錠が残らない" "$(find "$WORK/jstate4/locks" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" "0"
jrun "$WORK/jstate0" --jobs 0 2>/dev/null
check "--jobs に1より小さい数を渡すと 64 で終わる" "$?" "64"
mkdir -p "$WORK/jstate5/locks/extract-jb3"
( sleep 2; rmdir "$WORK/jstate5/locks/extract-jb3" ) &
KP_USAGE_TEST_LOCK_WAIT=30 jrun "$WORK/jstate5" --jobs 3
check "--jobs と --wait では、子が飛ばした錠のある記録の鍵を、錠が外れてから読む" \
    "$?/$(jfile "$WORK/jstate5/extract/jb3.pos" offset)" "0/$(fsize "$JP/jb3.jsonl")"
wait

printf '== 全部の記録を読む呼び出しが重なるとき\n'
GHOME="$WORK/ghome"
GP="$GHOME/.claude/projects/p"
GSTATE="$WORK/gstate"
for i in 1 2 3 4 5 6 7 8; do
    mkrec "$GP/gr$i.jsonl" "$REPO" 40
done
grun() { HOME="$GHOME" USERPROFILE="$GHOME" LOCALAPPDATA="$WORK/nolocal" perl "$EXTRACT" --state "$1" --all "${@:2}" --repo "$REPO"; }
poscount() { find "$1/extract" -name '*.pos' 2>/dev/null | wc -l | tr -d ' '; }
mkdir -p "$WORK/gstate1/locks/all"
grun "$WORK/gstate1" --skip-locked --jobs 20
check "全部の記録を読む呼び出しがあるとき、--skip-locked は何も読まずに 0 で終わる" "$?/$(poscount "$WORK/gstate1")" "0/0"
KP_USAGE_TEST_LOCK_WAIT=1 grun "$WORK/gstate1" --wait --jobs 20
check "全部の記録を読む呼び出しがあるとき、--wait は、その終わりを待たずに全部の記録を読み、相手の錠を外さない" \
    "$?/$(poscount "$WORK/gstate1")/$(exists "$WORK/gstate1/locks/all")" "0/8/yes"
GWAIT="$WORK/gstate2"
mkdir -p "$GWAIT/locks/extract-gr1"
KP_USAGE_TEST_LOCK_WAIT=60 KP_USAGE_TEST_LOCK_TOUCH=1 grun "$GWAIT" --wait &
gpid=$!
i=0
while [ ! -d "$GWAIT/locks/all" ] && [ "$i" -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
done
sleep 5
KP_USAGE_TEST_LOCK_STALE=3 grun "$GWAIT" --skip-locked
check "記録の鍵の錠を待つ間も全体の錠の時刻が直り、あとから始まった呼び出しは何も読まない" \
    "$?/$(poscount "$GWAIT")/$(exists "$GWAIT/locks/all")" "0/0/yes"
rmdir "$GWAIT/locks/extract-gr1"
wait "$gpid"
check "記録の鍵の錠を待っていた呼び出しは、錠が外れてから全部の記録を読む" "$?/$(poscount "$GWAIT")" "0/8"
# 錠の数を数える前に読み終わらないように、1行読むたびに待たせる
HOME="$GHOME" USERPROFILE="$GHOME" LOCALAPPDATA="$WORK/nolocal" KP_USAGE_TEST_LOCK_TOUCH=1 perl -e '
    BEGIN { no warnings "once"; *CORE::GLOBAL::readline = sub { select(undef, undef, undef, 0.1); CORE::readline($_[0]) } }
    $0 = shift; do $0; die $@ if $@; exit 1' "$EXTRACT" --state "$GSTATE" --all --skip-locked --jobs 20 --repo "$REPO" &
gpid=$!
peak=$(perl -e '
    my ($dir, $peak, $end) = ($ARGV[0], 0, time + 60);
    my $since;
    while (time < $end) {
        opendir(my $d, $dir) or do { select(undef, undef, undef, 0.05); next };
        my $n = grep { /\Aextract-/ } readdir $d;
        $peak = $n if $n > $peak;
        $since //= time if $n;
        last if $since && time - $since >= 5;
        select(undef, undef, undef, 0.05);
    }
    print $peak' "$GSTATE/locks")
check "--jobs に20を渡しても、同時に読む記録は4つまでである" "$peak" "4"
# 全体の錠の時刻が直らなければ、古いとみなす時間を過ぎたこの呼び出しが錠を取り直し、足した記録を読む
mkrec "$GP/late.jsonl" "$REPO" 0
KP_USAGE_TEST_LOCK_STALE=3 grun "$GSTATE" --skip-locked
check "子が読んでいる間に全体の錠の時刻が直り、あとから始まった呼び出しは何も読まない" \
    "$?/$(exists "$GSTATE/extract/late.pos")/$(exists "$GSTATE/locks/all")" "0/no/yes"
wait "$gpid"
check "先に始まった呼び出しは全部の記録を読み、全体の錠を外す" "$?/$(poscount "$GSTATE")/$(exists "$GSTATE/locks/all")" "0/8/no"

printf '== 新しい版の extract.pl が書いた記録\n'
NHOME="$WORK/nhome"
NP="$NHOME/.claude/projects/p"
NSTATE="$WORK/nstate"
NLOCAL="$WORK/nlocal"
NX="$NSTATE/extract"
for k in nw1 nw2 nw3 nw4; do
    mkrec "$NP/$k.jsonl" "$REPO" 0
done
nrun() { HOME="$NHOME" USERPROFILE="$NHOME" LOCALAPPDATA="$NLOCAL" perl "$EXTRACT" --state "$NSTATE" --all "$@" --repo "$REPO"; }
nsum() { cat "$NX/nw1.pos" "$NX/nw1.jsonl" "$NX/nw2.pos" "$NX/nw2.jsonl" "$NX/desktop.jsonl" | cksum; }
nrun --skip-locked
# 新しい版の記録では unknown の行も書き直さないことを確認するために、今の版の記録なら書き直す $UH の行を置く
for k in nw1 nw2; do
    perl -MJSON::PP -i -0pe '$_ = do { my $d = decode_json($_); $d->{version} += 1; encode_json($d) }' "$NX/$k.pos"
    addline "$NX/$k.jsonl" "$UH"
done
printf '{"local":"newer"}\n' >"$NX/desktop.jsonl"
mkdir -p "$NLOCAL/Claude-Data/a/claude-code-sessions"
rm "$NP/nw2.jsonl"
for k in nw1 nw3 nw4; do
    addline "$NP/$k.jsonl" "$(printf '{"type":"user","sessionId":"%s","timestamp":"2026-10-26T00:02:00.000Z","turnOrigin":"human","message":{"role":"user","content":"x"}}' "$k")"
done
nbefore=$(nsum)
nrun --skip-locked --jobs 4
check "新しい版が書いた記録を、読み直さず書き換えずに 0 で終わり、ほかの記録は続きを読む" \
    "$?/$([ "$(nsum)" = "$nbefore" ] && printf same)/$(kcount "$NX/nw3.jsonl" turn)/$(kcount "$NX/nw4.jsonl" turn)" "0/same/1/1"
out=$(nrun --wait 2>&1)
check "--wait では、新しい版が書いた記録を書き換えず、main を取り込むよう知らせて 1 で終わる" \
    "$?/$([ "$(nsum)" = "$nbefore" ] && printf same)/$(printf '%s' "$out" | grep -c 'git merge origin/main')" "1/same/1"

printf '== フックから呼ばれたとき\n'
HHOME="$WORK/hhome"
HP="$HHOME/.claude/projects/p"
# フックから呼ばれた extract.pl は、記録の置き場所を、入力の cwd の git の共通ディレクトリの下に決める
HS="$REPO/.git/keirekipro-usage"
HX="$HS/extract"
hook() { HOME="$HHOME" USERPROFILE="$HHOME" LOCALAPPDATA="$WORK/nolocal" perl "${1:-$EXTRACT}" hook; }
mkrec "$HP/hs2.jsonl" "$REPO" 0
mkrec "$HP/hs3.jsonl" "$REPO" 0
mkrec "$HP/hs2/subagents/agent-a1.jsonl" "$REPO" 0
# 道具の結果の中にも同じ名前の欄があり、上の層の欄は最後に来る(Claude Code の入力の並び)
out=$(printf '{"session_id":"hs1","transcript_path":"%s","cwd":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo"},"tool_response":{"tool_use_id":"inner","duration_ms":5},"tool_use_id":"toolu_A1","duration_ms":12}' "$HP/hs1.jsonl" "$REPO" | hook)
check "PostToolUse で、durations/<session_id>.tsv に道具の呼び出しの識別子と実行時間の1行を足し、何も出さずに 0 で終わる" \
    "$?/$out/$(cat "$HS/durations/hs1.tsv" 2>/dev/null | tr '\t' ' ')" "0//toolu_A1 12"
out=$(printf '{"session_id":"hs1","cwd":"%s","hook_event_name":"PostToolUse","tool_input":{"command":"\x01 broken' "$REPO"; printf '","tool_use_id":"toolu_A2","duration_ms":7}')
printf '%s' "$out" | hook
check "PostToolUse で、入力を JSON として解かずに3つの欄を取り出す" "$(sed -n 2p "$HS/durations/hs1.tsv" | tr '\t' ' ')" "toolu_A2 7"
printf '{"session_id":"hs1","cwd":"%s","hook_event_name":"PostToolUse","tool_use_id":"toolu_A3"}' "$REPO" | hook
check "PostToolUse で、duration_ms が無い入力では何も書かずに 0 で終わる" "$?/$(wc -l <"$HS/durations/hs1.tsv" | tr -d ' ')" "0/2"
out=$(printf '{"session_id":"hs2","transcript_path":"%s","cwd":"%s","hook_event_name":"Notification"}' "$HP/hs2.jsonl" "$REPO" | hook)
check "知らない hook_event_name では何もせずに 0 で終わる" "$?/$out/$(exists "$HX/hs2.pos")" "0//no"
out=$(printf '{"session_id":"hs2","transcript_path":"%s","cwd":"%s","hook_event_name":"Stop"}' "$HP/hs2.jsonl" "$REPO" | hook)
check "Stop で、その会話の記録の鍵だけを読み、何も出さずに 0 で終わる" \
    "$?/$out/$(exists "$HX/hs2.pos")/$(exists "$HX/hs3.pos")/$(kcount "$HX/hs2.jsonl" msg)" "0//yes/no/1"
printf '{"session_id":"hs3","transcript_path":"%s","cwd":"%s","hook_event_name":"SessionEnd"}' "$HP/hs3.jsonl" "$REPO" | hook
check "SessionEnd で、その会話の記録の鍵を読む" "$?/$(exists "$HX/hs3.pos")" "0/yes"
printf '{"session_id":"hs2","transcript_path":"%s","cwd":"%s","hook_event_name":"SubagentStop","agent_id":"a1","agent_transcript_path":"%s"}' \
    "$HP/hs2.jsonl" "$REPO" "$HP/hs2/subagents/agent-a1.jsonl" | hook
check "SubagentStop で、補助役の会話の記録の鍵を読む" "$?/$(exists "$HX/hs2.agent-a1.pos")" "0/yes"
addline "$HP/hs2.jsonl" '{"type":"user","sessionId":"hs2","timestamp":"2026-10-26T00:02:00.000Z","turnOrigin":"human","message":{"role":"user","content":"x"}}'
mkdir -p "$HS/locks/extract-hs2"
printf '{"session_id":"hs2","transcript_path":"%s","cwd":"%s","hook_event_name":"Stop"}' "$HP/hs2.jsonl" "$REPO" | hook
check "Stop で、錠を持つ呼び出しがあればその記録の鍵を飛ばして 0 で終わる" "$?/$(kcount "$HX/hs2.jsonl" turn)" "0/0"
rmdir "$HS/locks/extract-hs2"
perl -MJSON::PP -i -0pe '$_ = do { my $d = decode_json($_); $d->{version} += 1; encode_json($d) }' "$HX/hs2.pos"
hsum=$(cat "$HX/hs2.pos" "$HX/hs2.jsonl" | cksum)
printf '{"session_id":"hs2","transcript_path":"%s","cwd":"%s","hook_event_name":"Stop"}' "$HP/hs2.jsonl" "$REPO" | hook
check "Stop で、新しい版の extract.pl が書いた記録を書き換えずに 0 で終わる" "$?/$(cat "$HX/hs2.pos" "$HX/hs2.jsonl" | cksum)" "0/$hsum"
perl -MJSON::PP -i -0pe '$_ = do { my $d = decode_json($_); $d->{version} -= 1; encode_json($d) }' "$HX/hs2.pos"
printf '{"session_id":"hs9","transcript_path":"%s","cwd":"%s","hook_event_name":"Stop"}' "$HP/hs9.jsonl" "$REPO" | hook 2>"$WORK/hook-stderr"
check "フックから呼ばれて失敗したときは、0 で終わり、理由を extract/errors.log に1行で残し、標準エラーに出さない" \
    "$?/$(grep -c 'hs9' "$HX/errors.log" 2>/dev/null)/$(wc -c <"$WORK/hook-stderr" | tr -d ' ')" "0/1/0"

HK="$WORK/hk"
mkdir -p "$HK"
cp "$EXTRACT" "$(dirname "$EXTRACT")/usage-config.json" "$HK/"
cat >"$HK/usage.sh" <<'EOF'
#!/bin/bash
[ "$*" = "session-context" ] || exit 9
cat "$KP_FAKE_CONTEXT"
EOF
# 裏の --all の呼び出しが読む、消した worktree の会話の記録
mkrec "$HP/hs4.jsonl" "$REPO/.claude/worktrees/gone" 0
i=0
while [ "$i" -lt 40 ]; do
    addline "$HP/hs4.jsonl" '{"type":"user","sessionId":"hs4","timestamp":"2026-10-26T00:03:00.000Z","message":{"role":"user","content":"x"}}'
    i=$((i + 1))
done
# 裏の呼び出しを遅くする(1行読むたびに待つ)。フックの終わりが裏の起動の終わりより先かを確かめるため
# PERL5LIB は : で区切るので、Windows でもドライブ文字の無い場所を渡す
mkdir -p "$WORK/slowlib"
cat >"$WORK/slowlib/SlowRead.pm" <<'EOF'
package SlowRead;
BEGIN { no warnings "once"; *CORE::GLOBAL::readline = sub { select(undef, undef, undef, 0.05); CORE::readline($_[0]) } }
1;
EOF
printf '[usage] 一つ目\n[usage] 二つ目\n' >"$WORK/ctx1"
out=$(printf '{"session_id":"hs5","transcript_path":"%s","cwd":"%s","hook_event_name":"SessionStart","source":"startup"}' "$HP/hs5.jsonl" "$OUTWT" \
    | KP_FAKE_CONTEXT="$WORK/ctx1" PERL5LIB="$TMP_ROOT/slowlib" PERL5OPT=-MSlowRead hook "$HK/extract.pl")
rc=$?
check "SessionStart で、フックが裏の --all の呼び出しの終わりを待たずに 0 で終わる" "$rc/$(exists "$HX/hs4.pos")" "0/no"
check "SessionStart で、session-context の行が additionalContext に入った1つの JSON として出る" \
    "$(printf '%s' "$out" | perl -MJSON::PP -e 'local $/; my $d = JSON::PP->new->utf8->decode(<STDIN>); my $h = $d->{hookSpecificOutput}; binmode STDOUT, ":utf8"; print join "|", scalar(keys %$d), $h->{hookEventName}, split /\n/, $h->{additionalContext}')" \
    "1|SessionStart|[usage] 一つ目|[usage] 二つ目"
i=0
while [ ! -e "$HX/hs4.pos" ] && [ "$i" -lt 300 ]; do
    sleep 0.1
    i=$((i + 1))
done
check "SessionStart で、worktree の cwd から呼んでも、裏の --all の呼び出しが、git の共通ディレクトリの下の記録の置き場所に、このリポジトリの会話の記録を読む" \
    "$(exists "$HX/hs4.pos")/$(kcount "$HX/hs4.jsonl" msg)" "yes/1"
# 残りの場合は、会話の記録の無い別のリポジトリで呼ぶ(裏の呼び出しがすぐ終わるように)
OREPO="$WORK/orepo"
git init -q "$OREPO"
: >"$WORK/ctx0"
out=$(printf '{"session_id":"hs6","cwd":"%s","hook_event_name":"SessionStart"}' "$OREPO" | KP_FAKE_CONTEXT="$WORK/ctx0" hook "$HK/extract.pl")
check "SessionStart で、session-context の行が無いときは何も出さない" "$?/$out" "0/"
perl -e 'binmode STDOUT, ":utf8"; print "[usage] ", "\x{3042}" x 3000, "\n" for 1 .. 4' >"$WORK/ctx4"
out=$(printf '{"session_id":"hs7","cwd":"%s","hook_event_name":"SessionStart"}' "$OREPO" | KP_FAKE_CONTEXT="$WORK/ctx4" hook "$HK/extract.pl")
check "SessionStart で、10,000文字を超えると超える行が省かれ、省いたことを知らせる1行が最後に付く" \
    "$(printf '%s' "$out" | perl -MJSON::PP -e 'local $/; my $c = JSON::PP->new->utf8->decode(<STDIN>)->{hookSpecificOutput}{additionalContext}; my @l = split /\n/, $c; binmode STDOUT, ":utf8"; print scalar(@l), "|", (length($c) <= 10000 ? "le" : "gt"), "|", substr($l[-1], 0, 60)')" \
    "4|le|[usage] 知らせが多いので一部を省いた。\`usage.sh pending\` で残りを見る"
# 裏の呼び出しが終わるのを待つ(一時フォルダを消す前に)
i=0
while [ -n "$(ls "$OREPO/.git/keirekipro-usage/locks" 2>/dev/null)" ] && [ "$i" -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
done

printf '== 終了コード\n'
printf 'x\n' >"$WORK/afile"
perl "$EXTRACT" --state "$WORK/afile/state" --all --skip-locked --repo "$REPO" 2>/dev/null
check "記録の置き場所に書けないときは 1 で終わる" "$?" "1"
perl "$EXTRACT" --state "$STATE" --all --skip-locked 2>/dev/null
check "--repo が無いときは 64 で終わる" "$?" "64"
perl "$EXTRACT" --state "$STATE" --all --skip-locked --wait --repo "$REPO" 2>/dev/null
check "--skip-locked と --wait を両方渡すと 64 で終わる" "$?" "64"
perl "$EXTRACT" --state "$STATE" --all --repo "$REPO" 2>/dev/null
check "--skip-locked も --wait も無いときは 64 で終わる" "$?" "64"

printf '\n%d ok, %d NG\n' "$pass" "$failn"
[ "$failn" -eq 0 ]
