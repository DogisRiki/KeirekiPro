#!/bin/bash
# =====================================================================
# restore-after-compact.sh(圧縮の直後に作業の状態を差し込むフック)のテスト
#
# 実行: bash .claude/hooks/tests/test-restore-after-compact.sh
# 場合を選んで流す: KP_TEST_CASE='t_outside_folder_line t_subdir_cwd' bash .claude/hooks/tests/test-restore-after-compact.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
# 一時的な git のリポジトリを作り、並行作業の Issue の記録を置き、
# フックの入力の cwd にそのフォルダを渡して、標準出力と終了コードを確かめる。
# 本物のリポジトリの記録(.git/keirekipro-parallel)と git の設定には触れない。
# 設定と文書のテストは、このテストの場所から決めたリポジトリの最上位の .claude/settings.json・CLAUDE.md・
# .claude/agents/acceptance-reviewer.md を読む(書き換えない)。
# 前提: bash・perl(JSON::PP)・git。ホストの Git Bash からも Linux からも流せる。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR KP_SESSION_ID

HOOK="$(cd "$(dirname "$0")/.." && pwd)/restore-after-compact.sh"
TOP="$(cd "$(dirname "$0")/../../.." && pwd)"
SETTINGS="$TOP/.claude/settings.json"
CLAUDE_MD="$TOP/CLAUDE.md"
ACCEPTANCE_REVIEWER="$TOP/.claude/agents/acceptance-reviewer.md"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git が返すパス(Windows では C:/...)と同じ形で比べられるようにする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

GITC=(-c user.name=t -c user.email=t@example.com -c commit.gpgsign=false)
REPO_DIR="$WORK/Repo"
OUTSIDE_DIR="$WORK/outside"
REPO=""
STATE=""

pass=0
fail=0

die() {
    printf '%s\n' "$*"
    exit 1
}

# 一時的なリポジトリを作り直す。main にファイルを1つ置いてコミットしてから、ブランチ feat/sample を開く
reset_repo() {
    rm -rf "$REPO_DIR" "$OUTSIDE_DIR"
    mkdir -p "$OUTSIDE_DIR"
    git init -q "$REPO_DIR"
    git -C "$REPO_DIR" checkout -q -B main
    printf 'seed\n' >"$REPO_DIR/seed.txt"
    git -C "$REPO_DIR" add -A
    git -C "$REPO_DIR" "${GITC[@]}" commit -q -m seed
    git -C "$REPO_DIR" checkout -q -b feat/sample
    REPO=$(git -C "$REPO_DIR" rev-parse --show-toplevel)
    STATE="$(git -C "$REPO_DIR" rev-parse --path-format=absolute --git-common-dir)/keirekipro-parallel"
}

# 並行作業の Issue の記録を置く
write_issue_record() { # <N> <作業フォルダ>
    mkdir -p "$STATE/issues"
    perl -MJSON::PP -e '
        my ($file, $n, $folder) = @ARGV;
        open my $fh, ">:raw", $file or die "書けない: $file\n";
        print $fh JSON::PP->new->utf8->canonical->encode({
            issue => 0 + $n, folder => $folder, branch => "feat/sample", session_id => "s-1",
            updated_at => 1700000000, handed_over_from => [],
        }), "\n";
    ' -- "$STATE/issues/$1.json" "$1" "$2"
}

write_session_record() { # <session_id> <作業フォルダ>
    mkdir -p "$STATE/sessions"
    perl -MJSON::PP -e '
        my ($file, $sid, $folder) = @ARGV;
        open my $fh, ">:raw", $file or die "書けない: $file\n";
        print $fh JSON::PP->new->utf8->canonical->encode({
            session_id => $sid, folder => $folder, folder_key => "abc", started_at => 1700000000,
            last_seen => 1700000000, responding => JSON::PP::false,
        }), "\n";
    ' -- "$STATE/sessions/$1.json" "$1" "$2"
}

run_test() { # <テスト名> <関数>
    local name="$1" fn="$2" out
    if [ -n "${KP_TEST_CASE:-}" ]; then
        case " $KP_TEST_CASE " in *" $fn "*) ;; *) return 0 ;; esac
    fi
    reset_repo
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# フックの入力の JSON を作る
payload() { # <source> <cwd> [<追加のキー> <値>]...
    perl -MJSON::PP -e '
        my ($src, $cwd, @rest) = @ARGV;
        my %d = (hook_event_name => "SessionStart", session_id => "s-1", cwd => $cwd,
                 transcript_path => "/tmp/transcript.jsonl", source => $src);
        while (@rest) { my $k = shift @rest; $d{$k} = shift @rest; }
        print JSON::PP->new->canonical->encode(\%d);
    ' -- "$@"
}

# フックを呼ぶ。標準出力を $OUT、終了コードを $RC、additionalContext を $CTX に入れる
call_hook() { # <source> <cwd> [<追加のキー> <値>]...
    OUT=$(payload "$@" | bash "$HOOK" 2>"$WORK/stderr.txt")
    RC=$?
    CTX=$(printf '%s' "$OUT" | perl -MJSON::PP -e '
        local $/; my $d = eval { JSON::PP->new->utf8->decode(<STDIN>) };
        exit 0 unless ref $d eq "HASH";
        my $c = $d->{hookSpecificOutput}{additionalContext} // "";
        utf8::encode($c); print $c;
    ' 2>/dev/null)
}

expect_rc0() {
    [ "$RC" = 0 ] || die "終了コードが0でない: $RC($(cat "$WORK/stderr.txt"))"
}

expect_silent() { # <場面>
    expect_rc0
    [ -z "$OUT" ] || die "$1 で何かを出している: $OUT"
}

expect_line() { # <固定文字列> <場面>
    printf '%s\n' "$CTX" | grep -qF -- "$1" || die "$2 が出ていない(「$1」が無い):
$CTX"
}

expect_no_line() { # <固定文字列> <場面>
    if printf '%s\n' "$CTX" | grep -qF -- "$1"; then
        die "$2 が出ている(「$1」がある):
$CTX"
    fi
}

# 1つの行に、すべての固定文字列が入っているか
expect_line_with() { # <場面> <固定文字列>...
    local what="$1" line ok
    shift
    while IFS= read -r line; do
        ok=1
        for s in "$@"; do
            case "$line" in
                *"$s"*) ;;
                *) ok=0 ;;
            esac
        done
        [ "$ok" = 1 ] && return 0
    done <<<"$CTX"
    die "$what が出ていない($* を含む行が無い):
$CTX"
}

# 記録の置き場所の sessions/ と issues/ の中身を1つの文字列にまとめる(名前と中身)
snapshot_state() {
    perl -e '
        my $dir = shift;
        for my $sub (qw(sessions issues)) {
            opendir my $dh, "$dir/$sub" or next;
            for my $name (sort grep { !/\A\.\.?\z/ } readdir $dh) {
                open my $fh, "<:raw", "$dir/$sub/$name" or next;
                local $/; my $text = <$fh>; close $fh;
                my @s = stat "$dir/$sub/$name";
                print "$sub/$name\t$s[9]\n$text\n";
            }
        }
    ' -- "$STATE"
}

# 典型の場面: この作業フォルダの Issue #901 の記録と、ほかの作業フォルダの Issue #902 の記録がある
setup_typical() {
    write_issue_record 901 "$REPO"
    write_issue_record 902 "$WORK/elsewhere"
}

# ---------------------------------------------------------------------

t_compact_outputs_state() {
    local ev first
    setup_typical
    call_hook compact "$REPO"
    expect_rc0
    ev=$(printf '%s' "$OUT" | perl -MJSON::PP -e 'local $/; my $d = JSON::PP->new->utf8->decode(<STDIN>); print $d->{hookSpecificOutput}{hookEventName}') \
        || die "標準出力が JSON でない: $OUT"
    [ "$ev" = SessionStart ] || die "hookEventName が SessionStart でない: $OUT"
    first=$(printf '%s\n' "$CTX" | head -n 1)
    [ "$first" = "[compact] 会話が要約された。ファイルから読み直した作業の状態は次のとおり。" ] \
        || die "1行目が決まりの文でない: $first"
    expect_line_with "作業フォルダ" "作業フォルダ" "$REPO"
    expect_line_with "ブランチ" "ブランチ" "feat/sample"
    expect_line_with "Issue の番号" "Issue" "#901"
    expect_no_line "#902" "ほかの作業フォルダの Issue"
}

t_rules_in_output() {
    setup_typical
    call_hook compact "$REPO"
    expect_rc0
    expect_line_with "スキルの SKILL.md を読み直す決まり" "実行中のスキル" ".claude/skills/<名前>/SKILL.md" "Read" "全文読み直して"
    expect_line_with "所有者に尋ね直さない決まり" "所有者に尋ね直さない"
    expect_line_with "ファイルの状態を正とする決まり" "食い違う" "ファイルの状態)を正とする"
}

t_no_issue_record_skips_issue() {
    call_hook compact "$REPO"
    expect_rc0
    expect_line_with "Issue の記録が無いことを飛ばした行" "Issue の記録" "飛ばした"
    expect_line_with "Issue の記録が無いときのブランチ" "ブランチ" "feat/sample"
}

t_startup_outputs_nothing() {
    setup_typical
    call_hook startup "$REPO"
    expect_silent "source が startup のとき"
    call_hook resume "$REPO"
    expect_silent "source が resume のとき"
    call_hook "" "$REPO"
    expect_silent "source が空のとき"
}

t_outside_git_outputs_nothing() {
    call_hook compact "$OUTSIDE_DIR"
    expect_silent "git のリポジトリの外"
    call_hook compact "$WORK/no-such-dir"
    expect_silent "無いフォルダ"
    OUT=$(printf 'not json' | bash "$HOOK" 2>"$WORK/stderr.txt")
    RC=$?
    expect_silent "JSON でない入力"
}

t_broken_issue_record() {
    setup_typical
    printf '{ "issue": 903, broken' >"$STATE/issues/903.json"
    call_hook compact "$REPO"
    expect_rc0
    [ -n "$CTX" ] || die "Issue の記録が壊れているときに何も出していない: $OUT"
    expect_line_with "壊れていない記録の Issue の番号" "Issue" "#901"
    expect_no_line "#903" "壊れた記録の Issue"
}

t_agent_id_outputs_nothing() {
    setup_typical
    call_hook compact "$REPO" agent_id agent-123 agent_type general-purpose
    expect_silent "入力に agent_id があるとき"
}

t_state_records_unchanged() {
    local before after
    setup_typical
    write_session_record s-1 "$REPO"
    write_session_record s-2 "$WORK/elsewhere"
    before=$(snapshot_state)
    [ -n "$before" ] || die "記録の置き場所の写しが空: $STATE"
    sleep 1
    call_hook compact "$REPO"
    expect_rc0
    after=$(snapshot_state)
    [ "$before" = "$after" ] || die "sessions/ か issues/ が書き換わった:
--- 前
$before
--- 後
$after"
    # 記録の置き場所に新しいものを作っていない
    [ "$(find "$STATE" | sort)" = "$(printf '%s\n' "$STATE" "$STATE/issues" "$STATE/issues/901.json" \
        "$STATE/issues/902.json" "$STATE/sessions" "$STATE/sessions/s-1.json" "$STATE/sessions/s-2.json" | sort)" ] \
        || die "記録の置き場所に新しいものができた: $(find "$STATE")"
}

t_subdir_cwd() {
    setup_typical
    mkdir -p "$REPO_DIR/sub/dir"
    call_hook compact "$REPO/sub/dir"
    expect_rc0
    expect_line_with "下のディレクトリから呼んでも Issue の番号" "Issue" "#901"
    [ "$(printf '%s\n' "$CTX" | sed -n 2p)" = "- 作業フォルダ: $REPO" ] || die "作業フォルダが最上位でない:
$CTX"
}

# ---------------------------------------------------------------------
# 外の作業フォルダ

# gate-work.sh が書く記録と同じ形の記録を置く
write_gate_work_record() { # <外の作業フォルダ> <開いた会話の作業フォルダ>
    local rec
    rec="$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)/keirekipro-gate-work"
    mkdir -p "$rec"
    printf '{"branch":"feat/gate","folder":"%s","origin_folder":"%s","created_at":"2026-12-01T00:00:00Z"}\n' "$1" "$2" >"$rec/feat-gate.json"
}

t_outside_folder_line() {
    local out_dir="$REPO/.claude/worktrees/gate-work-feat-gate" without line
    setup_typical
    call_hook compact "$REPO"
    without="$CTX"
    git -C "$REPO" worktree add -q "$out_dir" -b feat/gate
    write_gate_work_record "$out_dir" "$REPO"
    call_hook compact "$REPO"
    expect_rc0
    line="- 外の作業フォルダ: $out_dir(ブランチ: feat/gate)。編集は外の作業フォルダの絶対のパスに Edit と Write で行い、git とテストは bash .claude/scripts/gate-work/gate-work.sh で動かす"
    printf '%s\n' "$CTX" | grep -qxF -- "$line" || die "外の作業フォルダの行が出ていない:
$CTX"
    [ "$(printf '%s\n' "$CTX" | grep -vxF -- "$line")" = "$without" ] || die "外の作業フォルダの行のほかも変わった:
$CTX"
}

t_no_outside_folder_same() {
    local without
    setup_typical
    call_hook compact "$REPO"
    expect_rc0
    without="$CTX"
    expect_line_with "ブランチ" "- ブランチ: feat/sample"
    expect_no_line "外の作業フォルダ" "開いていない外の作業フォルダ"
    # ほかの会話が開いた外の作業フォルダは差し込まない
    git -C "$REPO" worktree add -q "$WORK/outside/gate" -b feat/gate
    write_gate_work_record "$WORK/outside/gate" "$WORK/elsewhere"
    call_hook compact "$REPO"
    expect_rc0
    [ "$CTX" = "$without" ] || die "ほかの会話の外の作業フォルダで中身が変わった:
$CTX"
}

# ---------------------------------------------------------------------
# 設定と文書のテスト。リポジトリの最上位のファイルを読むだけで、書き換えない

# settings.json を JSON::PP で読み、<確かめること> の問題を1行ずつ出す。問題が無ければ何も出さない
settings_problems() { # <window|session_start|no_model>
    perl -MJSON::PP -e '
        my ($file, $mode) = @ARGV;
        open my $fh, "<:raw", $file or do { print "settings.json が読めない: $file\n"; exit 0 };
        local $/; my $text = <$fh>; close $fh;
        my $s = eval { JSON::PP->new->utf8->decode($text) };
        unless (ref $s eq "HASH") { print "settings.json が JSON のオブジェクトとして読めない: $file\n"; exit 0 }
        if ($mode eq "window") {
            my $env = $s->{env};
            unless (ref $env eq "HASH" && exists $env->{CLAUDE_CODE_AUTO_COMPACT_WINDOW}) {
                print "env に CLAUDE_CODE_AUTO_COMPACT_WINDOW が無い\n"; exit 0;
            }
            my $enc = JSON::PP->new->allow_nonref->encode($env->{CLAUDE_CODE_AUTO_COMPACT_WINDOW});
            print "env の CLAUDE_CODE_AUTO_COMPACT_WINDOW が文字列の \"250000\" でない: $enc\n"
                unless $enc eq q{"250000"};
        } elsif ($mode eq "session_start") {
            my $hooks = $s->{hooks};
            my $ss = ref $hooks eq "HASH" ? $hooks->{SessionStart} : undef;
            unless (ref $ss eq "ARRAY") { print "hooks.SessionStart が配列でない\n"; exit 0 }
            my $want_compact = q{bash "${CLAUDE_PROJECT_DIR}/.claude/hooks/restore-after-compact.sh"};
            my $want_registry = q{bash "${CLAUDE_PROJECT_DIR}/.claude/hooks/session-registry.sh"};
            my ($compact, $registry) = (0, 0);
            for my $e (@$ss) {
                next unless ref $e eq "HASH" && ref $e->{hooks} eq "ARRAY";
                for my $h (@{ $e->{hooks} }) {
                    next unless ref $h eq "HASH" && ($h->{type} // "") eq "command";
                    my $c = $h->{command} // "";
                    $compact++ if defined $e->{matcher} && $e->{matcher} eq "compact"
                        && $c eq $want_compact && ($h->{timeout} // 0) == 10;
                    $registry++ if !exists $e->{matcher} && $c eq $want_registry;
                }
            }
            print "SessionStart に、matcher compact で restore-after-compact.sh を timeout 10 で呼ぶ項目が1つでない($compact 個)\n"
                unless $compact == 1;
            print "SessionStart に、matcher の無い session-registry.sh の項目が無い\n" unless $registry >= 1;
        } elsif ($mode eq "no_model") {
            for my $k (qw(model effortLevel)) {
                print "settings.json に $k のキーがある\n" if exists $s->{$k};
            }
        } else {
            print "確かめることの名前が違う: $mode\n";
        }
    ' -- "$SETTINGS" "$1"
}

# 文書を読み、<確かめること> の問題を1行ずつ出す。問題が無ければ何も出さない
#   model <ファイル> <model の値>: frontmatter の model の行が「model: <値>」である
#   compact <ファイル> <項目>...: 「# Compact instructions」の節に、項目ごとに、| で区切った言葉をすべて含む
#     「- 」の行がある。「- 」の行の数が項目の数と同じ。項目が「=」で始まるときは、節のどこかにその言葉がある
doc_problems() { # <model|compact> <ファイル> <引数>...
    perl -e '
        my ($mode, $file, @args) = @ARGV;
        open my $fh, "<:raw", $file or do { print "読めない: $file\n"; exit 0 };
        my @lines = map { s/\r?\n\z//r } <$fh>;
        close $fh;
        my (@front, @body);
        if (@lines && $lines[0] eq "---") {
            my $i = 1;
            $i++ while $i < @lines && $lines[$i] ne "---";
            @front = @lines[1 .. $i - 1];
            @body = @lines[$i + 1 .. $#lines];
        } else {
            @body = @lines;
        }
        if ($mode eq "model") {
            my @m = grep { /\Amodel:/ } @front;
            print "frontmatter の model の行が「model: $args[0]」でない: @m\n"
                unless @m == 1 && $m[0] eq "model: $args[0]";
        } elsif ($mode eq "compact") {
            my ($in, @sec) = (0);
            for (@body) {
                if ($_ eq "# Compact instructions") { $in = 1; next }
                last if $in && /\A# /;
                push @sec, $_ if $in;
            }
            unless ($in) { print "「# Compact instructions」の節が無い: $file\n"; exit 0 }
            my @bullets = grep { /\A- / } @sec;
            my $items = 0;
            for my $item (@args) {
                if ($item =~ /\A=(.*)\z/s) {
                    my $w = $1;
                    print "節に「$w」が無い\n" unless grep { index($_, $w) >= 0 } @sec;
                    next;
                }
                $items++;
                my @words = split /\|/, $item;
                my $hit = grep { my $l = $_; !grep { index($l, $_) < 0 } @words } @bullets;
                print "節に、「" . join("」「", @words) . "」をすべて含む「- 」の行が無い\n" unless $hit;
            }
            print "節の「- 」の行の数が " . scalar(@bullets) . " で、項目の数 $items と違う\n"
                unless @bullets == $items;
        } else {
            print "確かめることの名前が違う: $mode\n";
        }
    ' -- "$@"
}

expect_no_problems() { # <問題の出力>
    [ -z "$1" ] || die "$1"
}

t_settings_compact_window() {
    expect_no_problems "$(settings_problems window)"
}

t_settings_session_start() {
    expect_no_problems "$(settings_problems session_start)"
}

t_settings_no_model_keys() {
    expect_no_problems "$(settings_problems no_model)"
    expect_no_problems "$(doc_problems model "$ACCEPTANCE_REVIEWER" opus)"
}

t_claude_md_compact_instructions() {
    expect_no_problems "$(doc_problems compact "$CLAUDE_MD" \
        '実行中のスキルの名前|手順のどこにいるか|Step の番号' \
        'Issue の番号|作業のブランチ|PR の番号' \
        '/ship-it|同じ失敗が続いた回数' \
        '/memory-inspect-now|どの手順にいるか|何番目の組まで尋ねたか|「消す」と答えたメモリファイルの名前|SHA-256|「点検を中止する」を選んだかどうか' \
        '答えを待っている問いの全文|まだ Issue の本文に書いていないもの' \
        '所有者が会話で伝えたこと|まだ作業に使っていないもの' \
        '補助役の会話なら|識別の欄の全部|REVIEW_ID|判定' \
        '=要約のそれ以外の部分を短くする' \
        '=審査役に渡す材料(Issue の「どうなれば解決か」、差分の全文)を要約で置き換えない')"
}

# ---------------------------------------------------------------------

# 知らない名前を選んだら、何も流さずに失敗する
for want in ${KP_TEST_CASE:-}; do
    case "$want" in
        t_*) declare -F "$want" >/dev/null && continue ;;
    esac
    echo "どの場合にも合わない名前: $want" >&2
    exit 2
done

echo "--- 圧縮のあとに作業の状態を差し込む"
run_test "compact のとき、作業フォルダ・ブランチ・Issue の番号が出る" t_compact_outputs_state
run_test "Issue の記録が無いとき、Issue の番号を飛ばしたことを1行書く" t_no_issue_record_skips_issue
run_test "出力に、実行中のスキルの SKILL.md を読み直す決まりと、ファイルの状態を正とする決まりと、所有者に尋ね直さない決まりが入る" t_rules_in_output
run_test "cwd が下のディレクトリでも、最上位を作業フォルダにする" t_subdir_cwd
run_test "外の作業フォルダがあるときは、その場所とブランチと、編集と git とテストの動かし方の1行を差し込む" t_outside_folder_line
run_test "外の作業フォルダが無いときは今と同じ中身を差し込む" t_no_outside_folder_same

echo "--- 並行作業の記録に触れない"
run_test "並行作業の記録の sessions/ と issues/ が書き換わらない" t_state_records_unchanged

echo "--- 動かない場面と、作業を止めない"
run_test "source が startup のとき何も出さない" t_startup_outputs_nothing
run_test "入力に agent_id があるとき何も出さない" t_agent_id_outputs_nothing
run_test "git のリポジトリの外で何も出さない" t_outside_git_outputs_nothing
run_test "Issue の記録の1つが壊れていても終了コード0で、ほかの記録の番号を出す" t_broken_issue_record

echo "--- 全員に同じく効く設定"
run_test "settings.json の env の CLAUDE_CODE_AUTO_COMPACT_WINDOW が \"250000\"" t_settings_compact_window
run_test "SessionStart に matcher compact で restore-after-compact.sh を呼ぶ項目があり、matcher の無い session-registry.sh の項目が残っている" t_settings_session_start
run_test "settings.json に model と effortLevel のキーが無く、acceptance-reviewer.md の model が版を持たない opus" t_settings_no_model_keys

echo "--- 要約のあとに作業を続けるための文書"
run_test "CLAUDE.md に # Compact instructions の節があり、7つの項目の言葉が入っている" t_claude_md_compact_instructions

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
