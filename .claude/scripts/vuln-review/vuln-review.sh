#!/usr/bin/env bash
# =====================================================================
# 脆弱性の審査の始まりから、審査の記録までを受け持つ
#
# 使い方: bash .claude/scripts/vuln-review/vuln-review.sh <サブコマンド> [引数…]
#   会話の作業フォルダの中で動かす。結果は、標準出力の1行目に「RESULT: <語>」で出し、
#   2行目から、Claude が次にすることを出す。調べられなかったときは、理由を標準エラーに出して終了コード2で終わる。
#
# サブコマンド:
#   start [<ブランチ>] [--pr <番号>] [--auto] [--again]
#     審査の材料を作る。対象を書かなければ、今のブランチを対象にする。--pr のときは refs/pull/<番号>/head を取ってくるので、
#     作業フォルダのブランチを変えずに、外の人の PR も審査できる。次の順に調べ、最初に当たった語を返す。
#       not-ready  : この PC の準備が済んでいないか、所有者が認めた PC の一覧にこの PC の鍵が無い
#       not-needed : アプリのコードが変わっていないので、審査は要らない
#       recorded   : 今のコードに合う審査の記録が、この PC にすでにある
#       busy       : 同じ PC の別の会話が、この対象を審査している。審査の始まりから3時間たっていれば、止まった会話の残りとみなす
#       remaining  : --auto のときだけ返す。前の審査で指摘が残り、そのあと PR のアプリのコードの変更が変わっていない
#       limit      : 指摘が残った審査が3回続いた。--again を付けると、回数を0に戻して審査を始める
#       ready      : 材料ができた。審査の番号と、審査役に渡す依頼文を出す
#     --auto は、仕組みが作った PR を審査するときに付ける。--again は、会話の相手が審査を続けるよう書いたときだけ付ける。
#
# 判定の2つのスクリプト(vuln-review-app-tree.pl と vuln-review-match.sh)と、所有者が認めた PC の一覧は、
# ブランチの中のものを使わず、origin/main のものを取り出して使う。ブランチの変更で判定を弱められないようにするためである。
#
# 審査の材料は、作業フォルダの .claude/.state/vuln-review/<審査の番号>/ に書く(git の管理の外)。
#   diff/001.diff からの連番 : B0 と最新のコミットの、アプリのコードの木どうしの差分。1つを1000行かつ40KBまでにする。
#                              1000文字を超える行は折り返し、続きの行の頭に「\> 」を付ける
#   before/ after/           : 変更の前とあとのアプリのコードの写し。シンボリックリンク、.claude/ の下、CLAUDE.md、
#                              CLAUDE.local.md、AGENTS.md は書き出さず、差分でだけ渡す。審査するコードの中の指示の文書を、
#                              Claude Code が審査役に読み込ませないようにするためである。Windows と macOS のファイルの仕組みは
#                              名前の大文字と小文字を区別しないので、大文字と小文字の違う名前(claude.md など)も書き出さない
#   accepted.md              : この PC で所有者が認めた指摘の番号、種類、場所、説明
#   7日より古い材料は、次の start が消す。
#
# 記号の意味: H は対象の最新のコミット、B0 は H と origin/main の分かれ目、D は H のアプリのコードの木である。
# テスト: .claude/scripts/vuln-review/tests/test-vuln-review.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

LIB="$(cd "$(dirname "$0")" && pwd)/lib.sh"
# shellcheck source=.claude/scripts/vuln-review/lib.sh
. "$LIB" || exit 2

APP_TREE_PATH=.github/scripts/vuln-review-app-tree.pl
MATCH_PATH=.github/scripts/vuln-review-match.sh
# 差分のファイル1つの上限。審査役が1回の Read で1つを読み切れる大きさにする
DIFF_MAX_LINES=1000
DIFF_MAX_BYTES=40960
DIFF_MAX_LINE_LENGTH=1000
MATERIAL_KEEP_DAYS=7
# 審査の始まりからこの秒数たっても審査中のままなら、止まった会話の残りとみなす
RUNNING_STALE_SECONDS=$((3 * 60 * 60))
# 指摘が残った審査がこの回数続いたら、--again が無ければ審査を始めない
REMAINING_LIMIT=3

die() {
    echo "vuln-review: $1" >&2
    exit 2
}

usage() {
    die "使い方: bash .claude/scripts/vuln-review/vuln-review.sh start [<ブランチ>] [--pr <番号>] [--auto] [--again]"
}

# --- start で使う処理 -------------------------------------------------------------

# 使い方: pr_target <PR の番号>   PR の対象の名前を出す。このリポジトリのブランチから出た PR は、ブランチの名前で表す
pr_target() {
    local info
    info=$(gh pr view "$1" --json headRefName,isCrossRepository --jq '"\(.isCrossRepository) \(.headRefName)"') ||
        die "PR #$1 の情報を GitHub から読めません"
    case "$info" in
    'false '?*) vr_target_name branch "${info#false }" ;;
    'true '*) vr_target_name pr "$1" ;;
    *) die "PR #$1 の情報の形が違います: $info" ;;
    esac
}

# 使い方: target_records <対象の名前>   この PC で、その対象について作った審査の記録の行を並べて出す
target_records() {
    local dir file id target
    dir="$(vr_home)/records"
    [ -d "$dir" ] || return 0
    for file in "$dir"/*; do
        [ -f "$file" ] || continue
        id=${file##*/}
        target=$(vr_state_get "$(vr_review_file "$id")" target) || return 2
        [ "$target" = "$1" ] && cat "$file"
    done
    return 0
}

# 使い方: new_review_id   まだ使っていない審査の番号を出す
new_review_id() {
    local id tries=0
    while [ "$tries" -lt 20 ]; do
        id=$(perl -e 'my @c = split //, "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; print map { $c[int rand @c] } 1 .. 5')
        if [ ! -e "$(vr_review_file "$id")" ] && [ ! -e "$STATE_DIR/$id" ]; then
            echo "$id"
            return 0
        fi
        tries=$((tries + 1))
    done
    die "使っていない審査の番号を作れません"
}

# 使い方: split_diff <フォルダ> < <差分>   差分を上限の大きさのファイルに分けて書き、ファイルの名前を並べて出す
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
        binmode STDIN;
        while (my $line = <STDIN>) {
            $line =~ s/\n\z//;
            # 長い行は、UTF-8 の文字の途中で切らないように折り返す。続きの行の頭には「\> 」を付ける
            my @parts;
            my $head = "";
            while (length($head) + length($line) > $max_length) {
                my $cut = $max_length - length $head;
                $cut-- while $cut > 1 && (ord(substr $line, $cut, 1) & 0xC0) == 0x80;
                push @parts, $head . substr($line, 0, $cut);
                $line = substr $line, $cut;
                $head = "\\> ";
            }
            push @parts, $head . $line;
            for my $part (@parts) {
                my $size = length($part) + 1;
                next_file() if !$out || $lines + 1 > $max_lines || $bytes + $size > $max_bytes;
                print {$out} "$part\n" or exit 2;
                $lines++;
                $bytes += $size;
            }
        }
        next_file() unless $out;
        close $out or exit 2;
        print "$_\n" for @names;
    ' "$1" "$DIFF_MAX_LINES" "$DIFF_MAX_BYTES" "$DIFF_MAX_LINE_LENGTH"
}

# 使い方: write_copy <木> <作業フォルダからの相対の場所>   木のファイルを書き出す。審査役に読み込ませたくないファイルは除く
write_copy() {
    local index="$TMP_DIR/index"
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

# 使い方: write_accepted <ファイル>   この PC で所有者が認めた指摘の控えを書く
write_accepted() {
    local id file files=()
    while IFS= read -r id; do
        file=$(vr_accepted_file "$id") || return 2
        files+=("$file")
    done < <(vr_accepted_ids)
    perl -MJSON::PP -e '
        my ($out_file, @files) = @ARGV;
        open my $out, ">:raw", $out_file or exit 2;
        print {$out} "# 所有者が認めた指摘\n\n";
        unless (@files) {
            print {$out} "この PC で所有者が認めた指摘はありません。\n";
            exit 0;
        }
        for my $file (sort @files) {
            open my $in, "<:raw", $file or exit 2;
            my $data = eval { JSON::PP->new->decode(do { local $/; <$in> }) };
            exit 2 unless ref $data eq "HASH";
            (my $id = $file) =~ s{\A.*/|\.json\z}{}g;
            print {$out} "## $id\n\n";
            print {$out} "- 種類: ", ($data->{kind} // ""), "\n";
            print {$out} "- 場所: ", ($data->{place} // ""), "\n\n";
            print {$out} ($data->{description} // ""), "\n\n";
        }
        close $out or exit 2;
    ' "$1" ${files[@]+"${files[@]}"}
}

# 使い方: request_text <審査の番号> <材料のフォルダ> <差分のファイルの数>   審査役に渡す依頼文を出す
request_text() {
    printf '%s\n' \
        "脆弱性の審査をしてください。" \
        "" \
        "- REVIEW_ID: $1" \
        "- 材料のフォルダ: $2" \
        "- 差分のファイル: diff/001.diff から diff/$(printf '%03d' "$3").diff までの $3 個" \
        "" \
        "差分の中で、頭が「\\> 」の行は、1000文字を超えた行を折り返した続きです。前の行につないで読んでください。"
}

# 使い方: change_digest <変更の前の木> <変更のあとの木>
#   PR のアプリのコードの変更を表す文字を出す。分かれ目からの差分の要約なので、PR が変えていないファイルの変更を
#   main から取り込んだだけなら、同じ文字になる。PR が変えたファイルを main も変えていれば、違う文字になり、審査をやり直す
change_digest() {
    git -c core.quotepath=false diff --no-color --no-ext-diff --no-textconv -M "$1" "$2" | git hash-object --stdin
}

# 使い方: claim <対象の名前> <審査の番号> <変更を表す文字> <--auto なら 1> <--again なら 1>
#   vr_with_lock の中で呼ぶ。busy remaining limit のどれかに当たれば、その語を出し、状態を変えない。
#   当たらなければ ready を出し、対象を審査中にして、審査の状態のファイルに会話の ID と変更を表す文字を書く
claim() {
    local target="$1" id="$2" change="$3" auto="$4" again="$5" file now running since session last last_file last_status last_change count
    file=$(vr_target_file "$target") || return 2
    now=$(date +%s)

    # 4. 同じ PC の別の会話が審査している
    running=$(vr_state_get "$file" running) || return 2
    if [ -n "$running" ]; then
        since=$(vr_state_get "$file" running_since) || return 2
        [[ "$since" =~ ^[0-9]+$ ]] || vr_fail "対象の状態の、審査を始めた時刻を読めません: $file" || return 2
        session=$(vr_state_get "$(vr_review_file "$running")" session) || return 2
        if [ "$session" != "$CLAUDE_CODE_SESSION_ID" ] && [ $((now - since)) -lt "$RUNNING_STALE_SECONDS" ]; then
            echo busy
            return 0
        fi
    fi

    # 5. --auto で、前の審査で指摘が残り、そのあと PR のアプリのコードの変更が変わっていない
    if [ "$auto" = 1 ]; then
        last=$(vr_state_get "$file" last) || return 2
        if [ -n "$last" ]; then
            last_file=$(vr_review_file "$last") || return 2
            last_status=$(vr_state_get "$last_file" status) || return 2
            last_change=$(vr_state_get "$last_file" change) || return 2
            if [ "$last_status" = remaining ] && [ "$last_change" = "$change" ]; then
                echo remaining
                return 0
            fi
        fi
    fi

    # 6. 指摘が残った審査が続いた回数
    count=$(vr_state_get "$file" remaining_count) || return 2
    [ -n "$count" ] || count=0
    [[ "$count" =~ ^[0-9]+$ ]] || vr_fail "対象の状態の、指摘が続けて残った回数を読めません: $file" || return 2
    if [ "$again" = 1 ]; then
        count=0
    elif [ "$count" -ge "$REMAINING_LIMIT" ]; then
        echo limit
        return 0
    fi

    vr_state_put "$(vr_review_file "$id")" target="$target" session="$CLAUDE_CODE_SESSION_ID" change="$change" \
        "started_at:=$now" status=running || return 2
    vr_state_put "$file" running="$id" "running_since:=$now" last="$id" "remaining_count:=$count" || return 2
    echo ready
}

# 使い方: release <対象の名前> <審査の番号>
#   vr_with_lock の中で呼ぶ。材料を作れずに終わったとき、対象がその審査の審査中なら、審査中でない状態に戻す
release() {
    local file running
    file=$(vr_target_file "$1") || return 2
    running=$(vr_state_get "$file" running) || return 2
    [ "$running" = "$2" ] || return 0
    vr_state_put "$file" running= || return 2
    vr_state_put "$(vr_review_file "$2")" status=incomplete
}

# start が終わるときの片付け。一時のフォルダを消し、審査中にしたまま材料を作れなかったときは、審査中を外す
CLAIMED_TARGET=""
CLAIMED_ID=""
on_exit() {
    [ -z "${TMP_DIR:-}" ] || rm -rf "$TMP_DIR"
    if [ -n "$CLAIMED_ID" ]; then
        vr_with_lock "$CLAIMED_TARGET" release "$CLAIMED_TARGET" "$CLAIMED_ID" ||
            echo "vuln-review: 対象の審査中を外せません。3時間たつまで、ほかの会話はこの対象を審査できません: $CLAIMED_TARGET" >&2
    fi
}

cmd_start() {
    local branch="" pr="" auto=0 again=0 target head main_commit word registration
    while [ "$#" -gt 0 ]; do
        case "$1" in
        --pr)
            [ "$#" -ge 2 ] || usage
            pr=$2
            shift 2
            ;;
        --auto)
            auto=1
            shift
            ;;
        --again)
            again=1
            shift
            ;;
        -*) usage ;;
        *)
            [ -z "$branch" ] || usage
            branch=$1
            shift
            ;;
        esac
    done
    [ -z "$branch" ] || [ -z "$pr" ] || usage
    if [ -n "$pr" ]; then
        [[ "$pr" =~ ^[1-9][0-9]*$ ]] || die "PR の番号の形が違います: $pr"
    fi

    TOP=$(git rev-parse --show-toplevel 2>/dev/null) || die "git のリポジトリの中で動かしてください"
    cd "$TOP" || die "作業フォルダに移れません: $TOP"
    STATE_DIR="$TOP/.claude/.state/vuln-review"
    mkdir -p "$STATE_DIR" || die "材料のフォルダを作れません: $STATE_DIR"

    git fetch -q origin main || die "origin の main を取ってこられません"
    main_commit=$(git rev-parse --verify -q 'refs/remotes/origin/main^{commit}') || die "origin/main を読めません"

    # 1. 準備と登録。--pr でも、審査の前に必ず調べる
    registration=$(vr_registration) || exit 2
    case "$registration" in
    no-setup* | not-listed*)
        echo "RESULT: not-ready"
        printf '%s\n' "$registration" | sed 1d
        echo "審査を始めずに、足りないことを会話の相手に示してください。"
        return 0
        ;;
    esac

    # 対象と、対象の最新のコミット H
    if [ -n "$pr" ]; then
        target=$(pr_target "$pr") || exit 2
        git fetch -q origin "refs/pull/$pr/head" || die "PR #$pr のコミットを取ってこられません"
        head=$(git rev-parse --verify -q 'FETCH_HEAD^{commit}') || die "PR #$pr のコミットを読めません"
    else
        if [ -z "$branch" ]; then
            branch=$(git symbolic-ref -q --short HEAD) || die "ブランチを取り出していません。ブランチの名前を渡してください"
        fi
        target=$(vr_target_name branch "$branch") || exit 2
        head=$(git rev-parse --verify -q "refs/heads/$branch^{commit}") || die "ブランチを読めません: $branch"
    fi

    find "$STATE_DIR" -mindepth 1 -maxdepth 1 -type d -mmin +$((MATERIAL_KEEP_DAYS * 24 * 60)) -exec rm -rf {} + ||
        die "古い材料を消せません: $STATE_DIR"

    TMP_DIR="$STATE_DIR/.tmp.$$"
    mkdir "$TMP_DIR" || die "一時のフォルダを作れません: $TMP_DIR"
    trap on_exit EXIT
    git show "$main_commit:$APP_TREE_PATH" >"$TMP_DIR/vuln-review-app-tree.pl" &&
        git show "$main_commit:$MATCH_PATH" >"$TMP_DIR/vuln-review-match.sh" &&
        git show "$main_commit:$VR_SIGNERS_PATH" >"$TMP_DIR/allowed_signers" ||
        die "判定のスクリプトか一覧を origin/main から取り出せません"

    # 2. と 3. 審査が要るかと、この PC の記録が合うか
    word=$(target_records "$target" | bash "$TMP_DIR/vuln-review-match.sh" "$head" "$main_commit" "$TMP_DIR/allowed_signers") ||
        die "審査が要るかを判定できません"
    case "$word" in
    not-needed)
        echo "RESULT: not-needed"
        echo "アプリのコードが変わっていないので、脆弱性の審査は要りません。審査をせずに先へ進んでください。"
        return 0
        ;;
    match)
        echo "RESULT: recorded"
        echo "この PC に、今のコードに合う審査の記録があります。審査をやり直さずに先へ進んでください。"
        return 0
        ;;
    missing | mismatch) ;;
    *) die "判定の答えを読めません: $word" ;;
    esac

    [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || die "会話の ID(CLAUDE_CODE_SESSION_ID)がありません。審査は Claude Code の会話の中で始めてください"
    local id base before_tree tree change dir request diff_files count
    base=$(git merge-base "$head" "$main_commit") || die "対象と origin/main の分かれ目を求められません"
    before_tree=$(perl "$TMP_DIR/vuln-review-app-tree.pl" "$base") || die "分かれ目のアプリのコードの木を作れません"
    tree=$(perl "$TMP_DIR/vuln-review-app-tree.pl" "$head") || die "対象のアプリのコードの木を作れません"
    change=$(change_digest "$before_tree" "$tree") || die "PR のアプリのコードの変更を読めません"

    # 4. から 6. 前の審査の状態。当たらなければ、対象を審査中にする
    id=$(new_review_id) || exit 2
    word=$(vr_with_lock "$target" claim "$target" "$id" "$change" "$auto" "$again") || exit 2
    case "$word" in
    busy)
        echo "RESULT: busy"
        echo "この PC の別の会話が、この対象を審査しています。審査を始めずに、そのことを会話の相手に示してください。"
        return 0
        ;;
    remaining)
        echo "RESULT: remaining"
        echo "前の審査で指摘が残り、そのあと PR のアプリのコードが変わっていません。審査をせずに、指摘が残っていることを会話の相手に1文で知らせてください。"
        return 0
        ;;
    limit)
        echo "RESULT: limit"
        echo "指摘が残った審査が${REMAINING_LIMIT}回続きました。push をせずに止まり、残った指摘と直せなかった理由を会話の相手に示してください。"
        echo "会話の相手が審査を続けるよう書いたときだけ、--again を付けて start を呼び直してください。"
        return 0
        ;;
    ready)
        CLAIMED_TARGET=$target
        CLAIMED_ID=$id
        ;;
    *) die "前の審査の状態を判定できません: $word" ;;
    esac

    # 7. 材料を作る
    dir="$STATE_DIR/$id"
    mkdir -p "$dir/diff" || die "材料のフォルダを作れません: $dir"
    diff_files=$(git -c core.quotepath=false diff --no-color --no-ext-diff --no-textconv -M "$before_tree" "$tree" |
        split_diff "$dir/diff") || die "差分の材料を書けません"
    count=$(printf '%s\n' "$diff_files" | grep -c .)
    write_copy "$before_tree" ".claude/.state/vuln-review/$id/before" || die "変更の前のコードの写しを書けません"
    write_copy "$tree" ".claude/.state/vuln-review/$id/after" || die "変更のあとのコードの写しを書けません"
    write_accepted "$dir/accepted.md" || die "所有者が認めた指摘の控えを書けません"
    request=$(request_text "$id" "$dir" "$count")

    vr_state_put "$(vr_review_file "$id")" \
        base="$base" head="$head" tree="$tree" request="$request" \
        "diff_files:=$(printf '%s\n' "$diff_files" | perl -MJSON::PP -e 'chomp(my @f = <STDIN>); print JSON::PP->new->encode([map { "diff/$_" } @f])')" \
        materials="$dir" "findings:=[]" ||
        exit 2
    CLAIMED_ID=""

    echo "RESULT: ready"
    echo "審査の番号: $id"
    echo "次の依頼文を1文字も変えずに、Agent の vuln-reviewer に渡してください。審査役が終わったら finish $id を呼んでください。"
    echo "----- 依頼文ここから -----"
    printf '%s\n' "$request"
    echo "----- 依頼文ここまで -----"
}

[ "$#" -ge 1 ] || usage
command=$1
shift
case "$command" in
start) cmd_start "$@" ;;
*) usage ;;
esac
