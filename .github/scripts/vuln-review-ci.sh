#!/usr/bin/env bash
# =====================================================================
# PR の脆弱性の審査を、CI の中の Claude で行う(ワークフロー vuln-review-ci.yaml)
#
# 使い方: bash vuln-review-ci.sh <サブコマンド> [引数…]
#   main を取り出した作業フォルダの最上位で動かす。PR のコードは git の中身として読むだけで、実行しない。
#
# サブコマンド(ワークフローの手順の順):
#   select
#     審査する PR の番号を選び、GITHUB_OUTPUT に prs=<番号の JSON の配列> を書く。
#     環境変数: GH_TOKEN GITHUB_REPOSITORY EVENT_NAME RUN_HEAD_SHA(workflow_run のとき) DISPATCH_PR(workflow_dispatch のとき)
#     - workflow_dispatch: DISPATCH_PR の PR を、作者によらず選ぶ。所有者が決めて動かすためである
#     - workflow_run: head が RUN_HEAD_SHA の開いた PR のうち、下の決まりに当たるものを選ぶ
#     - schedule: 開いた PR のうち、下の決まりに当たるものをすべて選ぶ。審査が要るかは check が決める
#     決まり: 作者がこのリポジトリの所有者か共同作業者(author_association が OWNER MEMBER COLLABORATOR)か、
#       作者が dependabot[bot] か keirekipro-ci[bot] で、このリポジトリのブランチから出した PR であること。
#       ブランチの名前が canary/ で始まる PR と、canary のラベルの付いた PR は選ばない(赤を確かめるカナリアのため)。
#       外の人の PR を選ばないのは、審査で Claude の利用料が減るためと、PR の中の文で審査役を欺く道があるためである。
#       外の人の PR は、所有者が workflow_dispatch で審査させる
#   check <PR の番号>
#     PR の今の head を読み、check-vuln-review.sh で、合う記録があるかを調べる。
#     GITHUB_OUTPUT に head=<コミット> と need=<true|false> を書く。調べられなければ終了コード1で終わる
#   prepare <PR の番号> <head のコミット>
#     非公開のリポジトリの PR の状態を読み、審査するかを決め、審査するなら材料を作る。
#     GITHUB_OUTPUT に action=<review|skip> と reason=<語> を書く。
#     環境変数: FINDINGS_TOKEN(非公開のリポジトリを読むトークン) FINDINGS_REPO RUNNER_TEMP AGAIN(true なら回数で止めない)
#     審査しない場合(reason):
#       remaining : 前の審査で指摘が残り、そのあと PR のアプリのコードの変更が変わっていない
#       recorded  : 同じ head を CI で審査して記録を付けた。検査が動き直すのを待つ
#       limit     : 指摘が残った審査が3回続いた
#       stuck     : 同じ変更の審査が3回続けて済まなかった
#   run
#     prepare が作った材料で、受け持ちごとに Claude を1回ずつ動かし、報告を確かめて結果をまとめる。
#     GITHUB_OUTPUT に publish=<true|false> を書く。結果は RUNNER_TEMP の下のファイルに置き、ログに出さない。
#     環境変数: CLAUDE_CODE_OAUTH_TOKEN RUNNER_TEMP
#   publish <PR の番号>
#     run の結果を書く。指摘が無ければ PR に CI の記録のコメントを付ける(同じ App のコメントがあれば書き換える)。
#     どの結果でも、非公開のリポジトリの prs/<PR の番号>.md に、結果と状態を書く。
#     環境変数: GH_TOKEN(PR にコメントを書くトークン) FINDINGS_TOKEN(非公開のリポジトリに書くトークン)
#       FINDINGS_REPO GITHUB_REPOSITORY RUNNER_TEMP
#
# 指摘の中身と審査役の報告は、PR、コミット、ログ、Summary、成果物に出さない。公開のリポジトリの記録は、
# 認証すれば誰でも読めるためである。非公開のリポジトリにだけ書く。
#
# テスト: .github/scripts/tests/test-vuln-review-ci.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_TREE="$SELF_DIR/vuln-review-app-tree.pl"
CHECK="$SELF_DIR/check-vuln-review.sh"
# 審査役の指示の文書。main を取り出した作業フォルダの最上位からの場所である
REVIEWER=.claude/agents/vuln-reviewer.md
NAMESPACE=keirekipro-vuln-review
CI_LOGIN='keirekipro-ci[bot]'
# 差分のファイル1つの上限。審査役が1回の Read で1つを読み切れる大きさにする
DIFF_MAX_LINES=1000
DIFF_MAX_BYTES=40960
DIFF_MAX_LINE_LENGTH=1000
# 1人の審査役が受け持つ差分のファイルの合計の上限(バイト)。差分のファイル4つ分にする
PART_MAX_BYTES=$((DIFF_MAX_BYTES * 4))
# 指摘が残った審査がこの回数続いたら、AGAIN が無ければ審査を始めない
REMAINING_LIMIT=3
# 同じ変更の審査がこの回数続けて済まなかったら、AGAIN が無ければ審査を始めない
INCOMPLETE_LIMIT=3
CLAUDE_TIMEOUT=60m
CLAUDE_MAX_TURNS=200

die() {
    echo "::error::vuln-review-ci: $1" >&2
    exit 1
}

# 使い方: output <名前>=<値>…   GITHUB_OUTPUT に書く
output() {
    [ -n "${GITHUB_OUTPUT:-}" ] || die "GITHUB_OUTPUT がありません"
    printf '%s\n' "$@" >>"$GITHUB_OUTPUT" || die "GITHUB_OUTPUT に書けません"
}

# 審査の作業のフォルダ。prepare が作り、run と publish が読む
work_dir() {
    [ -n "${RUNNER_TEMP:-}" ] && [ -d "$RUNNER_TEMP" ] || die "RUNNER_TEMP のフォルダがありません"
    echo "$(cd "$RUNNER_TEMP" && pwd)/vuln-review-ci"
}

check_pr_number() {
    [[ "${1:-}" =~ ^[1-9][0-9]*$ ]] || die "PR の番号の形が違います: ${1:-}"
}

# --- select --------------------------------------------------------------------

cmd_select() {
    local pulls prs
    [ -n "${GITHUB_REPOSITORY:-}" ] || die "GITHUB_REPOSITORY がありません"
    case "${EVENT_NAME:-}" in
    workflow_dispatch)
        check_pr_number "${DISPATCH_PR:-}"
        pulls=$(gh api "repos/$GITHUB_REPOSITORY/pulls/$DISPATCH_PR" 2>/dev/null) || die "PR #$DISPATCH_PR を読めません"
        ;;
    workflow_run | schedule)
        pulls=$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls?state=open&per_page=100" 2>/dev/null) ||
            die "開いた PR の一覧を読めません"
        ;;
    *) die "選び方の分からないイベントです: ${EVENT_NAME:-}" ;;
    esac
    prs=$(printf '%s' "$pulls" | perl -MJSON::PP -e '
        my ($event, $sha, $repo) = @ARGV;
        my $json = JSON::PP->new->utf8;
        my @pulls;
        my $ok = eval {
            $json->incr_parse(do { local $/; <STDIN> });
            while (defined(my $page = $json->incr_parse)) {
                push @pulls, ref $page eq "ARRAY" ? @$page : $page;
            }
            1;
        };
        exit 2 unless $ok;
        my %trusted_association = map { $_ => 1 } qw(OWNER MEMBER COLLABORATOR);
        my %trusted_bot = map { $_ => 1 } ("dependabot[bot]", "keirekipro-ci[bot]");
        my @out;
        for my $p (@pulls) {
            exit 2 unless ref $p eq "HASH" && defined $p->{number} && $p->{number} =~ /\A[1-9][0-9]*\z/;
            if ($event eq "workflow_dispatch") {
                exit 3 unless ($p->{state} // "") eq "open";
                push @out, $p->{number} + 0;
                next;
            }
            next unless ($p->{state} // "") eq "open";
            my $head = ref $p->{head} eq "HASH" ? $p->{head} : {};
            next if $event eq "workflow_run" && ($head->{sha} // "") ne $sha;
            my $user = ref $p->{user} eq "HASH" ? $p->{user} : {};
            my $head_repo = ref $head->{repo} eq "HASH" ? ($head->{repo}{full_name} // "") : "";
            my $trusted = $trusted_association{ $p->{author_association} // "" }
                || ($trusted_bot{ $user->{login} // "" } && ($user->{type} // "") eq "Bot" && $head_repo eq $repo);
            next unless $trusted;
            next if ($head->{ref} // "") =~ m{\Acanary/};
            next if grep { ref $_ eq "HASH" && ($_->{name} // "") eq "canary" } @{ $p->{labels} || [] };
            push @out, $p->{number} + 0;
        }
        print JSON::PP->new->canonical->encode([sort { $a <=> $b } @out]);
    ' "$EVENT_NAME" "${RUN_HEAD_SHA:-}" "$GITHUB_REPOSITORY")
    case "$?" in
    0) ;;
    3) die "PR #$DISPATCH_PR は開いていません" ;;
    *) die "PR の一覧の形が違います" ;;
    esac
    echo "審査の候補の PR: $prs"
    output "prs=$prs"
}

# --- check ---------------------------------------------------------------------

cmd_check() {
    local pr="${1:-}" head rc=0
    check_pr_number "$pr"
    [ -n "${GITHUB_REPOSITORY:-}" ] || die "GITHUB_REPOSITORY がありません"
    head=$(gh api "repos/$GITHUB_REPOSITORY/pulls/$pr" 2>/dev/null | perl -MJSON::PP -e '
        my $p = eval { JSON::PP->new->utf8->decode(do { local $/; <STDIN> }) };
        exit 2 unless ref $p eq "HASH" && ref $p->{head} eq "HASH";
        print $p->{head}{sha} // "" if ($p->{state} // "") eq "open";
    ') || die "PR #$pr を読めません"
    if [ -z "$head" ]; then
        echo "PR #$pr は開いていないので、審査しません"
        output "need=false"
        return 0
    fi
    [[ "$head" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "PR #$pr の head の形が違います"
    # 判定の文は ::error:: の形で出るので、この手順のログに出さない
    bash "$CHECK" "$pr" "$head" >/dev/null 2>&1 || rc=$?
    case "$rc" in
    0)
        echo "PR #$pr: 審査は要らないか、合う記録があります"
        output "head=$head" "need=false"
        ;;
    1)
        echo "PR #$pr: 審査が要ります"
        output "head=$head" "need=true"
        ;;
    *) die "PR #$pr の審査の記録を調べられません" ;;
    esac
}

# --- prepare -------------------------------------------------------------------

# 使い方: split_diff <フォルダ> < <差分>   差分を上限の大きさのファイルに分けて書き、ファイルの名前を並べて出す。
#   1000文字を超える行は折り返し、続きの行の頭に「\> 」を付ける。ファイルの差分の途中で次の差分のファイルに移るときは、
#   次の差分のファイルの1行目に、そのファイルの差分の見出し(diff --git の行)の写しを、頭に「\| 」を付けて書く
split_diff() {
    perl -e '
        my ($dir, $max_lines, $max_bytes, $max_length) = @ARGV;
        my ($n, $lines, $bytes, $out) = (0, 0, 0, undef);
        my @names;
        sub next_file {
            if ($out) { close $out or exit 2 }
            $n++;
            my $name = sprintf "%03d.diff", $n;
            open $out, ">:raw", "$dir/$name" or exit 2;
            push @names, $name;
            ($lines, $bytes) = (0, 0);
        }
        sub cut_at {
            my ($s, $cut) = @_;
            $cut-- while $cut > 1 && (ord(substr $s, $cut, 1) & 0xC0) == 0x80;
            return $cut;
        }
        sub put {
            print {$out} "$_[0]\n" or exit 2;
            $lines++;
            $bytes += length($_[0]) + 1;
        }
        binmode STDIN;
        my $heading;
        while (my $line = <STDIN>) {
            $line =~ s/\n\z//;
            my $is_heading = $line =~ /\Adiff --git /;
            $heading = $line if $is_heading;
            my @parts;
            my $head = "";
            while (length($head) + length($line) > $max_length) {
                my $cut = cut_at($line, $max_length - length $head);
                push @parts, $head . substr($line, 0, $cut);
                $line = substr $line, $cut;
                $head = "\\> ";
            }
            push @parts, $head . $line;
            for my $i (0 .. $#parts) {
                my $size = length($parts[$i]) + 1;
                if (!$out || $lines + 1 > $max_lines || $bytes + $size > $max_bytes) {
                    next_file();
                    if (defined $heading && !($i == 0 && $is_heading)) {
                        put("\\| " . substr($heading, 0, cut_at($heading, $max_length - 3)));
                    }
                }
                put($parts[$i]);
            }
        }
        next_file() unless $out;
        close $out or exit 2;
        print "$_\n" for @names;
    ' "$1" "$DIFF_MAX_LINES" "$DIFF_MAX_BYTES" "$DIFF_MAX_LINE_LENGTH"
}

# 使い方: write_copy <木> <書き出す先のフォルダ>   木のファイルを書き出す。シンボリックリンク、submodule、
#   .claude/ の下、CLAUDE.md、CLAUDE.local.md、AGENTS.md は書き出さず、差分でだけ渡す。審査するコードの中の指示の文書を、
#   Claude Code が審査役に読み込ませないようにするためである
write_copy() {
    local index="$WORK/index"
    rm -f "$index"
    GIT_INDEX_FILE="$index" git read-tree "$1" || return 2
    GIT_INDEX_FILE="$index" git ls-files -s -z |
        perl -0 -ne '
            chomp;
            my ($mode, $path) = /\A(\d+) \S+ \d+\t(.*)\z/s or exit 2;
            next if $mode eq "120000" || $mode eq "160000";
            next if $path =~ m{(?:\A|/)\.claude/}i;
            next if $path =~ m{(?:\A|/)(?:CLAUDE|CLAUDE\.local|AGENTS)\.md\z}i;
            print "$path\0";
        ' |
        GIT_INDEX_FILE="$index" git checkout-index -z --stdin --prefix="$2/" || return 2
}

# 使い方: part_ranges <差分のフォルダ> <差分のファイルの数>
#   差分のファイルを番号の順に受け持ちに分け、受け持ちごとに「最初の番号 最後の番号」を1行ずつ出す
part_ranges() {
    perl -e '
        my ($dir, $count, $max) = @ARGV;
        my ($first, $bytes) = (1, 0);
        for my $n (1 .. $count) {
            my $size = -s sprintf("%s/%03d.diff", $dir, $n);
            defined $size or exit 2;
            if ($n > $first && $bytes + $size > $max) {
                print "$first ", $n - 1, "\n";
                ($first, $bytes) = ($n, 0);
            }
            $bytes += $size;
        }
        print "$first $count\n";
    ' "$1" "$2" "$PART_MAX_BYTES"
}

# 使い方: request_text <審査の番号> <材料のフォルダ> <差分のファイルの数> <受け持ちの番号> <受け持ちの数> <最初の番号> <最後の番号>
#   審査役に渡す依頼文を出す。受け持ちが1つのときは、受け持ちの欄を書かない
request_text() {
    local files
    files="diff/001.diff から diff/$(printf '%03d' "$3").diff までの $3 個"
    printf '%s\n' \
        "脆弱性の審査をしてください。" \
        "" \
        "- REVIEW_ID: $1" \
        "- 材料のフォルダ: $2"
    if [ "$5" -gt 1 ]; then
        printf '%s\n' \
            "- 受け持ち: $4 / $5" \
            "- 受け持つ差分のファイル: diff/$(printf '%03d' "$6").diff から diff/$(printf '%03d' "$7").diff までの $(($7 - $6 + 1)) 個" \
            "- 差分のファイルの全体: $files"
    else
        printf '%s\n' "- 差分のファイル: $files"
    fi
    printf '%s\n' \
        "" \
        "差分の中で、頭が「\\> 」の行は、1000文字を超えた行を折り返した続きです。前の差分の行につないで読んでください。差分のファイルの初めの差分の行にあるときは、1つ前の番号の差分のファイルの最後の行につないでください。" \
        "差分のファイルの1行目で、頭が「\\| 」の行は、1つ前の番号の差分のファイルから続くファイルの差分の見出し(diff --git の行)の写しです。差分の行ではないので、「\\> 」の行のつなぎ先にもしません。"
}

# 使い方: read_state <PR の番号> <出力のファイル>
#   非公開のリポジトリの prs/<番号>.md の1行目の状態の JSON と、ファイルの sha を出力のファイルに書く。
#   ファイルが無ければ {} を書く。読めなければ 1 を返す
read -r -d "" STATE_LINE_PERL <<'EOF' || true
    my $json = JSON::PP->new->utf8->canonical;
    my $in = do { local $/; <STDIN> };
    my $res = eval { $json->decode($in) };
    exit 2 unless ref $res eq "HASH" && defined $res->{content} && defined $res->{sha};
    (my $b64 = $res->{content}) =~ s/\s//g;
    my $text = MIME::Base64::decode_base64($b64);
    my ($line) = split /\n/, $text, 2;
    my $state = {};
    if (defined $line && $line =~ /\A<!-- vuln-review-ci-state (\{.*\}) -->\z/) {
        $state = eval { $json->decode($1) } || {};
        $state = {} unless ref $state eq "HASH";
    }
    $state->{file_sha} = $res->{sha};
    print $json->encode($state);
EOF
read_state() {
    local body rc=0
    body=$(GH_TOKEN="$FINDINGS_TOKEN" gh api "repos/$FINDINGS_REPO/contents/prs/$1.md" 2>"$WORK/state.err") || rc=$?
    if [ "$rc" -ne 0 ]; then
        if grep -q 'HTTP 404' "$WORK/state.err"; then
            echo '{}' >"$2"
            return 0
        fi
        return 1
    fi
    printf '%s' "$body" | perl -MJSON::PP -MMIME::Base64 -e "$STATE_LINE_PERL" >"$2"
}

# 使い方: state_field <状態のファイル> <欄>   状態の欄の値を出す。無ければ空を出す
state_field() {
    perl -MJSON::PP -e '
        my ($file, $key) = @ARGV;
        open my $in, "<:raw", $file or exit 2;
        my $s = JSON::PP->new->utf8->decode(do { local $/; <$in> });
        my $v = $s->{$key};
        print defined $v && !ref $v ? $v : "";
    ' "$1" "$2"
}

cmd_prepare() {
    local pr="${1:-}" head="${2:-}" main base before_tree tree change status count incomplete prev_change prev_head
    check_pr_number "$pr"
    [[ "$head" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "head のコミットの形が違います: $head"
    [ -n "${FINDINGS_TOKEN:-}" ] || die "非公開のリポジトリを読むトークンがありません"
    [ -n "${FINDINGS_REPO:-}" ] || die "FINDINGS_REPO がありません"
    WORK=$(work_dir)
    rm -rf "$WORK"
    mkdir -p "$WORK" || die "作業のフォルダを作れません"

    git fetch --no-tags --quiet origin "+refs/pull/${pr}/head:refs/vuln-review-ci/head" \
        "+refs/heads/main:refs/vuln-review-ci/main" >/dev/null 2>&1 || die "PR #$pr のコミットを取ってこられません"
    git cat-file -e "${head}^{commit}" 2>/dev/null || die "PR #$pr のコミットを読めません"
    main=$(git rev-parse --verify --quiet "refs/vuln-review-ci/main^{commit}") || die "main を読めません"
    base=$(git merge-base "$head" "$main") || die "PR と main の分かれ目を求められません"
    before_tree=$(perl "$APP_TREE" "$base") || die "分かれ目のアプリのコードの木を作れません"
    tree=$(perl "$APP_TREE" "$head") || die "PR のアプリのコードの木を作れません"
    # 分かれ目からの差分の要約。PR が変えていないファイルの変更を main から取り込んだだけなら、同じ文字になる
    change=$(git -c core.quotepath=false diff --no-color --no-ext-diff --no-textconv -M "$before_tree" "$tree" |
        git hash-object --stdin) || die "PR のアプリのコードの変更を読めません"

    read_state "$pr" "$WORK/state.json" || die "非公開のリポジトリの PR #$pr の状態を読めません"
    status=$(state_field "$WORK/state.json" status) || die "状態を読めません"
    prev_change=$(state_field "$WORK/state.json" change) || die "状態を読めません"
    prev_head=$(state_field "$WORK/state.json" head) || die "状態を読めません"
    count=$(state_field "$WORK/state.json" remaining_count) || die "状態を読めません"
    incomplete=$(state_field "$WORK/state.json" incomplete_count) || die "状態を読めません"
    [[ "$count" =~ ^[0-9]+$ ]] || count=0
    [[ "$incomplete" =~ ^[0-9]+$ ]] || incomplete=0

    if [ "${AGAIN:-false}" = true ]; then
        count=0
        incomplete=0
    else
        local reason=""
        if [ "$status" = remaining ] && [ "$prev_change" = "$change" ]; then
            reason=remaining
        elif [ "$status" = recorded ] && [ "$prev_head" = "$head" ]; then
            reason=recorded
        elif [ "$count" -ge "$REMAINING_LIMIT" ]; then
            reason=limit
        elif [ "$status" = incomplete ] && [ "$prev_change" = "$change" ] && [ "$incomplete" -ge "$INCOMPLETE_LIMIT" ]; then
            reason=stuck
        fi
        if [ -n "$reason" ]; then
            echo "PR #$pr: 審査しません($reason)"
            output "action=skip" "reason=$reason"
            return 0
        fi
    fi
    [ "$status" = incomplete ] && [ "$prev_change" = "$change" ] || incomplete=0

    # 材料を作る
    local id dir diff_files n ranges parts k first last
    id=$(perl -e 'my @c = split //, "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; print map { $c[int rand @c] } 1 .. 5')
    dir="$WORK/materials"
    mkdir -p "$dir/diff" || die "材料のフォルダを作れません"
    diff_files=$(git -c core.quotepath=false diff --no-color --no-ext-diff --no-textconv -M "$before_tree" "$tree" |
        split_diff "$dir/diff") || die "差分の材料を書けません"
    n=$(printf '%s\n' "$diff_files" | grep -c .)
    write_copy "$before_tree" "$dir/before" || die "変更の前のコードの写しを書けません"
    write_copy "$tree" "$dir/after" || die "変更のあとのコードの写しを書けません"
    printf '%s\n\n%s\n' "# 所有者が認めた指摘" "CI の審査では、所有者が認めた指摘はありません。" >"$dir/accepted.md" ||
        die "認めた指摘の控えを書けません"
    ranges=$(part_ranges "$dir/diff" "$n") || die "差分のファイルを受け持ちに分けられません"
    parts=$(printf '%s\n' "$ranges" | grep -c .)
    k=0
    while read -r first last; do
        k=$((k + 1))
        request_text "$id" "$dir" "$n" "$k" "$parts" "$first" "$last" >"$WORK/request-$k.txt" ||
            die "依頼文を書けません"
        printf '%s\n' "$first $last" >"$WORK/range-$k.txt"
    done <<<"$ranges"
    perl -MJSON::PP -e '
        my %m = @ARGV;
        $m{$_} += 0 for qw(parts remaining_count incomplete_count pr);
        print JSON::PP->new->utf8->canonical->encode(\%m);
    ' id "$id" pr "$pr" head "$head" base "$base" tree "$tree" change "$change" parts "$parts" \
        remaining_count "$count" incomplete_count "$incomplete" file_sha "$(state_field "$WORK/state.json" file_sha)" \
        >"$WORK/meta.json" || die "審査の控えを書けません"
    echo "PR #$pr: 材料を作りました(受け持ち: $parts)"
    output "action=review" "reason=ready"
}

# --- run -----------------------------------------------------------------------

# 使い方: meta <欄>   審査の控えの欄の値を出す
meta() { state_field "$WORK/meta.json" "$1"; }

# Claude の出力(stream-json)を読み、受け持ちの結果の JSON を出す perl の文。
#   引数: <審査の番号> <材料のフォルダ> <受け持つ最初の番号> <最後の番号> <timeout の終了コード>
#   status: complete(報告を読めた) incomplete(報告を確かめられない) unavailable(使用量の上限か時間切れ) key(鍵が使えない)
read -r -d '' RESULT_PERL <<'EOF' || true
    use utf8;
    use strict;
    use warnings;
    my ($review_id, $materials, $first, $last, $rc) = @ARGV;
    my $json = JSON::PP->new->utf8->canonical;
    my %kind_ok = map { $_ => 1 } qw(authentication authorization injection xss request-forgery data-exposure
        file-handling cryptography resource-exhaustion logic other);
    my (@reasons, @findings, %full_read, %models, $result);
    while (my $line = <STDIN>) {
        next unless $line =~ /\S/;
        my $o = eval { $json->decode($line) };
        next unless ref $o eq "HASH";
        my $type = $o->{type} // "";
        if ($type eq "assistant" && ref $o->{message} eq "HASH") {
            my $m = $o->{message};
            $models{ $m->{model} // "" } = 1;
            for my $c (@{ ref $m->{content} eq "ARRAY" ? $m->{content} : [] }) {
                next unless ref $c eq "HASH" && ($c->{type} // "") eq "tool_use" && ($c->{name} // "") eq "Read";
                my $in = ref $c->{input} eq "HASH" ? $c->{input} : {};
                my $path = $in->{file_path} // "";
                $path = "$materials/$path" unless $path =~ m{\A/};
                1 while $path =~ s{/\./}{/};
                # 範囲を絞らない Read: 初めの行から読み、行の数の上限が無いか、ファイルの行の数より多い
                next if defined $in->{offset} && $in->{offset} > 1;
                if (defined $in->{limit}) {
                    open my $fh, "<:raw", $path or next;
                    my $count = 0;
                    $count++ while <$fh>;
                    next if $in->{limit} < $count;
                }
                $full_read{$path} = 1;
            }
        }
        $result = $o if $type eq "result";
    }
    my $out = sub {
        my ($status, @r) = @_;
        print $json->encode({ status => $status, reasons => [@r], findings => \@findings,
            report => (ref $result eq "HASH" && !ref $result->{result} ? ($result->{result} // "") : "") });
        exit 0;
    };
    $out->("unavailable", "Claude を時間で打ち切りました") if $rc == 124 || $rc == 137;
    $out->("incomplete", "Claude の結果を読めません") unless ref $result eq "HASH";
    my $text = !ref $result->{result} ? ($result->{result} // "") : "";
    my $api = $result->{api_error_status} // "";
    $out->("key", "Claude の鍵が使えません") if $text =~ /\AFailed to authenticate/ || $api eq "401";
    $out->("unavailable", "Claude の使用量の上限に届きました") if $text =~ /\AYou've hit your/ || $api eq "429";
    $out->("incomplete", "Claude が往復の上限で止まりました") if ($result->{subtype} // "") eq "error_max_turns";
    $out->("incomplete", "Claude が最後まで動きませんでした") unless ($result->{subtype} // "") eq "success" && !$result->{is_error};

    # モデル: 応答したモデルがすべて Opus の系統であること。<synthetic> は Claude Code が自分で書いた応答である
    delete @models{ "", "<synthetic>" };
    push @reasons, "審査役のモデルが Opus の系統ではありません: " . join(" ", sort keys %models)
        if !%models || grep { !/opus/i } keys %models;
    # 受け持つ差分のファイルを、範囲を絞らない Read で読んだこと
    for my $n ($first .. $last) {
        my $f = sprintf "%s/diff/%03d.diff", $materials, $n;
        push @reasons, sprintf("差分のファイルを、範囲を絞らない Read で読んでいません: diff/%03d.diff", $n)
            unless $full_read{$f};
    }

    # 報告(read-review.pl と同じ決まり)
    my $report = $text;
    $report =~ s/\r//g;
    while ($report =~ /^```[^\n]*\n(.*?)^```[ \t]*$/msg) {
        my $inner = $1;
        if ($inner =~ /^- REVIEW_ID:/m) { $report = $inner; last }
    }
    my (@head, @sections, $cur);
    for my $l (split /\n/, $report) {
        if ($l =~ /\A### FINDING[ \t]+(\d+)[ \t]*\z/) {
            $cur = { n => $1 + 0, lines => [] };
            push @sections, $cur;
        }
        elsif ($cur) { push @{ $cur->{lines} }, $l }
        else { push @head, $l }
    }
    my %h;
    for my $key (qw(REVIEW_ID READ_ALL FINDINGS)) {
        my @v = map { /\A- \Q$key\E:[ \t]*(\S+)[ \t]*\z/ ? $1 : () } @head;
        if (@v == 1) { $h{$key} = $v[0] }
        else { push @reasons, "報告の欄 $key を読めません" }
    }
    push @reasons, "報告の REVIEW_ID が審査の番号と違います" if defined $h{REVIEW_ID} && $h{REVIEW_ID} ne $review_id;
    push @reasons, "審査役が、読むと決めたコードを読み切れていません(READ_ALL: $h{READ_ALL})"
        if defined $h{READ_ALL} && $h{READ_ALL} ne "yes";
    if (defined $h{FINDINGS}) {
        if ($h{FINDINGS} !~ /\A\d+\z/) { push @reasons, "報告の欄 FINDINGS を読めません" }
        elsif ($h{FINDINGS} != @sections) {
            push @reasons, sprintf "FINDINGS の数(%d)と、指摘の数(%d)が違います", $h{FINDINGS}, scalar @sections;
        }
    }
    my $expect = 1;
    for my $s (@sections) {
        my $n = $s->{n};
        push @reasons, "指摘の番号が順に並んでいません: FINDING $n" if $n != $expect;
        $expect++;
        my (%f, @desc, @bad);
        for my $l (@{ $s->{lines} }) {
            if ($l =~ /\A- (KIND|PLACE|SAME_AS):[ \t]*(.*?)[ \t]*\z/) {
                push @bad, $1 if exists $f{$1};
                $f{$1} = $2;
            }
            else { push @desc, $l }
        }
        my $desc = join "\n", @desc;
        $desc =~ s/\A\s+//;
        $desc =~ s/\s+\z//;
        push @bad, "KIND" unless defined $f{KIND} && $kind_ok{ $f{KIND} };
        push @bad, "PLACE" unless defined $f{PLACE} && $f{PLACE} =~ /\A\S+:\d+(?:-\d+)?\z/;
        push @bad, "SAME_AS" unless defined $f{SAME_AS} && $f{SAME_AS} =~ /\A(?:none|[A-Za-z0-9]+-\d+)\z/;
        push @bad, "説明" unless length $desc;
        my %u;
        @bad = grep { !$u{$_}++ } @bad;
        if (@bad) {
            push @reasons, "FINDING $n の欄を読めません: " . join(" ", @bad);
            next;
        }
        push @findings, { kind => $f{KIND}, place => $f{PLACE}, description => $desc };
    }
    $out->(@reasons ? "incomplete" : "complete", @reasons);
EOF

cmd_run() {
    local id dir parts k first last rc key cli bin
    WORK=$(work_dir)
    [ -f "$WORK/meta.json" ] || die "審査の控えがありません。prepare を先に動かしてください"
    [ -f "$REVIEWER" ] || die "審査役の指示の文書がありません: $REVIEWER"
    id=$(meta id) || die "審査の控えを読めません"
    parts=$(meta parts) || die "審査の控えを読めません"
    dir="$WORK/materials"
    key="${CLAUDE_CODE_OAUTH_TOKEN:-}"
    [ -n "$key" ] || die "Claude の鍵がありません"
    bin=$(command -v claude) || die "Claude の CLI が PATH にありません"
    cli="$(dirname "$bin"):/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

    # 審査役の指示: vuln-reviewer.md の、冒頭の設定(--- で囲んだ部分)のあとの本文
    perl -0777 -ne 's/\A---\n.*?\n---\n//s or exit 2; print' "$REVIEWER" >"$WORK/reviewer.md" ||
        die "審査役の指示の文書を読めません"
    mkdir -p "$WORK/home" "$WORK/config" || die "Claude の設定のフォルダを作れません"
    # 材料のフォルダの外の読み書きを断る。--tools に Bash と書き換えの道具を入れないので、Claude はコマンドを動かせず、
    # ファイルを書き換えられない。deny は念のための重ねである
    perl -MJSON::PP -e '
        my ($home, $config) = @ARGV;
        print JSON::PP->new->canonical->encode({
            disableAllHooks => JSON::PP::true,
            permissions => {
                blockReadsOutsideWorkingDirectories => JSON::PP::true,
                blockWritesOutsideWorkingDirectories => JSON::PP::true,
                deny => ["Bash", "Edit", "Write", "WebFetch", "WebSearch", "Read(//proc/**)", "Read(//sys/**)",
                    "Read(/$home/**)", "Read(/$config/**)"],
            },
        });
    ' "$WORK/home" "$WORK/config" >"$WORK/settings.json" || die "Claude の設定のファイルを書けません"

    for ((k = 1; k <= parts; k++)); do
        read -r first last <"$WORK/range-$k.txt" || die "受け持ちの範囲を読めません"
        cat "$WORK/reviewer.md" - "$WORK/request-$k.txt" <<<$'\n---\n' >"$WORK/input-$k.txt" ||
            die "Claude に渡す文を作れません"
        rc=0
        (
            cd "$dir" || exit 2
            exec timeout --kill-after=1m "$CLAUDE_TIMEOUT" env -i PATH="$cli" HOME="$WORK/home" \
                CLAUDE_CONFIG_DIR="$WORK/config" CLAUDE_CODE_OAUTH_TOKEN="$key" "$bin" -p \
                --model opus --output-format stream-json --verbose \
                --tools Read,Grep,Glob --strict-mcp-config --max-turns "$CLAUDE_MAX_TURNS" \
                --setting-sources user --settings "$WORK/settings.json" \
                <"$WORK/input-$k.txt" >"$WORK/stream-$k.jsonl" 2>"$WORK/stderr-$k.txt"
        ) || rc=$?
        perl -MJSON::PP -e "$RESULT_PERL" "$id" "$dir" "$first" "$last" "$rc" <"$WORK/stream-$k.jsonl" \
            >"$WORK/part-$k.json" || die "受け持ち $k の結果を読めません"
        echo "受け持ち $k/$parts: $(state_field "$WORK/part-$k.json" status)"
        case "$(state_field "$WORK/part-$k.json" status)" in
        key) die "Claude の鍵が使えません。所有者が secrets.CLAUDE_CODE_OAUTH_TOKEN を確かめてください" ;;
        unavailable) break ;;
        esac
    done

    # 受け持ちの結果をまとめる。すべて complete で指摘が無ければ recorded、指摘があれば remaining、
    # どれかが incomplete なら incomplete、使用量の上限か時間切れなら unavailable にする
    perl -MJSON::PP -e '
        use utf8;
        my ($work, $parts) = @ARGV;
        my $json = JSON::PP->new->utf8->canonical;
        my (@findings, @reasons, @reports, %seen);
        for my $k (1 .. $parts) {
            my $file = "$work/part-$k.json";
            unless (-f $file) { push @reasons, "受け持ち $k を審査していません"; $seen{unavailable} = 1; next }
            open my $in, "<:raw", $file or exit 2;
            my $p = $json->decode(do { local $/; <$in> });
            $seen{ $p->{status} } = 1;
            push @findings, @{ $p->{findings} };
            push @reasons, map { "受け持ち $k: $_" } @{ $p->{reasons} };
            push @reports, { part => $k, report => $p->{report} };
        }
        my $status = $seen{unavailable} ? "unavailable" : $seen{incomplete} ? "incomplete" : @findings ? "remaining" : "recorded";
        print $json->encode({ status => $status, findings => \@findings, reasons => \@reasons, reports => \@reports });
    ' "$WORK" "$parts" >"$WORK/outcome.json" || die "審査の結果をまとめられません"
    rm -f "$WORK"/stream-*.jsonl "$WORK"/stderr-*.txt
    rm -rf "${WORK:?}/home" "${WORK:?}/config"

    if [ "$(state_field "$WORK/outcome.json" status)" = unavailable ]; then
        echo "Claude を使えなかったので、結果を書きません。次の見直しで審査し直します"
        output "publish=false"
        return 0
    fi
    output "publish=true"
}

# --- publish -------------------------------------------------------------------

# 使い方: post_record <PR の番号> <B0> <D>   PR に CI の記録のコメントを付ける。App が書いた記録のコメントがあれば書き換える
post_record() {
    local pr="$1" body comment_id pages
    body=$(printf '%s\n\n%s\n' "CI の Claude が脆弱性を審査し、指摘はありませんでした。" \
        "<!-- $NAMESPACE v1 ci $2 $3 -->")
    pages=$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues/$pr/comments?per_page=100" 2>/dev/null) ||
        die "PR #$pr のコメントを読めません"
    comment_id=$(printf '%s' "$pages" | perl -MJSON::PP -e '
        my ($login, $mark) = @ARGV;
        my $json = JSON::PP->new->utf8;
        $json->incr_parse(do { local $/; <STDIN> });
        my $id = "";
        while (defined(my $page = $json->incr_parse)) {
            for my $c (ref $page eq "ARRAY" ? @$page : ()) {
                next unless ref $c eq "HASH" && ref $c->{user} eq "HASH";
                next unless ($c->{user}{login} // "") eq $login && index($c->{body} // "", $mark) >= 0;
                $id = $c->{id};
            }
        }
        print $id;
    ' "$CI_LOGIN" "<!-- $NAMESPACE v1 ci ") || die "PR #$pr のコメントを読めません"
    if [ -n "$comment_id" ]; then
        gh api --method PATCH "repos/$GITHUB_REPOSITORY/issues/comments/$comment_id" -f body="$body" >/dev/null 2>&1 ||
            die "PR #$pr の記録のコメントを書き換えられません"
    else
        gh api --method POST "repos/$GITHUB_REPOSITORY/issues/$pr/comments" -f body="$body" >/dev/null 2>&1 ||
            die "PR #$pr に記録のコメントを付けられません"
    fi
}

cmd_publish() {
    local pr="${1:-}" status content file_sha
    check_pr_number "$pr"
    [ -n "${FINDINGS_TOKEN:-}" ] || die "非公開のリポジトリに書くトークンがありません"
    [ -n "${FINDINGS_REPO:-}" ] || die "FINDINGS_REPO がありません"
    [ -n "${GITHUB_REPOSITORY:-}" ] || die "GITHUB_REPOSITORY がありません"
    WORK=$(work_dir)
    [ -f "$WORK/outcome.json" ] && [ -f "$WORK/meta.json" ] || die "審査の結果がありません。run を先に動かしてください"
    [ "$(meta pr)" = "$pr" ] || die "審査の控えの PR の番号が違います"
    status=$(state_field "$WORK/outcome.json" status) || die "審査の結果を読めません"

    if [ "$status" = recorded ]; then
        post_record "$pr" "$(meta base)" "$(meta tree)"
    fi

    # 非公開のリポジトリの prs/<番号>.md。1行目に状態を書き、そのあとに結果を人が読める形で書く
    content=$(perl -MJSON::PP -MMIME::Base64 -e '
        my ($meta_file, $outcome_file, $now) = @ARGV;
        # 文の中の日本語の文字の値を文字として扱い、書き出す前に UTF-8 のバイトに直す
        use utf8;
        my $json = JSON::PP->new->utf8->canonical;
        my $read = sub { open my $in, "<:raw", $_[0] or exit 2; $json->decode(do { local $/; <$in> }) };
        my $m = $read->($meta_file);
        my $o = $read->($outcome_file);
        my $status = $o->{status};
        my %state = (status => $status, change => $m->{change}, head => $m->{head}, base => $m->{base},
            tree => $m->{tree}, review_id => $m->{id}, updated_at => $now,
            remaining_count => $status eq "remaining" ? $m->{remaining_count} + 1 : $status eq "recorded" ? 0 : $m->{remaining_count},
            incomplete_count => $status eq "incomplete" ? $m->{incomplete_count} + 1 : 0);
        my $t = "<!-- vuln-review-ci-state " . $json->encode(\%state) . " -->\n";
        my %title = (recorded => "指摘はありません", remaining => "指摘があります", incomplete => "審査が済みませんでした");
        $t .= "# PR #$m->{pr} の脆弱性の審査: $title{$status}\n\n";
        $t .= "- 審査の番号: $m->{id}\n- head: $m->{head}\n- 分かれ目: $m->{base}\n- 審査した時刻: $now\n";
        $t .= "- 指摘が残った審査が続いた回数: $state{remaining_count}\n" if $status eq "remaining";
        $t .= "- 審査が続けて済まなかった回数: $state{incomplete_count}\n" if $status eq "incomplete";
        $t .= "\n";
        if (@{ $o->{reasons} }) {
            $t .= "## 審査が済まなかった理由\n\n" . join("", map { "- $_\n" } @{ $o->{reasons} }) . "\n";
        }
        my $n = 0;
        for my $f (@{ $o->{findings} }) {
            $n++;
            $t .= "## 指摘 $n\n\n- 種類: $f->{kind}\n- 場所: $f->{place}\n\n$f->{description}\n\n";
        }
        for my $r (@{ $o->{reports} }) {
            $t .= "## 審査役の報告(受け持ち $r->{part})\n\n````markdown\n$r->{report}\n````\n\n";
        }
        utf8::encode($t);
        print encode_base64($t, "");
    ' "$WORK/meta.json" "$WORK/outcome.json" "$(date -u +%Y-%m-%dT%H:%M:%SZ)") || die "結果の文を作れません"
    file_sha=$(meta file_sha) || die "審査の控えを読めません"
    local args=(--method PUT "repos/$FINDINGS_REPO/contents/prs/$pr.md"
        -f message="PR #$pr の脆弱性の審査の結果" -f content="$content")
    [ -z "$file_sha" ] || args+=(-f sha="$file_sha")
    GH_TOKEN="$FINDINGS_TOKEN" gh api "${args[@]}" >/dev/null 2>&1 ||
        die "非公開のリポジトリに PR #$pr の結果を書けません"

    # ログと Summary には、指摘があるかを出さない。記録を付けたことは、PR のコメントで誰でも分かる
    if [ "$status" = recorded ]; then
        echo "PR #$pr: 審査の記録を PR に付けました"
    else
        echo "PR #$pr: 審査を終えました。結果は非公開のリポジトリの prs/$pr.md にあります"
    fi
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        echo "PR #$pr の脆弱性の審査を終えました。結果は PR のコメントか、非公開のリポジトリの prs/$pr.md にあります。" \
            >>"$GITHUB_STEP_SUMMARY"
    fi
}

case "${1:-}" in
select) cmd_select ;;
check) cmd_check "${2:-}" ;;
prepare) cmd_prepare "${2:-}" "${3:-}" ;;
run) cmd_run ;;
publish) cmd_publish "${2:-}" ;;
*) die "使い方: bash vuln-review-ci.sh select | check <PR> | prepare <PR> <head> | run | publish <PR>" ;;
esac
