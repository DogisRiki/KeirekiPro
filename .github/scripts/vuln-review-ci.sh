#!/usr/bin/env bash
# =====================================================================
# PR の脆弱性の審査を、CI の中の Claude で行う
#
# 使い方: bash vuln-review-ci.sh <サブコマンド> [引数…]
#   main を取り出した作業フォルダの最上位で動かす。PR のコードは git の中身として読むだけで、実行しない。
#   呼ぶのは、PR ごとに動く検査 vuln-review(vuln-review.yaml)と、所有者が PR の番号を渡して動かす
#   vuln-review-ci.yaml である。
#
# サブコマンド(ワークフローの手順の順):
#   check <PR の番号> [<head のコミット>]
#     check-vuln-review.sh で、head に合う記録があるかを調べる。head を渡さなければ、PR の今の head を GitHub から読む。
#     GITHUB_OUTPUT に head=<コミット> と changed=<true|false>(アプリのコードが変わったか)と need=<true|false>(合う記録が
#     要るのに無いか)を書く。調べられなければ終了コード1で終わる
#   allow
#     検査 vuln-review の中で、この PR をいま審査してよいかを決め、GITHUB_OUTPUT に review=<true|false> を書く。
#     環境変数: HAS_KEYS(審査に使う秘密の値がすべてあれば true) HEAD_REPO BASE_REPO HEAD_REF LABELS(ラベルの名前の JSON の配列)
#     審査しない PR:
#       - ブランチの名前が canary/ で始まるか、canary のラベルの付いた PR(赤を確かめるカナリアのため)
#       - ほかのリポジトリのブランチから出した PR(fork の PR)
#       - 秘密の値が使えない PR。fork の PR と、Dependabot が動かした検査には、Actions の秘密の値が渡らない
#     審査しない PR は、所有者が vuln-review-ci.yaml を PR の番号で動かして審査させる
#   prepare <PR の番号> <head のコミット>
#     非公開のリポジトリの PR の状態と Issue を読み、審査するかを決め、審査するなら材料を作る。
#     GITHUB_OUTPUT に action=<語> を書く。決め方は vuln-findings.pl の decide にある。
#       review : Claude に審査させる
#       settle : 前の審査の結果と、そのあとに開発者がした操作とから、Claude を動かさずに判定し直す。
#                材料を作れなかったときも settle にし、作れなかった理由を publish に書かせる
#       none   : 合う記録があり、取り消された取り下げも無いので、何もしない
#     環境変数: GH_TOKEN(PR を読むトークン) FINDINGS_TOKEN(非公開のリポジトリを読むトークン) FINDINGS_REPO
#       GITHUB_REPOSITORY STATE_KEY(保存した状態の署名の鍵) RUNNER_TEMP AGAIN(true なら回数で止めない)
#   run
#     prepare が作った材料で、受け持ちごとに Claude を動かし、報告を確かめて結果をまとめる。審査が済まなかった
#     受け持ちだけを、その場で2回まで審査し直す。済まなかった回の報告に指摘があれば、審査し直して指摘が
#     出なくても、結果を指摘ありにする。見つかった穴を、審査し直しで見落とさないためである。
#     結果は RUNNER_TEMP の下のファイルに置き、ログに出さない。
#     Claude を動かせなかったときも、理由を結果に書いて 0 で終わる。
#     環境変数: CLAUDE_CODE_OAUTH_TOKEN RUNNER_TEMP
#   publish <PR の番号>
#     審査の結果か判定し直しから、非公開のリポジトリの Issue と prs/<PR の番号>.md を書き、最後に、PR を止める指摘が
#     無ければ PR に CI の記録のコメントを付け、あれば前の記録のコメントを消す。run の結果が無いときは、
#     審査を始められなかったことを書く。
#     環境変数: GH_TOKEN(PR にコメントを書くトークン) FINDINGS_TOKEN(非公開のリポジトリに書くトークン)
#       FINDINGS_REPO GITHUB_REPOSITORY STATE_KEY RUNNER_TEMP CLAUDE_INSTALL(CLI を入れる手順の結果。failure なら理由に書く)
#
# ログの文は、審査が済んだか、指摘があったかによらず同じにする。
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
FINDINGS="$SELF_DIR/vuln-findings.pl"
READ_STATE="$SELF_DIR/read-vuln-state.sh"
# Claude が使うアカウントの一覧。main を取り出した作業フォルダの最上位からの場所である
ACCOUNTS=.github/vuln-review/claude-accounts
# 審査役の指示の文書。main を取り出した作業フォルダの最上位からの場所である
REVIEWER=.claude/agents/vuln-reviewer.md
NAMESPACE=keirekipro-vuln-review
CI_LOGIN='keirekipro-ci[bot]'
RECORD_TEXT='脆弱性の審査が済みました'
# 付けられないときと消せないときとで文を変えると、審査の結果が公開のログから分かる
RECORD_FAILURE='PR の記録のコメントを書き換えられません'
# 差分のファイル1つの上限。審査役が1回の Read で1つを読み切れる大きさにする
DIFF_MAX_LINES=1000
DIFF_MAX_BYTES=40960
DIFF_MAX_LINE_LENGTH=1000
# 1人の審査役が受け持つ差分のファイルの合計の上限(バイト)。差分のファイル4つ分にする
PART_MAX_BYTES=$((DIFF_MAX_BYTES * 4))
# run の1回の中で、1つの受け持ちを審査する回数の上限。初めの1回と、済まなかったときの審査し直しの2回である
PART_REVIEW_LIMIT=3
# run を始めてからこの秒数が過ぎたら、次の審査を始めない。最後の審査が CLAUDE_TIMEOUT まで続いても、ジョブの時間の上限
# (300分)の前に結果を書き終えるためである。環境変数は、テストで待たずに確かめるときだけ使う
RUN_START_LIMIT=${VULN_REVIEW_START_LIMIT:-12600}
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

# 使い方: give_up <理由>   部分のシェルの中で、審査を進められない理由を控えて終わる。理由は公開のログに出さず、
#   publish が非公開のリポジトリに書く
give_up() {
    printf '%s' "$1" >"$WORK/gave-up"
    exit 1
}

write_unavailable() {
    perl -MJSON::PP -e '
        print JSON::PP->new->canonical->encode({ status => "unavailable", findings => [], reasons => [$ARGV[0]], reports => [] });
    ' "$1" >"$WORK/outcome.json" || die "審査の結果を書けません"
}

check_pr_number() {
    [[ "${1:-}" =~ ^[1-9][0-9]*$ ]] || die "PR の番号の形が違います: ${1:-}"
}

cmd_check() {
    local pr="${1:-}" head="${2:-}" rc=0 result
    check_pr_number "$pr"
    if [ -z "$head" ]; then
        [ -n "${GITHUB_REPOSITORY:-}" ] || die "GITHUB_REPOSITORY がありません"
        head=$(gh api "repos/$GITHUB_REPOSITORY/pulls/$pr" 2>/dev/null | perl -MJSON::PP -e '
            my $p = eval { JSON::PP->new->utf8->decode(do { local $/; <STDIN> }) };
            exit 2 unless ref $p eq "HASH" && ref $p->{head} eq "HASH";
            print $p->{head}{sha} // "" if ($p->{state} // "") eq "open";
        ') || die "PR #$pr を読めません"
        if [ -z "$head" ]; then
            echo "PR #$pr は開いていないので、審査しません"
            output "need=false" "changed=false"
            return 0
        fi
    fi
    [[ "$head" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "PR #$pr の head の形が違います"
    result=$(mktemp) || die "一時のファイルを作れません"
    # 判定の文は ::error:: の形で出るので、この手順のログに出さない
    VULN_REVIEW_RESULT_FILE="$result" bash "$CHECK" "$pr" "$head" >/dev/null 2>&1 || rc=$?
    local answer changed=true
    answer=$(cat "$result")
    rm -f "$result"
    [ "$answer" != not-needed ] || changed=false
    case "$rc" in
    0 | 1)
        echo "PR #$pr: アプリのコードと審査の記録を調べました"
        output "head=$head" "changed=$changed" "need=$([ "$rc" -eq 1 ] && echo true || echo false)"
        ;;
    *) die "PR #$pr の審査の記録を調べられません" ;;
    esac
}

cmd_allow() {
    local review=true labeled=0
    [ -n "${BASE_REPO:-}" ] || die "BASE_REPO がありません"
    perl -MJSON::PP -e '
        my $labels = eval { JSON::PP->new->utf8->decode($ARGV[0]) };
        exit 2 unless ref $labels eq "ARRAY";
        exit((grep { defined $_ && !ref $_ && $_ eq "canary" } @$labels) ? 0 : 1);
    ' "${LABELS:-[]}" || labeled=$?
    [ "$labeled" -le 1 ] || die "ラベルの一覧の形が違います"
    if [[ "${HEAD_REF:-}" == canary/* ]] || [ "$labeled" -eq 0 ]; then
        review=false
    elif [ "${HEAD_REPO:-}" != "$BASE_REPO" ] || [ "${HAS_KEYS:-}" != true ]; then
        review=false
    fi
    echo "PR を審査するかを決めました"
    output "review=$review"
}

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

# 使い方: request_text <レビューの番号> <資料のフォルダ> <差分のファイルの数> <受け持ちの番号> <受け持ちの数> <最初の番号> <最後の番号>
#   レビュー担当の AI に渡すプロンプトを出す。受け持ちが1つのときは、受け持ちの項目を書かない
request_text() {
    local files
    files="diff/001.diff から diff/$(printf '%03d' "$3").diff までの $3 個"
    printf '%s\n' \
        "脆弱性をレビューしてください。" \
        "" \
        "- REVIEW_ID: $1" \
        "- 資料のフォルダ: $2"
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
        "差分のファイルの1行目で、頭が「\\| 」の行は、1つ前の番号の差分のファイルから続くファイルの差分の見出し(diff --git の行)のコピーです。差分の行ではないので、「\\> 」の行のつなぎ先にもしません。"
}

read_issues() {
    GH_TOKEN="$FINDINGS_TOKEN" gh api graphql --paginate -f owner="${FINDINGS_REPO%%/*}" -f name="${FINDINGS_REPO#*/}" \
        -f query="$(perl "$FINDINGS" query)" >"$1" 2>/dev/null
}

# 使い方: read_merged <Issue のファイル> <出力のファイル>   Issue に書いた PR のうち、マージ済みの PR の番号を書く
read_merged() {
    local prs number
    prs=$(perl "$FINDINGS" prs --issues="$1" --accounts="$ACCOUNTS") || return 1
    : >"$2"
    for number in $prs; do
        gh api "repos/$GITHUB_REPOSITORY/pulls/$number" >"$WORK/pr.raw" 2>/dev/null || return 1
        [ -z "$(state_field "$WORK/pr.raw" merged_at)" ] || echo "$number" >>"$2"
    done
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

# 使い方: pr_branch <PR の番号>   PR のブランチの名前を出す。フォークの PR では空を出す。
#   フォークのブランチは、Claude が Issue に記録したブランチと、名前が同じでも別のものである
pr_branch() {
    gh api "repos/$GITHUB_REPOSITORY/pulls/$1" 2>/dev/null | perl -MJSON::PP -e '
        my $pr = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        my $head = $pr->{head};
        my $repo = ref $head->{repo} eq "HASH" ? $head->{repo}{full_name} // "" : "";
        print $head->{ref} if $repo eq $ARGV[0] && $head->{ref} =~ m{\A[A-Za-z0-9._/-]+\z};
    ' "$GITHUB_REPOSITORY"
}

cmd_prepare() {
    local pr="${1:-}" head="${2:-}" main base before_tree tree change action branch targets
    check_pr_number "$pr"
    [[ "$head" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "head のコミットの形が違います: $head"
    [ -n "${FINDINGS_TOKEN:-}" ] || die "非公開のリポジトリを読むトークンがありません"
    [ -n "${FINDINGS_REPO:-}" ] || die "FINDINGS_REPO がありません"
    [ -n "${GITHUB_REPOSITORY:-}" ] || die "GITHUB_REPOSITORY がありません"
    [ -n "${STATE_KEY:-}" ] || die "保存した状態の署名の鍵がありません"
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

    bash "$READ_STATE" "$pr" "$WORK/state.json" || die "非公開のリポジトリの PR #$pr の状態を読めません"
    read_issues "$WORK/issues.json" || die "非公開のリポジトリの Issue を読めません"
    read_merged "$WORK/issues.json" "$WORK/merged" || die "Issue の PR の状態を読めません"
    branch=$(pr_branch "$pr" 2>/dev/null) || die "PR #$pr のブランチの名前を読めません"
    targets=$(perl "$FINDINGS" targets --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --branch="$branch") ||
        die "審査するかを決められません"
    perl "$FINDINGS" decide --state="$WORK/state.json" --issues="$WORK/issues.json" --accounts="$ACCOUNTS" \
        --merged="$WORK/merged" --pr="$pr" --head="$head" --base="$base" --tree="$tree" --change="$change" \
        --need="${NEED:-true}" --again="${AGAIN:-false}" --branch="$branch" >"$WORK/decision.json" || die "審査するかを決められません"
    action=$(state_field "$WORK/decision.json" action) || die "審査するかを決められません"
    if [ "$action" != review ]; then
        write_meta "" 0
        echo '{"status":"settle"}' >"$WORK/outcome.json" || die "審査の控えを書けません"
        echo "PR #$pr: 審査の準備を終えました"
        output "action=$action"
        return 0
    fi

    if (make_materials) 2>"$WORK/stderr-materials.txt"; then
        action=review
    else
        write_meta "" 0
        write_unavailable "$(cat "$WORK/gave-up" 2>/dev/null || echo "審査の材料を作る途中で失敗しました")"
        action=settle
    fi
    echo "PR #$pr: 審査の準備を終えました"
    output "action=$action"
}

# 使い方: make_materials   審査役に渡す材料と依頼文と、審査の控えを作る。prepare の変数を読む
make_materials() {
    local id dir diff_files n ranges parts k first last
    id=$(perl -e 'my @c = split //, "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; print map { $c[int rand @c] } 1 .. 5')
    dir="$WORK/materials"
    mkdir -p "$dir/diff" || give_up "材料のフォルダを作れません"
    diff_files=$(git -c core.quotepath=false diff --no-color --no-ext-diff --no-textconv -M "$before_tree" "$tree" |
        split_diff "$dir/diff") || give_up "差分の材料を書けません"
    n=$(printf '%s\n' "$diff_files" | grep -c .)
    write_copy "$before_tree" "$dir/before" || give_up "変更の前のコードの写しを書けません"
    write_copy "$tree" "$dir/after" || give_up "変更のあとのコードの写しを書けません"
    perl "$FINDINGS" known --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --merged="$WORK/merged" \
        --pr="$pr" --head="$head" --tree="$tree" --branch="$branch" >"$dir/known.md" || give_up "知られている指摘の一覧を書けません"
    ranges=$(part_ranges "$dir/diff" "$n") || give_up "差分のファイルを受け持ちに分けられません"
    parts=$(printf '%s\n' "$ranges" | grep -c .)
    k=0
    while read -r first last; do
        k=$((k + 1))
        request_text "$id" "$dir" "$n" "$k" "$parts" "$first" "$last" >"$WORK/request-$k.txt" ||
            give_up "依頼文を書けません"
        printf '%s\n' "$first $last" >"$WORK/range-$k.txt"
    done <<<"$ranges"
    write_meta "$id" "$parts"
}

# 使い方: write_meta <審査の番号> <受け持ちの数>   審査の控えを書く。prepare の変数を読む
write_meta() {
    perl -MJSON::PP -e '
        my %m = @ARGV;
        $m{$_} += 0 for qw(parts remaining_count incomplete_count pr);
        print JSON::PP->new->utf8->canonical->encode(\%m);
    ' id "$1" pr "$pr" head "$head" base "$base" tree "$tree" change "$change" parts "$2" \
        remaining_count "$(state_field "$WORK/decision.json" remaining_count)" \
        incomplete_count "$(state_field "$WORK/decision.json" incomplete_count)" \
        halt "$(state_field "$WORK/decision.json" halt)" targets "$targets" \
        >"$WORK/meta.json" || die "審査の控えを書けません"
}

# 使い方: meta <欄>   審査の控えの欄の値を出す
meta() { state_field "$WORK/meta.json" "$1"; }

# Claude の出力(stream-json)を読み、受け持ちの結果の JSON を出す perl の文。
#   引数: <審査の番号> <材料のフォルダ> <受け持つ最初の番号> <最後の番号> <timeout の終了コード>
#   status: complete(報告を読めた) incomplete(時間切れか、報告を確かめられない) unavailable(使用量の上限) key(鍵が使えない)
#   unread: 報告に、findings に入れられなかった指摘があれば 1
read -r -d '' RESULT_PERL <<'EOF' || true
    use utf8;
    use strict;
    use warnings;
    my ($review_id, $materials, $first, $last, $rc) = @ARGV;
    my $json = JSON::PP->new->utf8->canonical;
    my %kind_ok = map { $_ => 1 } qw(authentication authorization injection xss request-forgery data-exposure
        file-handling cryptography resource-exhaustion logic other);
    my (@reasons, @findings, @targets, %full_read, %models, $result);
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
        my $all = ref $result eq "HASH" && !ref $result->{result} ? ($result->{result} // "") : "";
        # 形の崩れた報告の指摘も数えるために、見出しと欄の頭の記号を決めずに探す
        my $told = () = $all =~ /^\W*FINDING[ \t]+\d/mg;
        for my $n ($all =~ /^\W*FINDINGS\b[^\d\n]*(\d+)/mg) { $told = $n if $n > $told }
        print $json->encode({ status => $status, reasons => [@r], findings => \@findings, targets => \@targets,
            unread => $told > @findings ? 1 : 0, report => $all });
        exit 0;
    };
    $out->("incomplete", "Claude を時間で打ち切りました") if $rc == 124 || $rc == 137;
    $out->("incomplete", "Claude の結果を読めません") unless ref $result eq "HASH";
    my $text = !ref $result->{result} ? ($result->{result} // "") : "";
    my $api = $result->{api_error_status} // "";
    $out->("key", "Claude の鍵が使えません。CLAUDE_CODE_OAUTH_TOKEN を確かめてください") if $text =~ /\AFailed to authenticate/ || $api eq "401";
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

    # 報告。審査役が欄の行の頭の「- 」を書き落とすことがあるので、「- 」の無い欄も読む
    my $report = $text;
    $report =~ s/\r//g;
    while ($report =~ /^```[^\n]*\n(.*?)^```[ \t]*$/msg) {
        my $inner = $1;
        if ($inner =~ /^(?:- )?REVIEW_ID:/m) { $report = $inner; last }
    }
    # 直すはずの脆弱性の節が最後に書かれていても、指摘の説明に混ざらないように、先に取り出す。
    # この節を読めなくても、審査は済んだものとする。読めなかった脆弱性は「判定できない」になる
    while ($report =~ s/^## 直すはずの脆弱性[ \t]*\n(.*?)(?=^#{2,3} |\z)//ms) {
        for my $l (split /\n/, $1) {
            if ($l =~ /\A(?:- )?vuln-(\d+):[ \t]*(gone|remains|unknown)[ \t]*\z/) {
                push @targets, { number => $1 + 0, result => $2, text => "" };
            }
            elsif (@targets) { $targets[-1]{text} .= "$l\n" }
        }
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
        my @v = map { /\A(?:- )?\Q$key\E:[ \t]*(\S+)[ \t]*\z/ ? $1 : () } @head;
        # 値の形と場所によらず、欄の名前で始まる行を数える。食い違う2つの欄の片方だけを読まないためである
        my $lines = () = $text =~ /^[^\w\n]*\Q$key\E[^\w\n]*:/mg;
        if (@v == 1 && $lines == 1) { $h{$key} = $v[0] }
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
            if ($l =~ /\A(?:- )?(KIND|PLACE|ORIGIN|SAME_AS):[ \t]*(.*?)[ \t]*\z/) {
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
        push @bad, "SAME_AS" unless defined $f{SAME_AS} && $f{SAME_AS} =~ /\A(?:none|vuln-\d+)\z/;
        push @bad, "ORIGIN" unless defined $f{ORIGIN} && $f{ORIGIN} =~ /\A(?:pr|existing|unknown)\z/;
        push @bad, "説明" unless length $desc;
        my %u;
        @bad = grep { !$u{$_}++ } @bad;
        if (@bad) {
            push @reasons, "FINDING $n の欄を読めません: " . join(" ", @bad);
            next;
        }
        push @findings, { kind => $f{KIND}, place => $f{PLACE}, origin => $f{ORIGIN}, same_as => $f{SAME_AS}, description => $desc };
    }
    $out->(@reasons ? "incomplete" : "complete", @reasons);
EOF

cmd_run() {
    local id parts key="${CLAUDE_CODE_OAUTH_TOKEN:-}"
    WORK=$(work_dir)
    [ -f "$WORK/meta.json" ] || die "審査の控えがありません。prepare を先に動かしてください"
    id=$(meta id) || die "審査の控えを読めません"
    parts=$(meta parts) || die "審査の控えを読めません"

    if ! (run_reviewers) 2>"$WORK/stderr-run.txt"; then
        [ -s "$WORK/gave-up" ] || printf '%s' "審査役を動かす途中で失敗しました" >"$WORK/gave-up"
    fi
    # まとめられなければ結果のファイルを置かない。publish が、審査が済まなかったこととして書く
    # 出力先を開けないエラーも捨てるために、波括弧で囲む
    { merge_parts >"$WORK/outcome.new" && mv "$WORK/outcome.new" "$WORK/outcome.json"; } 2>/dev/null
    rm -f "$WORK"/stream-*.jsonl "$WORK"/stderr-*.txt
    rm -rf "${WORK:?}/home" "${WORK:?}/config"

    echo "審査役を動かし終えました"
}

# 使い方: run_reviewers   受け持ちごとに Claude を動かし、回ごとの結果を書く。run の変数を読む
run_reviewers() {
    local dir="$WORK/materials" k n first last rc status cli bin failed="$RUNNER_TEMP/verified-claude-failed"
    [ -n "$key" ] || give_up "Claude の鍵がありません"
    # PATH に別の claude があっても、署名を確かめていないものは使わない
    [ ! -e "$failed" ] || give_up "Claude の CLI を入れられませんでした: $(tail -n 1 "$failed" | sed 's/^::error:://')"
    [ -f "$REVIEWER" ] || give_up "審査役の指示の文書がありません: $REVIEWER"
    bin=$(command -v claude) || give_up "Claude の CLI が PATH にありません"
    cli="$(dirname "$bin"):/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

    # 審査役の指示: vuln-reviewer.md の、冒頭の設定(--- で囲んだ部分)のあとの本文
    perl -0777 -ne 's/\A---\n.*?\n---\n//s or exit 2; print' "$REVIEWER" >"$WORK/reviewer.md" ||
        give_up "審査役の指示の文書を読めません"
    mkdir -p "$WORK/home" "$WORK/config" || give_up "Claude の設定のフォルダを作れません"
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
    ' "$WORK/home" "$WORK/config" >"$WORK/settings.json" || give_up "Claude の設定のファイルを書けません"

    for ((k = 1; k <= parts; k++)); do
        read -r first last <"$WORK/range-$k.txt" || give_up "受け持ちの範囲を読めません"
        cat "$WORK/reviewer.md" - "$WORK/request-$k.txt" <<<$'\n---\n' >"$WORK/input-$k.txt" ||
            give_up "Claude に渡す文を作れません"
        for ((n = 1; n <= PART_REVIEW_LIMIT; n++)); do
            if ((SECONDS >= RUN_START_LIMIT)); then
                : >"$WORK/late"
                return 0
            fi
            rc=0
            (
                cd "$dir" || exit 2
                exec timeout --kill-after=1m "$CLAUDE_TIMEOUT" env -i PATH="$cli" HOME="$WORK/home" \
                    CLAUDE_CONFIG_DIR="$WORK/config" CLAUDE_CODE_OAUTH_TOKEN="$key" "$bin" -p \
                    --model opus --output-format stream-json --verbose \
                    --tools Read,Grep,Glob --strict-mcp-config --max-turns "$CLAUDE_MAX_TURNS" \
                    --setting-sources user --settings "$WORK/settings.json" \
                    <"$WORK/input-$k.txt" >"$WORK/stream-$k-$n.jsonl" 2>"$WORK/stderr-$k-$n.txt"
            ) || rc=$?
            perl -MJSON::PP -e "$RESULT_PERL" "$id" "$dir" "$first" "$last" "$rc" <"$WORK/stream-$k-$n.jsonl" \
                >"$WORK/part.new" || give_up "受け持ち $k の結果を読めません"
            mv "$WORK/part.new" "$WORK/part-$k-$n.json" || give_up "受け持ち $k の結果を読めません"
            status=$(state_field "$WORK/part-$k-$n.json" status) || give_up "受け持ち $k の結果を読めません"
            [ "$status" = incomplete ] || break
        done
        case "$status" in key | unavailable) break ;; esac
    done
}

# 使い方: merge_parts   回ごとの結果と、進められなかった理由を、1つの審査の結果にまとめて出す。run の変数を読む
#   unavailable は、審査が続けて済まなかった回数に数えない。済まなかった回の指摘か理由があるときは、数える incomplete にする
merge_parts() {
    perl -MJSON::PP -e '
        use utf8;
        my ($work, $parts, $limit) = @ARGV;
        my $late = -e "$work/late";
        my $json = JSON::PP->new->utf8->canonical;
        my (@findings, @reasons, @reports, %seen, $keep, %judged);
        if ($late) {
            push @reasons, "時間が足りないので、残りの審査を始めませんでした";
            $seen{incomplete} = $keep = 1;
        }
        if (-s "$work/gave-up") {
            open my $in, "<:encoding(UTF-8)", "$work/gave-up" or exit 2;
            push @reasons, do { local $/; <$in> };
            $seen{unavailable} = 1;
        }
        for my $k (1 .. $parts) {
            my @tries;
            while (-f (my $file = sprintf "%s/part-%d-%d.json", $work, $k, @tries + 1)) {
                open my $in, "<:raw", $file or exit 2;
                push @tries, $json->decode(do { local $/; <$in> });
            }
            unless (@tries) { push @reasons, "受け持ち $k を審査していません"; $seen{unavailable} = 1; next }
            $seen{ $tries[-1]{status} eq "key" ? "unavailable" : $tries[-1]{status} } = 1;
            $seen{incomplete} = $keep = 1 if @tries == $limit && $tries[-1]{status} ne "complete";
            # 同じ番号を2回書いた受け持ちを、2人分に数えないように、受け持ちごとに分ける
            push @{ $judged{ $_->{number} }{$k} }, $_ for @{ $tries[-1]{targets} };
            for my $n (1 .. @tries) {
                my $p = $tries[$n - 1];
                push @findings, @{ $p->{findings} };
                push @reasons, map { "受け持ち $k の $n 回目: $_" } @{ $p->{reasons} };
                push @reports, { part => $k, try => $n, report => $p->{report} };
                next if $n == @tries;
                $keep = 1 if @{ $p->{findings} } || $p->{unread};
                push @findings, { kind => "other", place => "不明",
                    description => "受け持ち $k の $n 回目の報告に、欄を読めなかった指摘があります。報告は、このリポジトリの prs/ の下の、PR の番号のファイルにあります。" }
                    if $p->{unread};
            }
        }
        my $status = $seen{unavailable} ? ($keep ? "incomplete" : "unavailable") : $seen{incomplete} ? "incomplete" : @findings ? "remaining" : "recorded";
        # 1人でも残っていると判定すれば、残っているとする。残っていないとするのは、受け持ちの全員がそう判定したときだけである
        my @targets = map {
            my $by_part = $judged{$_};
            my @told = map { @{ $by_part->{$_} } } sort { $a <=> $b } keys %$by_part;
            my @remains = grep { $_->{result} eq "remains" } @told;
            my $all_gone = keys %$by_part == $parts && !grep { $_->{result} ne "gone" } @told;
            my $result = @remains ? "remains" : $all_gone ? "gone" : "unknown";
            { number => $_ + 0, result => $result, text => join "\n", map { $_->{text} } @remains ? @remains : @told };
        } sort { $a <=> $b } keys %judged;
        print $json->encode({ status => $status, findings => \@findings, reasons => \@reasons, reports => \@reports, targets => \@targets });
    ' "$WORK" "$parts" "$PART_REVIEW_LIMIT"
}

# 使い方: record_comments <PR の番号>   CI の App が PR に付けた記録のコメントの ID を1行ずつ出す
record_comments() {
    local pages
    pages=$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues/$1/comments?per_page=100" 2>/dev/null) || return 1
    perl -MJSON::PP -e '
        my ($login, $mark) = @ARGV;
        my $json = JSON::PP->new->utf8;
        $json->incr_parse(do { local $/; <STDIN> });
        while (defined(my $page = $json->incr_parse)) {
            for my $c (ref $page eq "ARRAY" ? @$page : ()) {
                next unless ref $c eq "HASH" && ref $c->{user} eq "HASH";
                next unless ($c->{user}{login} // "") eq $login && index($c->{body} // "", $mark) >= 0;
                print "$c->{id}\n";
            }
        }
    ' "$CI_LOGIN" "<!-- $NAMESPACE v1 ci " <<<"$pages"
}

# 消せないときも、印の無い文に書き換えれば、検査はそのコメントを記録として読まない
remove_records() {
    local id
    for id in "$@"; do
        gh api --method DELETE "repos/$GITHUB_REPOSITORY/issues/comments/$id" >/dev/null 2>&1 ||
            gh api --method PATCH "repos/$GITHUB_REPOSITORY/issues/comments/$id" -f body="$RECORD_TEXT" >/dev/null 2>&1 ||
            die "$RECORD_FAILURE"
    done
}

# 使い方: run_ops   作った操作の一覧のとおりに、非公開のリポジトリの Issue を書く。1つでも失敗したら 1 を返す
run_ops() {
    local request base method path label rc args
    set -- "$WORK"/ops/*.request
    [ -e "$1" ] || return 0
    for label in pr existing unknown; do
        rc=0
        GH_TOKEN="$FINDINGS_TOKEN" gh api "repos/$FINDINGS_REPO/labels/origin%2F$label" >/dev/null 2>"$WORK/label.err" || rc=$?
        [ "$rc" -ne 0 ] || continue
        grep -q 'HTTP 404' "$WORK/label.err" || return 1
        GH_TOKEN="$FINDINGS_TOKEN" gh api --method POST "repos/$FINDINGS_REPO/labels" -f name="origin/$label" \
            >/dev/null 2>&1 || return 1
    done
    for request in "$@"; do
        base=${request%.request}
        read -r method path <"$request" || return 1
        args=(--method "$method" "repos/$FINDINGS_REPO/$path")
        [ ! -f "$base.json" ] || args+=(--input "$base.json")
        GH_TOKEN="$FINDINGS_TOKEN" gh api "${args[@]}" >"$base.response" 2>"$base.err" && continue
        # 読んだあとに開発者がラベルを外していると、外す操作は 404 になる
        [ "$method" = DELETE ] && grep -q 'HTTP 404' "$base.err" && continue
        rm -f "$base.response"
        return 1
    done
}

# 使い方: read_people   非公開のリポジトリに参加している開発者の名前を $WORK/people に書く。読めなければ 1 を返す
read_people() {
    local list
    for list in collaborators assignees; do
        GH_TOKEN="$FINDINGS_TOKEN" gh api --paginate "repos/$FINDINGS_REPO/$list?per_page=100" 2>/dev/null >"$WORK/people.raw" || continue
        perl "$FINDINGS" people --accounts="$ACCOUNTS" <"$WORK/people.raw" >"$WORK/people" && [ -s "$WORK/people" ] && return 0
    done
    : >"$WORK/people"
    return 1
}

cmd_publish() {
    local pr="${1:-}" status content file_sha checked_at old_records failed=false people=true
    check_pr_number "$pr"
    [ -n "${FINDINGS_TOKEN:-}" ] || die "非公開のリポジトリに書くトークンがありません"
    [ -n "${FINDINGS_REPO:-}" ] || die "FINDINGS_REPO がありません"
    [ -n "${GITHUB_REPOSITORY:-}" ] || die "GITHUB_REPOSITORY がありません"
    [ -n "${STATE_KEY:-}" ] || die "保存した状態の署名の鍵がありません"
    WORK=$(work_dir)
    [ -f "$WORK/meta.json" ] || die "審査の控えがありません。prepare を先に動かしてください"
    if [ ! -s "$WORK/outcome.json" ]; then
        if [ "${CLAUDE_INSTALL:-}" = failure ]; then
            write_unavailable "Claude の CLI を入れられませんでした"
        else
            write_unavailable "審査役を動かす手順が途中で失敗しました"
        fi
    fi
    [ "$(meta pr)" = "$pr" ] || die "審査の控えの PR の番号が違います"

    checked_at=$(perl "$FINDINGS" now) || die "時刻を読めません"
    read_issues "$WORK/issues.json" || die "非公開のリポジトリの Issue を読めません"
    read_people || people=false
    perl "$FINDINGS" plan --meta="$WORK/meta.json" --outcome="$WORK/outcome.json" --state="$WORK/state.json" \
        --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --merged="$WORK/merged" --people="$WORK/people" \
        --repo="$GITHUB_REPOSITORY" >"$WORK/plan.json" || die "審査の結果をまとめられません"
    rm -rf "$WORK/ops"
    mkdir -p "$WORK/ops" || die "作業のフォルダを作れません"
    perl "$FINDINGS" ops --plan="$WORK/plan.json" --dir="$WORK/ops" || die "審査の結果をまとめられません"
    # 知らせる開発者を書かずに起票した Issue には、あとの審査も名前を書き足さない
    if [ "$people" = false ] && [ "$(state_field "$WORK/plan.json" notify)" = 1 ]; then
        failed=true
    else
        run_ops || failed=true
    fi
    [ "$failed" = false ] || status=unfiled
    [ "$failed" = true ] || status=$(state_field "$WORK/plan.json" status) || die "審査の結果を読めません"

    old_records=$(record_comments "$pr") || die "PR #$pr のコメントを読めません"
    # 記録を先に消す。下の書き込みが失敗しても、取り消された判定の記録が残らないようにするためである
    # shellcheck disable=SC2086
    [ "$status" = recorded ] || remove_records $old_records

    content=$(perl "$FINDINGS" finish --meta="$WORK/meta.json" --outcome="$WORK/outcome.json" --state="$WORK/state.json" \
        --plan="$WORK/plan.json" --dir="$WORK/ops" --path="prs/$pr.md" --checked-at="$checked_at" --failed="$failed") ||
        die "結果の文を作れません"
    file_sha=$(state_field "$WORK/state.json" file_sha) || die "状態を読めません"
    printf '{"message":"PR %s の脆弱性の審査の結果","branch":"main","content":"%s"%s}' "$pr" "$content" \
        "${file_sha:+,\"sha\":\"$file_sha\"}" >"$WORK/put.json" || die "結果の文を作れません"
    GH_TOKEN="$FINDINGS_TOKEN" gh api --method PUT "repos/$FINDINGS_REPO/contents/prs/$pr.md" --input "$WORK/put.json" \
        >/dev/null 2>&1 || die "非公開のリポジトリに PR #$pr の結果を書けません"

    if [ "$status" = recorded ]; then
        gh api --method POST "repos/$GITHUB_REPOSITORY/issues/$pr/comments" \
            -f body="$RECORD_TEXT"$'\n\n'"<!-- $NAMESPACE v1 ci $(meta base) $(meta tree) -->" >/dev/null 2>&1 ||
            die "$RECORD_FAILURE"
        # shellcheck disable=SC2086
        remove_records $old_records
    fi

    echo "PR #$pr: 審査の結果を書き終えました。結果は、非公開のリポジトリの prs/$pr.md にあります"
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        echo "PR #$pr の脆弱性の審査の結果は、非公開のリポジトリの prs/$pr.md にあります。" >>"$GITHUB_STEP_SUMMARY"
    fi
}

case "${1:-}" in
check) cmd_check "${2:-}" "${3:-}" ;;
allow) cmd_allow ;;
prepare) cmd_prepare "${2:-}" "${3:-}" ;;
run) cmd_run ;;
publish) cmd_publish "${2:-}" ;;
*) die "使い方: bash vuln-review-ci.sh check <PR> [<head>] | allow | prepare <PR> <head> | run | publish <PR>" ;;
esac
