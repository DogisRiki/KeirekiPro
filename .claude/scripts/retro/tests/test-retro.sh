#!/bin/bash
# =====================================================================
# 週1回の振り返りのプログラム(retro.pl)のテスト
#
# 実行: bash .claude/scripts/retro/tests/test-retro.sh
# テストの場合ごとに、偽の git のリポジトリと、偽のホームと、偽の gh を作り、所有者の本物の会話の記録と GitHub に触れない。
# 前提: bash 3.2 以上・perl(JSON::PP)・git。macOS で動く書き方だけを使う
#
# 場合を選んで流す: KP_TEST_CASE='collect_scenes label_checks' bash .claude/scripts/retro/tests/test-retro.sh
# どの場合にも合わない名前があれば、何も流さずに終了コード 2 で終わる
# =====================================================================
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
PL="$(cd "$HERE/.." && pwd)/retro.pl"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "${TMP_ROOT:?}"' EXIT

# git が返すパス(Windows では C:/...、macOS では /private/var/...)と同じ形で作る
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd -P; })
unset CLAUDE_CONFIG_DIR

pass=0
failn=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
ng() { failn=$((failn + 1)); printf 'NG   %s\n' "$1"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1 (want [$3] got [$2])"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) ng "$1 ([$3] が無い: [$2])" ;; esac; }
hasnt() { case "$2" in *"$3"*) ng "$1 ([$3] がある)" ;; *) ok "$1" ;; esac; }

# 標準入力の JSON を $d に読み、perl の式を評価した値を出す: pj '<式>'
pj() {
    perl -MJSON::PP -e '
        my $d = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        binmode STDOUT, ":encoding(UTF-8)";
        my $v = eval $ARGV[0];
        die $@ if $@;
        print defined $v ? $v : "<undef>";
    ' "$1"
}

retro() { perl "$PL" "$@" 2>"$CASE/err"; }
err() { cat "$CASE/err"; }

newcase() {
    CASE="$WORK/$1"
    REPO="$CASE/repo"
    GH="$CASE/gh"
    export GH
    mkdir -p "$REPO" "$CASE/home" "$GH" "$CASE/bin"
    export HOME="$CASE/home" USERPROFILE="$CASE/home"
    git init -q "$REPO"
    cd "$REPO" || exit 1
    git config user.name test
    git config user.email dev-secret@example.com
    git config commit.gpgsign false
    printf '# 決まり\n\n- Claude は、依頼を受けたら、すぐに調べ始める\n' >CLAUDE.md
    git add CLAUDE.md
    git commit -q -m init
    git update-ref refs/remotes/origin/main HEAD
    PROJ="$HOME/.claude/projects/$(printf '%s' "$REPO" | perl -pe 's/[^A-Za-z0-9]/-/g')"
    mkdir -p "$PROJ"
    printf '[]' >"$GH/issues"
    printf '[]' >"$GH/comments"
    printf '[]' >"$GH/prs"
    : >"$GH/log"
    cat >"$CASE/bin/gh" <<'EOF'
#!/bin/bash
case "$1 $2 $*" in
    'api --paginate '*'/comments'*) cat "$GH/comments" ;;
    'api --paginate '*) cat "$GH/issues" ;;
    'pr list '*) cat "$GH/prs" ;;
    *)
        printf '%s\n' "$*" >>"$GH/log"
        while [ $# -gt 0 ]; do
            # 本物の Windows の gh は、/tmp/… の形の場所を開けない
            if [ "$1" = --body-file ] && [ -n "$MSYSTEM" ] && [ "${2#/}" != "$2" ]; then echo "open $2" >&2; exit 1; fi
            if [ "$1" = --body-file ]; then cat "$2" >"$GH/body"; fi
            shift
        done
        echo 'https://github.com/o/r/issues/77'
        ;;
esac
EOF
    chmod +x "$CASE/bin/gh"
    # PATH の区切りは : なので、Windows でも C:/... でなく /c/... の形で足す
    PATH="$(cd "$CASE/bin" && pwd):$ORIG_PATH"
    export PATH
    export KP_RETRO_TEST_NOW=2026-12-28T00:00:00Z
    S="$CASE/s"
    mkdir -p "$S"
}
ORIG_PATH=$PATH

# 会話の記録の行: human <uuid> <時刻> <文>、reply <文>、feedback <uuid> <時刻>
human() { printf '{"type":"user","uuid":"%s","timestamp":"%s","turnOrigin":"human","message":{"role":"user","content":"%s"}}\n' "$1" "$2" "$3"; }
reply() { printf '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"%s"}]}}\n' "$1"; }
feedback() { printf '{"type":"user","uuid":"%s","timestamp":"%s","isMeta":true,"message":{"role":"user","content":"Stop hook feedback: x"}}\n' "$1" "$2"; }

# 手元の記録を直接作る: mark <uuid> <時刻> <種類の並び(JSON)>、run <始め> <終わり>
state() { mkdir -p "$REPO/.git/keirekipro-retro"; printf '%s' "$REPO/.git/keirekipro-retro"; }
mark() { printf '{"id":"%s","at":"%s","scene":1,"kinds":%s}\n' "$1" "$2" "$3" >>"$(state)/marks.jsonl"; }
run() { printf '{"since":"%s","until":"%s"}\n' "$1" "$2" >>"$(state)/runs.jsonl"; }
pcid() { printf 'aaaaaaaaaaaa\n' >"$(state)/pc-id"; }

# マージから28日たった変更の PR と、その前後の数を用意する: old_change <前の数> <後の数>。所有者の文は前後とも10件にする
old_change() {
    pcid
    run 2026-11-01T00:00:00Z 2026-12-28T00:00:00Z
    i=0
    while [ $i -lt 10 ]; do
        if [ $i -lt "$1" ]; then mark "b$i" "2026-11-1${i}T00:00:00Z" '["misread-request"]'; else mark "b$i" "2026-11-1${i}T00:00:00Z" '[]'; fi
        if [ $i -lt "$2" ]; then mark "a$i" "2026-12-0$((i + 1))T01:00:00Z" '["misread-request"]'; else mark "a$i" "2026-12-0$(((i % 9) + 1))T01:00:00Z" '[]'; fi
        i=$((i + 1))
    done
    printf '%s' '[{"number":50,"state":"MERGED","createdAt":"2026-11-29T00:00:00Z","mergedAt":"2026-11-29T12:00:00Z","body":"<!-- keirekipro-retro-change:v1 {\"pc\":\"aaaaaaaaaaaa\",\"kind\":\"misread-request\"} -->"}]' >"$GH/prs"
    printf '{"since":"2026-12-21T00:00:00Z","until":"2026-12-28T00:00:00Z"}' >"$S/meta.json"
    : >"$S/scenes.jsonl"
}

# 書いた記録を、GitHub から読める記録として返す
record_back() {
    perl -MJSON::PP -e 'local $/; print JSON::PP->new->utf8->encode([{author_association=>"OWNER",body=>do{my $b=<STDIN>; utf8::decode($b); $b}}])' <"$GH/body" >"$GH/comments"
}

# 変更の PR の本文を作る材料: plan <今の結果2つ> <新しい結果2つ> <rule_exists>
plan() {
    pcid
    run 2026-11-01T00:00:00Z 2026-12-28T00:00:00Z
    mark m1 2026-12-20T00:00:00Z '["misread-request"]'
    printf '{"id":"m1","n":1,"at":"2026-12-20T00:00:00Z","owner":"ぜんぜん違うことを調べているではないか","reply":""}\n' >"$S/scenes.jsonl"
    perl -MJSON::PP -e '
        my ($old, $new, $exists) = @ARGV;
        my $b = sub { $_[0] ? JSON::PP::true : JSON::PP::false };
        print JSON::PP->new->encode({
            kind => "misread-request", trouble => "trouble", old => "old way", new => "new way", rule_exists => $b->($exists),
            cause => [ { file => "CLAUDE.md", quote => $ENV{QUOTE} // "Claude \xe3\x81\xaf\xe3\x80\x81\xe4\xbe\x9d\xe9\xa0\xbc\xe3\x82\x92\xe5\x8f\x97\xe3\x81\x91\xe3\x81\x9f\xe3\x82\x89" } ],
            replays => [ (map { { way => "old", stumbled => $b->($_), what => "o" } } split //, $old), (map { { way => "new", stumbled => $b->($_), what => "n" } } split //, $new) ],
        });' "$1" "$2" "$3" >"$S/plan.json"
}
change_body() { retro change-body --scenes "$S" --plan "$S/plan.json" --out "$S/change.md"; }

CASES=''
addcase() { CASES="$CASES $1"; }

# shellcheck disable=SC2016 # $d などは pj に渡す perl の式の変数で、シェルの変数ではない
case_collect_scenes() {
    newcase collect
    {
        reply 前の返事
        human u1 2026-12-27T01:00:00.000Z '<system-reminder>x</system-reminder>\n違う'
        human u2 2026-12-27T02:00:00Z '<command-name>/start</command-name><command-args>#12</command-args>'
        human u3 2026-12-27T03:00:00Z '<command-name>/start</command-name><command-args>#12 方法を決めたい</command-args>'
        human u4 2026-11-01T03:00:00Z 期間の外
        feedback u5 2026-12-27T04:00:00Z
    } >"$PROJ/a.jsonl"
    # 会話を分岐させると、同じ uuid の行がほかのファイルに写る
    human u1 2026-12-27T01:00:00.000Z 違う >"$PROJ/b.jsonl"
    mkdir -p "$PROJ--claude-worktrees-w" "$PROJ-other"
    human u6 2026-12-27T05:00:00Z worktree >"$PROJ--claude-worktrees-w/c.jsonl"
    human u7 2026-12-27T06:00:00Z 別のリポジトリ >"$PROJ-other/d.jsonl"
    out=$(retro collect --out "$S")
    check "collect は、番号だけのコマンド、期間の外、重なった行、別のリポジトリを除いて数える" \
        "$?|$(printf '%s' "$out" | pj '"$d->{since} $d->{scenes} $d->{events}{q(hook-sent-back)}"')" "0|2026-11-30T00:00:00Z 3 1"
    has "read のファイルに、直前の返事が入る" "$(cat "$S/read-01.md")" 前の返事
    hasnt "read のファイルに、アプリが足した文が入らない" "$(cat "$S/read-01.md")" system-reminder
    hasnt "read のファイルに、日付が入らない" "$(cat "$S/read-01.md")" 2026-12
}
addcase collect_scenes

# shellcheck disable=SC2016
case_collect_empty() {
    newcase empty
    out=$(retro collect --out "$S")
    check "会話が1件も無くても失敗しない" "$?|$(printf '%s' "$out" | pj '$d->{scenes}')" "0|0"
    printf '{}' >"$S/labels-01.json"
    retro label --scenes "$S" >/dev/null
    check "0件でも数え終えられる" "$?" 0
    check "0件でも記録に書ける" "$(retro publish --scenes "$S" | pj '$d->{scenes}')" 0
}
addcase collect_empty

# shellcheck disable=SC2016
case_label_checks() {
    newcase label
    { human u1 2026-12-26T01:00:00Z ひみつの文; human u2 2026-12-27T01:00:00Z 別の文; feedback u3 2026-12-27T02:00:00Z; } >"$PROJ/a.jsonl"
    retro collect --out "$S" >/dev/null
    printf '{"1":["misread-request"]}' >"$S/labels-01.json"
    retro label --scenes "$S" >/dev/null
    check "種類の無い場面があれば失敗する" "$?" 1
    printf '{"2":["interrupted"]}' >"$S/labels-02.json"
    retro label --scenes "$S" >/dev/null
    check "プログラムが見分ける種類を、補助役は付けられない" "$?" 1
    check "失敗したときは、手元の記録に足さない" "$(ls "$REPO/.git/keirekipro-retro" 2>/dev/null)" ""
    printf '{"2":["misread-request"]}' >"$S/labels-02.json"
    out=$(retro label --scenes "$S")
    check "種類ごとの数と、前にもあった数を出す" "$(printf '%s' "$out" | pj '"$d->{counts}{q(misread-request)} $d->{repeated}{q(misread-request)} $d->{counts}{q(hook-sent-back)} $d->{scenes}"')" "2 1 1 2"
    check "同じ場面を2回足しても、数は増えない" "$(retro label --scenes "$S" | pj '$d->{counts}{q(misread-request)}')" 2
    hasnt "手元の記録に、会話の文が入らない" "$(cat "$REPO/.git/keirekipro-retro/"*)" ひみつ
    check "次の collect は、読み終えた時刻から読む" "$(KP_RETRO_TEST_NOW=2027-01-04T00:00:00Z retro collect --out "$CASE/s2" | pj '$d->{since}')" 2026-12-28T00:00:00Z
    # 期間の終わりの側だけを数え終えていて、始めの側を数えていない期間
    retro collect --out "$CASE/s3" --since 2026-10-01T00:00:00Z >/dev/null
    retro publish --scenes "$CASE/s3" >/dev/null
    check "数えていない時間を含む期間は、記録に書かない" "$?|$(err)" "1|retro.pl: この期間の種類をまだ手元の記録に足していない。label を先に動かす"
}
addcase label_checks

# shellcheck disable=SC2016
case_publish_effective() {
    newcase eff
    old_change 5 3
    out=$(retro publish --scenes "$S" --issues 8,9)
    check "3割以上減った変更は、効いたと判定する" "$?|$(printf '%s' "$out" | pj '"$d->{evaluations}[0]{pr} $d->{evaluations}[0]{before}{n} $d->{evaluations}[0]{after}{n} $d->{evaluations}[0]{effective}"')" "0|50 5 3 1"
    has "記録に、前と後の数が並ぶ" "$(cat "$GH/body")" "| #50 | 依頼の取り違え | 5 | 3 | 50.0 と 30.0 | 効いた |"
    has "記録に、起票した番号が入る" "$(cat "$GH/body")" "#8、#9"
    has "記録の Issue をロックする" "$(cat "$GH/log")" "issue lock 77"
    old=$(cat "$GH/log")
    record_back
    check "判定した変更は、もう判定の対象に出ない" "$(retro status | pj '"@{$d->{due}}|@{$d->{to_revert}}"')" "|"
    retro publish --scenes "$S" >/dev/null
    check "同じ期間の記録を2回書かない" "$?|$(cat "$GH/log")" "2|$old"
}
addcase publish_effective

case_publish_recover() {
    newcase recover
    old_change 5 3
    printf '%s' '[{"number":60,"title":"週次の振り返りの記録","author_association":"NONE","state":"closed","locked":true},{"number":61,"title":"週次の振り返りの記録","author_association":"OWNER","state":"open","locked":false}]' >"$GH/issues"
    printf '{"id":"p1","n":1,"at":"2026-12-22T00:00:00Z","owner":"| やり直し | 依頼の取り違え | 0 | 0.0 |\\n| やり直し | 作ったもののやり直し | 0 |","reply":""}\n' >"$S/scenes.jsonl"
    retro publish --scenes "$S" >/dev/null
    check "所有者が前の記録の表を会話に貼っていても、記録に書ける" "$?|$(err)" "0|"
    check "作りかけの記録の Issue を、2つ目を作らずに閉じてロックして使う" "$(cut -d' ' -f1-3 "$GH/log" | tr '\n' ',')" "issue close 61,issue lock 61,issue comment 61,"
}
addcase publish_recover

# shellcheck disable=SC2016
case_publish_count() {
    newcase count
    old_change 5 4
    i=0
    while [ $i -lt 10 ]; do mark "c$i" "2026-12-1${i}T00:00:00Z" '[]'; i=$((i + 1)); done
    retro publish --scenes "$S" >/dev/null
    has "所有者の文が倍に増えて割合だけが減った変更は、戻す" "$(cat "$GH/body")" "| 5 | 4 | 50.0 と 20.0 | 3割以上減っていないので戻す |"
    newcase nodata
    old_change 5 0
    perl -ni -e 'print unless /"id":"a/' "$(state)/marks.jsonl"
    retro publish --scenes "$S" >/dev/null
    has "変えた後に所有者の文が無くても、前後の数を記録に残す" "$(cat "$GH/body")" "| 5 | 0 | 50.0 と - | 変えた後の28日に所有者の文が無いので、判定できない |"
    record_back
    check "判定できない変更は、戻す対象にも、確かめている途中の変更にも出ない" "$(retro status | pj '"@{$d->{to_revert}}|@{$d->{due}}|@{$d->{watching}}"')" "||"
}
addcase publish_count

# shellcheck disable=SC2016
case_revert() {
    newcase revert
    old_change 5 4
    check "28日を過ぎた変更が、判定の対象に出る" "$(retro status | pj '"@{$d->{due}}"')" 50
    check "3割減っていない変更は、効いていないと判定する" "$(retro publish --scenes "$S" | pj '$d->{evaluations}[0]{effective} ? "yes" : "no"')" no
    perl -MJSON::PP -e 'local $/; print JSON::PP->new->utf8->encode([{author_association=>"OWNER",body=>do{my $b=<STDIN>; utf8::decode($b); $b}}])' <"$GH/body" >"$GH/comments"
    check "効かなかった変更が、戻す対象に出る" "$(retro status | pj '"@{$d->{to_revert}}"')" 50
    retro revert-body --pr 50 --out "$S/r.md" >/dev/null
    check "戻す PR の本文を作れる" "$?" 0
    has "戻す PR の本文に、前の数が入る" "$(cat "$S/r.md")" "| 変える前の28日 | 5 | 10 | 50.0 |"
    perl -MJSON::PP -e 'my $p = decode_json(do { local $/; <STDIN> }); push @$p, { number => 60, state => "OPEN", createdAt => "2026-12-28T00:00:00Z", body => "<!-- keirekipro-retro-revert:v1 {\"pr\":50} -->" }; print encode_json($p)' <"$GH/prs" >"$GH/prs2"
    mv "$GH/prs2" "$GH/prs"
    check "戻す PR を出したあとは、戻す対象に出ない" "$(retro status | pj '"@{$d->{to_revert}}"')" ""
    perl -pi -e 's/OWNER/NONE/' "$GH/comments"
    check "リポジトリの関係者でない人のコメントを、記録として読まない" "$(retro status | pj '"@{$d->{due}}|@{$d->{to_revert}}"')" "|"
}
addcase revert

# shellcheck disable=SC2016
case_removal() {
    newcase removal
    pcid
    printf '77\n' >"$(state)/record-issue"
    rec() { printf '{"author_association":"OWNER","body":"<!-- keirekipro-retro-record:v1 {\\"pc\\":\\"%s\\",\\"at\\":\\"%s\\",\\"until\\":\\"%s\\",\\"evaluations\\":%s} -->"}' "$1" "$2" "$2" "$3"; }
    printf '[%s]' "$(rec aaaaaaaaaaaa 2026-11-09T00:00:00Z '[]')" >"$GH/comments"
    check "8週間たたないうちは、消す提案を出さない" "$(retro status | pj '$d->{propose_removal} ? 1 : 0')" 0
    printf '[%s]' "$(rec aaaaaaaaaaaa 2026-11-01T00:00:00Z '[]')" >"$GH/comments"
    check "8週間で効いた変更が無ければ、消す提案を出す" "$(retro status | pj '$d->{propose_removal} ? 1 : 0')" 1
    printf '[%s,%s]' "$(rec aaaaaaaaaaaa 2026-11-01T00:00:00Z '[]')" "$(rec aaaaaaaaaaaa 2026-12-21T00:00:00Z '[{\"pr\":5,\"effective\":true}]')" >"$GH/comments"
    check "8週間のうちに効いた変更があれば、消す提案を出さない" "$(retro status | pj '$d->{propose_removal} ? 1 : 0')" 0
    printf '[%s]' "$(rec bbbbbbbbbbbb 2026-11-01T00:00:00Z '[]')" >"$GH/comments"
    check "ほかの PC の記録で、消す提案を出さない" "$(retro status | pj '$d->{propose_removal} ? 1 : 0')" 0
}
addcase removal

case_limits() {
    newcase limits
    old_change 5 3
    retro publish --scenes "$S" --issues 1,2,3,4 >/dev/null
    check "4件目の起票があれば、記録に書かない" "$?|$(cat "$GH/log")" "2|"
}
addcase limits

case_change_body() {
    newcase change
    plan 11 00 0
    change_body >/dev/null
    check "良くなった変更は、本文を作れる" "$?|$(err)" "0|"
    body=$(cat "$S/change.md")
    has "本文に、原因のファイルが入る" "$body" "\`CLAUDE.md\` の次の文"
    has "本文に、引用が入る" "$body" "> Claude は、依頼を受けたら"
    has "本文に、やり直して比べた結果が入る" "$body" "| 新しい | つまずかなかった | n |"
    has "本文に、変える前の数が入る" "$body" "変える前の28日の数: 1件"
}
addcase change_body

case_change_refused() {
    newcase refused
    plan 11 11 0
    change_body >/dev/null
    check "良くならなかった変更は、本文を作らない" "$?|$(ls "$S/change.md" 2>/dev/null)" "2|"
    plan 10 10 0
    change_body >/dev/null
    check "つまずいた回数が同じなら、良くなったとみなさない" "$?" 2
    plan 1 0 0
    change_body >/dev/null
    check "1回ずつしかやり直していなければ、出さない" "$?" 2
    QUOTE='no such line' plan 11 00 0
    change_body >/dev/null
    check "引用した文が origin/main に無ければ、出さない" "$?" 2
    plan 11 00 1
    printf '%s\n' '- 同じ趣旨の文' >>CLAUDE.md
    change_body >/dev/null
    check "決まりがあるのに守られていないときは、文を足す変更を出さない" "$?" 2
    git checkout -q CLAUDE.md
    printf 'x\n' >new.md
    change_body >/dev/null
    check "新しい文書に足した文も、足した行に数える" "$?" 2
    rm new.md
    change_body >/dev/null
    check "文を足していなければ、出せる" "$?|$(err)" "0|"
    printf '%s' '[{"number":50,"state":"OPEN","createdAt":"2026-12-20T00:00:00Z","mergedAt":null,"body":"<!-- keirekipro-retro-change:v1 {\"pc\":\"aaaaaaaaaaaa\",\"kind\":\"redo-asked\"} -->"}]' >"$GH/prs"
    change_body >/dev/null
    check "前の変更の PR が開いていれば、2つ目を出さない" "$?" 2
    printf '%s' '[{"number":50,"state":"MERGED","createdAt":"2026-12-20T00:00:00Z","mergedAt":"2026-12-20T12:00:00Z","body":"<!-- keirekipro-retro-change:v1 {\"pc\":\"aaaaaaaaaaaa\",\"kind\":\"misread-request\"} -->"}]' >"$GH/prs"
    change_body >/dev/null
    check "同じ種類の変更を確かめている途中なら、出さない" "$?" 2
}
addcase change_refused

case_leak() {
    newcase leak
    plan 11 00 0
    f="$S/t.md"
    printf 'つまずき: ぜんぜん違うことを\n調べているではないか、と言われた\n' >"$f"
    retro check-text --scenes "$S" --file "$f" >/dev/null
    check "改行で分けても、会話の文を見つける" "$?" 2
    printf '依頼の読み方を確かめずに調べ始めた\n' >"$f"
    retro check-text --scenes "$S" --file "$f" >/dev/null
    check "Claude の言葉で書いた文は通る" "$?|$(err)" "0|"
    printf '連絡先は Dev-Secret@example.com\n' >"$f"
    retro check-text --scenes "$S" --file "$f" >/dev/null
    check "メールアドレスを見つける" "$?" 2
    printf 'C:/Users/home/x\n' >"$f"
    retro check-text --scenes "$S" --file "$f" >/dev/null
    check "この PC の中の場所を見つける" "$?" 2
    printf '{"id":"m1","n":1,"at":"2026-12-20T00:00:00Z","owner":"Claude は、依頼を受けたら、すぐに調べ始める","reply":""}\n' >"$S/scenes.jsonl"
    printf 'Claude は、依頼を受けたら、すぐに調べ始める\n' >"$f"
    retro check-text --scenes "$S" --file "$f" >/dev/null
    check "origin/main の文書にもある文は、会話に出ていても通る" "$?|$(err)" "0|"
}
addcase leak

case_usage() {
    newcase usage
    retro nosuch >/dev/null
    check "知らないサブコマンドは 64 で終わる" "$?" 64
    retro collect --until 2026-12-28 --out "$S" >/dev/null
    check "時刻の形が違えば失敗する" "$?" 1
    printf '#!/bin/bash\necho broken >&2\nexit 1\n' >"$CASE/bin/gh"
    pcid
    retro status >/dev/null
    check "GitHub を読めないときは、無いものとして進まずに失敗する" "$?" 1
    newcase usage-retry
    pcid
    mv "$CASE/bin/gh" "$CASE/bin/gh-ok"
    cat >"$CASE/bin/gh" <<'EOF'
#!/bin/bash
if [ ! -f "$GH/failed" ]; then
    : >"$GH/failed"
    echo 'error connecting to api.github.com' >&2
    exit 1
fi
exec bash "$(dirname "$0")/gh-ok" "$@"
EOF
    chmod +x "$CASE/bin/gh"
    KP_TEST_READ_WAIT=0 retro status >/dev/null
    check "通信の失敗が1回だけ起きても、読み直して続ける" "$?|$([ -f "$GH/failed" ] && echo failed)" "0|failed"
}
addcase usage

for c in ${KP_TEST_CASE:-}; do
    case " $CASES " in
        *" $c "*) ;;
        *) printf '無い場合の名前: %s\n' "$c" >&2; exit 2 ;;
    esac
done
for c in ${KP_TEST_CASE:-$CASES}; do
    "case_$c"
done
cd / || exit 1
printf '%d passed, %d failed\n' "$pass" "$failn"
[ "$failn" -eq 0 ]
