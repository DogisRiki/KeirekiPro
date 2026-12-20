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
#       ready      : 材料ができた。審査の番号と、審査役に渡す依頼文を出す。差分のファイルの合計が受け持ちの上限
#                    (PART_MAX_BYTES)を超えるときは、差分のファイルを番号の順に受け持ちに分け、受け持ちごとの依頼文を出す。
#                    1人の審査役の会話が、読んだ差分で上限に届いて要約されないようにするためである
#     --auto は、仕組みが作った PR を審査するときに付ける。--again は、会話の相手が審査を続けるよう書いたときだけ付ける。
#   finish <審査の番号>
#     この会話(CLAUDE_CODE_SESSION_ID)の補助役の会話の記録を read-review.pl で読み、次のどれかを返す。
#     受け持ちが2つ以上の審査では、すべての受け持ちの審査役が済んだときだけ審査が済んだとし、指摘をまとめて番号を振る。
#       recorded   : 審査が済み、残った指摘が無い。審査の記録を作った
#       remaining  : 審査が済み、指摘が残った。残った指摘の番号、種類、場所、説明を出す
#       incomplete : 審査が最後まで動かなかったか、結果を読み取れなかった。理由を出す。記録は作らず、指摘が続けて残った回数にも数えない
#     どの結果でも、Claude Code が本体の会話から審査役の会話に写した文があれば、その文を全部出す。
#     どの結果でも、対象が自分の審査の番号の審査中なら、審査中でない状態に戻す。
#     recorded か remaining を返したあとは、同じ審査の番号で呼んでも、記録と指摘を書き換えずに、前の結果を出す。
#   show <審査の番号>
#     審査の結果(残った指摘か、済まなかった理由)をもう一度出す。何も書き換えない。会話が要約されたあとに使う
#   attach <PR の番号>
#     この PC で、その PR の対象について最後に作った審査の記録を、PR のコメントに付ける。今の gh の利用者が書いた、
#     同じ PC の記録のコメントがあれば書き換え、無ければ1つ足す。ほかの人のコメントは書き換えない。次のどれかを返す。
#       attached : コメントに記録を付けた
#       missing  : この PC に、その PR の対象の記録が無い
#     コメントを付けられなかったときは、終了コード2で終わる。記録は PC に残るので、attach だけをやり直せる。
#   check-push <ブランチ>
#     Claude の push を止めるフックと gate-work.sh の push が使う判定。push してよければ終了コード0、止めるなら1で終わる。
#     語と調べる順は、cmd_check_push の前の説明に書いた。
#
# 判定の2つのスクリプト(vuln-review-app-tree.pl と vuln-review-match.sh)と、所有者が認めた PC の一覧は、
# ブランチの中のものを使わず、origin/main のものを取り出して使う。ブランチの変更で判定を弱められないようにするためである。
#
# 審査の材料は、作業フォルダの .claude/.state/vuln-review/<審査の番号>/ に書く(git の管理の外)。
#   diff/001.diff からの連番 : B0 と最新のコミットの、アプリのコードの木どうしの差分。1つを1000行かつ40KBまでにする。
#                              1000文字を超える行は折り返し、続きの行の頭に「\> 」を付ける。ファイルの差分の途中で
#                              次の差分のファイルに移るときは、次の差分のファイルの1行目に、そのファイルの差分の見出し
#                              (diff --git の行)の写しを、頭に「\| 」を付けて書く
#   before/ after/           : 変更の前とあとのアプリのコードの写し。シンボリックリンク、.claude/ の下、CLAUDE.md、
#                              CLAUDE.local.md、AGENTS.md は書き出さず、差分でだけ渡す。審査するコードの中の指示の文書を、
#                              Claude Code が審査役に読み込ませないようにするためである。Windows と macOS のファイルの仕組みは
#                              名前の大文字と小文字を区別しないので、大文字と小文字の違う名前(claude.md など)も書き出さない
#   accepted.md              : この PC で所有者が認めた指摘の番号、種類、場所、説明
#   7日より古い材料は、次の start が消す。
#
# 記号の意味: H は対象の最新のコミット、B0 は H と origin/main の分かれ目、D は H のアプリのコードの木である。
# テスト: .claude/scripts/vuln-review/tests/test-vuln-review.sh(check-push は .claude/hooks/tests/test-check-vuln-review-before-push.sh)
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
# 1人の審査役が受け持つ差分のファイルの合計の上限(バイト)。差分のファイル4つ分にする
PART_MAX_BYTES=$((DIFF_MAX_BYTES * 4))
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
    die "使い方: bash .claude/scripts/vuln-review/vuln-review.sh start [<ブランチ>] [--pr <番号>] [--auto] [--again] | finish <審査の番号> | show <審査の番号> | attach <PR の番号> | check-push <ブランチ>"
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
        # 使い方: cut_at(<文字>, <バイト数>)   UTF-8 の文字の途中で切らないように、切る位置を前へずらす
        sub cut_at {
            my ($s, $cut) = @_;
            $cut-- while $cut > 1 && (ord(substr $s, $cut, 1) & 0xC0) == 0x80;
            return $cut;
        }
        # 使い方: put(<行>)   今の差分のファイルに1行書く
        sub put {
            print {$out} "$_[0]\n" or exit 2;
            $lines++;
            $bytes += length($_[0]) + 1;
        }
        binmode STDIN;
        my $heading;    # 今のファイルの差分の見出し(diff --git の行)
        while (my $line = <STDIN>) {
            $line =~ s/\n\z//;
            my $is_heading = $line =~ /\Adiff --git /;
            $heading = $line if $is_heading;
            # 長い行は、UTF-8 の文字の途中で切らないように折り返す。続きの行の頭には「\> 」を付ける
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
                    # ファイルの差分の途中から始まる差分のファイルには、1行目に見出しの写しを「\| 」を付けて書く。
                    # 受け持ちに分けたときに、審査役が、どのファイルの差分かを前の差分のファイルを読まずに分かるようにする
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

# 使い方: part_ranges <差分のフォルダ> <差分のファイルの数>
#   差分のファイルを番号の順に受け持ちに分け、受け持ちごとに「最初の番号 最後の番号」を1行ずつ出す。
#   1つの受け持ちの差分のファイルの合計を PART_MAX_BYTES までにする(差分のファイル1つが上限を超えることは無い)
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

# 使い方: request_text <審査の番号> <材料のフォルダ> <差分のファイルの数> [<受け持ちの番号> <受け持ちの数> <最初の番号> <最後の番号>]
#   審査役に渡す依頼文を出す。受け持ちを渡したときは、受け持ちの欄と、受け持つ差分のファイルを書く
request_text() {
    local files
    files="diff/001.diff から diff/$(printf '%03d' "$3").diff までの $3 個"
    printf '%s\n' \
        "脆弱性の審査をしてください。" \
        "" \
        "- REVIEW_ID: $1" \
        "- 材料のフォルダ: $2"
    if [ "$#" -ge 7 ]; then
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
    if ! git show "$main_commit:$APP_TREE_PATH" >"$TMP_DIR/vuln-review-app-tree.pl" ||
        ! git show "$main_commit:$MATCH_PATH" >"$TMP_DIR/vuln-review-match.sh" ||
        ! git show "$main_commit:$VR_SIGNERS_PATH" >"$TMP_DIR/allowed_signers"; then
        die "判定のスクリプトか一覧を origin/main から取り出せません"
    fi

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
    local ranges parts parts_json k first last requests=() ranges_list=()
    ranges=$(part_ranges "$dir/diff" "$count") || die "差分のファイルを受け持ちに分けられません"
    parts=$(printf '%s\n' "$ranges" | grep -c .)
    if [ "$parts" -eq 1 ]; then
        requests=("$(request_text "$id" "$dir" "$count")")
        parts_json=""
    else
        k=0
        while read -r first last; do
            k=$((k + 1))
            requests+=("$(request_text "$id" "$dir" "$count" "$k" "$parts" "$first" "$last")")
            ranges_list+=("$first" "$last")
        done <<<"$ranges"
        # 受け持ちごとの依頼文と差分のファイルを、受け持ちの順の配列にする
        parts_json=$(perl -MJSON::PP -e '
            my $n = shift;
            my @req = splice @ARGV, 0, $n;
            utf8::decode($_) for @req;
            my @out;
            while (my ($first, $last) = splice @ARGV, 0, 2) {
                push @out, { request => shift(@req), diff_files => [ map { sprintf "diff/%03d.diff", $_ } $first .. $last ] };
            }
            print JSON::PP->new->utf8->canonical->encode(\@out);
        ' "$parts" "${requests[@]}" "${ranges_list[@]}") || die "受け持ちの依頼文を書けません"
    fi

    # request には1つ目の受け持ちの依頼文を、diff_files には差分のファイルの全体を書く。受け持ちが2つ以上のときは、
    # parts に受け持ちごとの依頼文と差分のファイルを書き、read-review.pl は parts を読む
    vr_state_put "$(vr_review_file "$id")" \
        base="$base" head="$head" tree="$tree" request="${requests[0]}" \
        "diff_files:=$(printf '%s\n' "$diff_files" | perl -MJSON::PP -e 'chomp(my @f = <STDIN>); print JSON::PP->new->encode([map { "diff/$_" } @f])')" \
        ${parts_json:+"parts:=$parts_json"} \
        materials="$dir" "findings:=[]" ||
        exit 2
    CLAIMED_ID=""

    echo "RESULT: ready"
    echo "審査の番号: $id"
    if [ "$parts" -eq 1 ]; then
        echo "次の依頼文を1文字も変えずに、Agent の vuln-reviewer に渡してください。審査役が終わったら finish $id を呼んでください。"
        echo "----- 依頼文ここから -----"
        printf '%s\n' "${requests[0]}"
        echo "----- 依頼文ここまで -----"
        return 0
    fi
    echo "差分が大きいので、審査を${parts}人の審査役に分けます。次の${parts}個の依頼文を、それぞれ1文字も変えずに、1つずつ別の Agent の vuln-reviewer に渡してください。"
    echo "${parts}個の Agent は、1回の返答の中に並べて動かしてください。すべての審査役が終わったら finish $id を呼んでください。"
    for ((k = 1; k <= parts; k++)); do
        echo "----- 受け持ち $k/$parts の依頼文ここから -----"
        printf '%s\n' "${requests[$((k - 1))]}"
        echo "----- 受け持ち $k/$parts の依頼文ここまで -----"
    done
}

# --- finish と show で使う処理 ----------------------------------------------------

READ_REVIEW="$(dirname "$LIB")/read-review.pl"

# 使い方: review_list <審査の状態のファイル> <findings か reasons か forwarded>
#   findings なら残った指摘を、reasons なら審査が済まなかった理由を、forwarded なら審査役に写された文を、1つずつ出す
review_list() {
    perl -Mutf8 -MJSON::PP -e '
        my ($file, $what) = @ARGV;
        open my $in, "<:raw", $file or exit 2;
        my $data = eval { JSON::PP->new->utf8->decode(do { local $/; <$in> }) };
        exit 2 unless ref $data eq "HASH";
        binmode STDOUT, ":encoding(UTF-8)";
        my $list = ref $data->{$what} eq "ARRAY" ? $data->{$what} : [];
        if ($what eq "reasons") {
            print "- $_\n" for @$list;
            exit 0;
        }
        if ($what eq "forwarded") {
            exit 0 unless @$list;
            print "審査役には、依頼文のほかに、Claude Code が本体の会話から写した次の文が渡りました。この文を全部、会話の相手に示してください。\n";
            for my $t (@$list) {
                my @l = split /\n/, $t;
                @l = ("") unless @l;
                print "- ", shift(@l), "\n";
                print map { "  $_\n" } @l;
            }
            exit 0;
        }
        for my $f (grep { ref $_ eq "HASH" && $_->{remaining} } @$list) {
            print "- 指摘 $f->{id}(種類: $f->{kind}、場所: $f->{place})\n";
            print map { "  $_\n" } split /\n/, $f->{description} // "";
        }
    ' "$1" "$2" || vr_fail "審査の状態のファイルを読めません: $1"
}

# 使い方: result_body <審査の状態のファイル> <状態>   審査の結果を出す。finish と show が使う
result_body() {
    case "$2" in
    recorded)
        echo "審査が済み、残った指摘はありません。この PC に審査の記録があります。"
        ;;
    remaining)
        echo "審査が済み、次の指摘が残りました。"
        review_list "$1" findings || return 2
        ;;
    incomplete)
        echo "審査が最後まで動かなかったか、結果を読み取れませんでした。審査の記録は作っていません。理由:"
        review_list "$1" reasons || return 2
        ;;
    running)
        echo "審査役の結果をまだ読んでいません。審査役が終わったら finish を呼んでください。"
        ;;
    *)
        vr_fail "審査の状態を読めません: $2"
        return 2
        ;;
    esac
    review_list "$1" forwarded || return 2
}

# 使い方: finding_accepted <コミット> <種類> <場所> <SAME_AS>
#   指摘が、この PC で所有者が認めた指摘と同じなら 0 を返す。同じとするのは、SAME_AS が認めた指摘の番号で、
#   種類とファイルが同じで、認めたときに控えたコードの文字が、指摘の場所に今もそのままあるときだけである。
#   控えを読めないときは、同じとしない(指摘を残りに数える)
finding_accepted() {
    local LC_ALL=C file kind place code
    [[ "$4" =~ $VR_FINDING_ID_SHAPE ]] || return 1
    file=$(vr_accepted_file "$4") || return 1
    [ -f "$file" ] || return 1
    kind=$(vr_state_get "$file" kind) || return 1
    place=$(vr_state_get "$file" place) || return 1
    code=$(vr_state_get "$file" code) || return 1
    [ -n "$code" ] && [ "$kind" = "$2" ] && [ "${place%:*}" = "${3%:*}" ] || return 1
    [ "$(vr_place_code "$1" "$3")" = "$code" ]
}

# 使い方: settle <対象の名前> <審査の番号> <状態> <指摘の JSON> <理由の JSON> <一覧の行の名前> <写された文の JSON>
#   vr_with_lock の中で呼ぶ。前の finish が recorded か remaining を書いていれば、何も書き換えずに already を出す。
#   そうでなければ、recorded なら審査の記録を作り、審査の状態と、指摘が続けて残った回数を書き、settled を出す。
#   対象が自分の審査の番号の審査中なら、審査中でない状態に戻す
settle() {
    local target="$1" id="$2" status="$3" findings="$4" reasons="$5" name="$6" forwarded="$7" file target_file count running base tree
    file=$(vr_review_file "$id") || return 2
    target_file=$(vr_target_file "$target") || return 2
    case "$(vr_state_get "$file" status)" in
    recorded | remaining)
        echo already
        return 0
        ;;
    esac
    count=$(vr_state_get "$target_file" remaining_count) || return 2
    [ -n "$count" ] || count=0
    [[ "$count" =~ ^[0-9]+$ ]] || vr_fail "対象の状態の、指摘が続けて残った回数を読めません: $target_file" || return 2
    case "$status" in
    recorded)
        base=$(vr_state_get "$file" base) || return 2
        tree=$(vr_state_get "$file" tree) || return 2
        vr_make_record "$id" "$name" "$base" "$tree" >/dev/null || return 2
        count=0
        ;;
    remaining) count=$((count + 1)) ;;
    esac
    vr_state_put "$file" status="$status" "findings:=$findings" "reasons:=$reasons" "forwarded:=$forwarded" "finished_at:=$(date +%s)" || return 2
    running=$(vr_state_get "$target_file" running) || return 2
    if [ "$running" = "$id" ]; then
        vr_state_put "$target_file" running= "remaining_count:=$count" || return 2
    else
        vr_state_put "$target_file" "remaining_count:=$count" || return 2
    fi
    echo settled
}

# 使い方: result_field <read-review.pl の出力> <status|reasons|forwarded|lines|findings> [認めた指摘の n …]
#   status は complete か incomplete を、reasons は理由の JSON の配列を、forwarded は審査役に写された文の JSON の配列を、
#   lines は指摘ごとに「n 種類 場所 SAME_AS」をタブで区切って出す。
#   findings は、審査の状態に書く指摘の JSON の配列を出す。後ろに渡した n の指摘は、残りに数えない
result_field() {
    printf '%s' "$1" | perl -MJSON::PP -e '
        my ($what, $id, @accepted) = @ARGV;
        my $json = JSON::PP->new->utf8->canonical;
        my $data = eval { $json->decode(do { local $/; <STDIN> }) };
        exit 2 unless ref $data eq "HASH" && ($data->{status} // "") =~ /\A(?:complete|incomplete)\z/;
        my $findings = ref $data->{findings} eq "ARRAY" ? $data->{findings} : [];
        if ($what eq "status") { print "$data->{status}\n" }
        elsif ($what eq "reasons") { print $json->encode(ref $data->{reasons} eq "ARRAY" ? $data->{reasons} : []) }
        elsif ($what eq "forwarded") { print $json->encode(ref $data->{forwarded} eq "ARRAY" ? $data->{forwarded} : []) }
        elsif ($what eq "lines") { binmode STDOUT, ":encoding(UTF-8)"; print join("\t", @{$_}{qw(n kind place same_as)}), "\n" for @$findings }
        elsif ($what eq "findings") {
            my %skip = map { $_ => 1 } @accepted;
            print $json->encode([ map {
                +{ %$_, id => "$id-$_->{n}", remaining => $skip{ $_->{n} } ? JSON::PP::false : JSON::PP::true }
            } @$findings ]);
        }
    ' "$2" "${REVIEW_ID:-}" "${@:3}" || vr_fail "審査役の結果を読めません"
}

cmd_finish() {
    [ "$#" -eq 1 ] || usage
    local id="$1" file target status request result reasons='[]' findings='[]' forwarded='[]' accepted=() name="" left=0 head registration n kind place same_as word count
    [[ "$id" =~ $VR_REVIEW_ID_SHAPE ]] || die "審査の番号の形が違います: $id"
    TOP=$(git rev-parse --show-toplevel 2>/dev/null) || die "git のリポジトリの中で動かしてください"
    cd "$TOP" || die "作業フォルダに移れません: $TOP"
    [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || die "会話の ID(CLAUDE_CODE_SESSION_ID)がありません。finish は審査役を動かした会話の中で呼んでください"
    file=$(vr_review_file "$id") || exit 2
    [ -f "$file" ] || die "この PC に、審査の番号 $id の審査がありません"
    target=$(vr_state_get "$file" target) || exit 2
    vr_target_file "$target" >/dev/null || exit 2
    status=$(vr_state_get "$file" status) || exit 2

    if [ "$status" != recorded ] && [ "$status" != remaining ]; then
        request=$(vr_state_get "$file" request) || exit 2
        if [ -z "$request" ]; then
            status=incomplete
            reasons='["審査の材料ができていません"]'
        else
            result=$(perl "$READ_REVIEW" --review "$file" --session "$CLAUDE_CODE_SESSION_ID") || die "補助役の会話の記録を調べられません"
            REVIEW_ID=$id
            status=$(result_field "$result" status) || exit 2
            forwarded=$(result_field "$result" forwarded) || exit 2
            if [ "$status" = complete ]; then
                head=$(vr_state_get "$file" head) || exit 2
                while IFS=$'\t' read -r n kind place same_as; do
                    finding_accepted "$head" "$kind" "$place" "$same_as" && accepted+=("$n")
                done < <(result_field "$result" lines)
                findings=$(result_field "$result" findings ${accepted[@]+"${accepted[@]}"}) || exit 2
                left=$(printf '%s' "$findings" | perl -MJSON::PP -e 'print scalar grep { $_->{remaining} } @{ decode_json(do { local $/; <STDIN> }) }')
                status=remaining
                if [ "$left" -eq 0 ]; then
                    registration=$(vr_registration) || exit 2
                    case "$registration" in
                    owner\ * | developer\ *)
                        name=${registration#* }
                        status=recorded
                        ;;
                    *)
                        status=incomplete
                        reasons=$(printf '%s\n' "$registration" | sed 1d | perl -MJSON::PP -e 'chomp(my @l = <STDIN>); print JSON::PP->new->encode(\@l)')
                        findings='[]'
                        ;;
                    esac
                fi
            else
                reasons=$(result_field "$result" reasons) || exit 2
            fi
        fi
        word=$(vr_with_lock "$target" settle "$target" "$id" "$status" "$findings" "$reasons" "$name" "$forwarded") || exit 2
        [ "$word" = already ] && status=$(vr_state_get "$file" status)
    else
        word=already
    fi

    echo "RESULT: $status"
    if [ "$word" = already ]; then
        echo "この審査の番号の結果は、前の finish で決まっています。審査の記録と指摘は書き換えていません。"
    fi
    result_body "$file" "$status" || exit 2
    case "$status" in
    recorded)
        echo "先へ進んでください。"
        ;;
    remaining)
        count=$(vr_state_get "$(vr_target_file "$target")" remaining_count) || exit 2
        echo "指摘が残った審査は、この対象で${count:-0}回続いています。${REMAINING_LIMIT}回続くと、start は審査を始めません。"
        echo "指摘を直してコミットし、start から審査をやり直してください。直さない指摘と、誤りだと考える指摘は、push をせずに、理由を添えて会話の相手に示してください。"
        ;;
    incomplete)
        echo "push をせずに、理由を会話の相手に示してください。"
        ;;
    esac
}

cmd_show() {
    [ "$#" -eq 1 ] || usage
    local file status
    [[ "$1" =~ $VR_REVIEW_ID_SHAPE ]] || die "審査の番号の形が違います: $1"
    file=$(vr_review_file "$1") || exit 2
    [ -f "$file" ] || die "この PC に、審査の番号 $1 の審査がありません"
    status=$(vr_state_get "$file" status) || exit 2
    echo "RESULT: $status"
    result_body "$file" "$status" || exit 2
}

# --- attach で使う処理 ------------------------------------------------------------

# 審査の記録のコメントの1行目。2行目に記録の行を置き、ほかには何も書かない(指摘の有無も数も中身も出さない)
RECORD_HEADER='脆弱性の審査の記録です。この行は検査が読みます。書き換えないでください。'
RECORD_LINE_SHAPE="^<!-- $VR_NAMESPACE v1 ([a-z0-9-]+) [0-9a-f]{40,64} [0-9a-f]{40,64} [A-Za-z0-9+/=]+ -->\$"

# 使い方: latest_record <対象の名前>   この PC で、その対象について最後に作った審査の記録の、審査の番号を出す。無ければ何も出さない
latest_record() {
    local dir file id target finished started best="" best_at=-1 best_started=-1
    dir="$(vr_home)/records"
    [ -d "$dir" ] || return 0
    for file in "$dir"/*; do
        [ -f "$file" ] || continue
        id=${file##*/}
        [[ "$id" =~ $VR_REVIEW_ID_SHAPE ]] || continue
        target=$(vr_state_get "$(vr_review_file "$id")" target) || return 2
        [ "$target" = "$1" ] || continue
        finished=$(vr_state_get "$(vr_review_file "$id")" finished_at) || return 2
        [[ "$finished" =~ ^[0-9]+$ ]] || finished=0
        # 同じ秒に終わった記録は、あとに始めた審査のものを新しいとする
        started=$(vr_state_get "$(vr_review_file "$id")" started_at) || return 2
        [[ "$started" =~ ^[0-9]+$ ]] || started=0
        if [ "$finished" -gt "$best_at" ] || { [ "$finished" -eq "$best_at" ] && [ "$started" -ge "$best_started" ]; }; then
            best=$id
            best_at=$finished
            best_started=$started
        fi
    done
    [ -z "$best" ] || echo "$best"
}

# gh api --paginate のコメントの一覧を標準入力から読み、コメントを @comments に入れる perl の文。
# --paginate はページごとの JSON の配列を続けて出すので、配列を順に読む。一覧の形が違えば終了コード2で終わる
read -r -d '' READ_COMMENTS_PERL <<'EOF' || true
    my $json = JSON::PP->new->utf8;
    my @comments;
    my $ok = eval {
        $json->incr_parse(do { local $/; <STDIN> });
        while (defined(my $page = $json->incr_parse)) {
            die "not an array\n" unless ref $page eq "ARRAY";
            push @comments, @$page;
        }
        die "trailing text\n" if $json->incr_text =~ /\S/;
        1;
    };
    exit 2 unless $ok;
    for my $c (@comments) {
        exit 2 unless ref $c eq "HASH" && defined $c->{id} && $c->{id} =~ /\A[1-9][0-9]*\z/;
    }
EOF

# 使い方: own_comment <gh の利用者> <名前空間> <行の名前> < <gh api --paginate のコメントの一覧>
#   その利用者が書いた、その PC の審査の記録のコメントのうち、いちばん古いものの番号を出す。無ければ何も出さない。
#   一覧の形が違えば終了コード2で終わる
own_comment() {
    perl -MJSON::PP -e "$READ_COMMENTS_PERL"'
        my ($login, $namespace, $name) = @ARGV;
        my @ids;
        for my $c (@comments) {
            next unless ref $c->{user} eq "HASH" && ($c->{user}{login} // "") eq $login;
            next unless ($c->{body} // "") =~ /^<!-- \Q$namespace\E v1 \Q$name\E /m;
            push @ids, $c->{id};
        }
        my ($first) = sort { $a <=> $b } @ids;
        print "$first\n" if defined $first;
    ' "$1" "$2" "$3"
}

cmd_attach() {
    [ "$#" -eq 1 ] || usage
    local pr="$1" target id line name login cid body action retry
    [[ "$pr" =~ ^[1-9][0-9]*$ ]] || die "PR の番号の形が違います: $pr"
    TOP=$(git rev-parse --show-toplevel 2>/dev/null) || die "git のリポジトリの中で動かしてください"
    cd "$TOP" || die "作業フォルダに移れません: $TOP"
    target=$(pr_target "$pr") || exit 2
    id=$(latest_record "$target") || exit 2
    if [ -z "$id" ]; then
        echo "RESULT: missing"
        echo "この PC に、PR #$pr の審査の記録がありません。start で審査を済ませてから、attach を呼んでください。"
        return 0
    fi
    line=$(cat "$(vr_home)/records/$id") || die "審査の記録を読めません: $id"
    [[ "$line" =~ $RECORD_LINE_SHAPE ]] || die "審査の記録の形が違います: $id"
    name=${BASH_REMATCH[1]}
    body="$RECORD_HEADER"$'\n'"$line"

    retry="審査の記録はこの PC に残っているので、審査をやり直さずに attach だけをやり直してください"
    login=$(gh api user --jq .login) || die "GitHub の利用者の名前を読めません。$retry"
    [ -n "$login" ] || die "GitHub の利用者の名前が空です。$retry"
    cid=$(gh api --paginate "repos/{owner}/{repo}/issues/$pr/comments" | own_comment "$login" "$VR_NAMESPACE" "$name") ||
        die "PR #$pr のコメントを読めません。$retry"
    if [ -n "$cid" ]; then
        gh api --method PATCH "repos/{owner}/{repo}/issues/comments/$cid" -f "body=$body" >/dev/null ||
            die "PR #$pr の審査の記録のコメントを書き換えられません。$retry"
        action=書き換えました
    else
        gh api --method POST "repos/{owner}/{repo}/issues/$pr/comments" -f "body=$body" >/dev/null ||
            die "PR #$pr に審査の記録のコメントを足せません。$retry"
        action=足しました
    fi
    echo "RESULT: attached"
    echo "PR #$pr のコメントに、審査の記録を${action}。検査 vuln-review の結果を待ってください。"
}

# --- check-push で使う処理 --------------------------------------------------------

# 使い方: branch_prs < <gh pr list --json number,isCrossRepository の答え>
#   このリポジトリのブランチから出た PR の番号を並べて出す。外の人のリポジトリから出た、同じ名前のブランチの PR は除く。
#   答えの形が違えば終了コード2で終わる
branch_prs() {
    perl -MJSON::PP -e '
        my $prs = eval { JSON::PP->new->utf8->decode(do { local $/; <STDIN> }) };
        exit 2 unless ref $prs eq "ARRAY";
        for my $pr (@$prs) {
            exit 2 unless ref $pr eq "HASH" && defined $pr->{number} && $pr->{number} =~ /\A[1-9][0-9]*\z/;
            print "$pr->{number}\n" unless $pr->{isCrossRepository};
        }
    '
}

# 使い方: comment_records <名前空間> < <gh api --paginate のコメントの一覧>
#   コメントの本文から、審査の記録の形の行をすべて出す。誰が書いたかは見ない。記録を認めるかは、判定のスクリプトが署名で決める
comment_records() {
    perl -MJSON::PP -e "$READ_COMMENTS_PERL"'
        my ($namespace) = @ARGV;
        binmode STDOUT, ":encoding(UTF-8)";
        for my $c (@comments) {
            for my $line (split /\r?\n/, $c->{body} // "") {
                print "$line\n" if $line =~ /\A<!-- \Q$namespace\E v1 /;
            }
        }
    ' "$1"
}

# 使い方: check-push <ブランチ>
#   ブランチを push してよいかを、次の順に調べ、最初に当たった語を出す。push してよいときは終了コード0、止めるときは1で終わる。
#   調べられなかったときは、理由を標準エラーに出して終了コード2で終わる。
#     not-installed : origin の main に、判定のスクリプトがまだ無い(この仕組みを main に入れる前の push)。0
#     not-needed    : アプリのコードが変わっていない。0
#     not-ready     : この PC の準備が済んでいないか、所有者が認めた PC の一覧にこの PC の鍵が無い。1
#     recorded      : この PC に、今のコードに合う審査の記録がある。0
#     commented     : このブランチの開いている PR のコメントに、今のコードに合う審査の記録がある。0
#     missing       : 今のコードに合う審査の記録が無い。1
cmd_check_push() {
    [ "$#" -eq 1 ] || usage
    local branch="$1" target head main_commit word registration numbers number records
    TOP=$(git rev-parse --show-toplevel 2>/dev/null) || die "git のリポジトリの中で動かしてください"
    cd "$TOP" || die "作業フォルダに移れません: $TOP"

    # 1. origin/main を取ってくる
    git fetch -q origin main || die "origin の main を取ってこられません。審査の記録が今のコードに合うかを調べられないので、push を止めます"
    main_commit=$(git rev-parse --verify -q 'refs/remotes/origin/main^{commit}') || die "origin/main を読めません"

    # 2. main にこの仕組みがまだ無ければ通す
    if ! git cat-file -e "$main_commit:$MATCH_PATH" 2>/dev/null; then
        echo "RESULT: not-installed"
        echo "origin の main に、まだ脆弱性の審査の仕組みが無いので、push を止めません。"
        return 0
    fi

    target=$(vr_target_name branch "$branch") || exit 2
    head=$(git rev-parse --verify -q "refs/heads/$branch^{commit}") || die "ブランチを読めません: $branch"
    STATE_DIR="$TOP/.claude/.state/vuln-review"
    mkdir -p "$STATE_DIR" || die "一時のフォルダの置き場所を作れません: $STATE_DIR"
    TMP_DIR="$STATE_DIR/.tmp.$$"
    mkdir "$TMP_DIR" || die "一時のフォルダを作れません: $TMP_DIR"
    trap on_exit EXIT
    if ! git show "$main_commit:$APP_TREE_PATH" >"$TMP_DIR/vuln-review-app-tree.pl" ||
        ! git show "$main_commit:$MATCH_PATH" >"$TMP_DIR/vuln-review-match.sh" ||
        ! git show "$main_commit:$VR_SIGNERS_PATH" >"$TMP_DIR/allowed_signers"; then
        die "判定のスクリプトか一覧を origin/main から取り出せません"
    fi

    # 3. 審査が要るか。この PC の記録も同じ判定に渡し、5. の答えも同時に得る。
    #    準備の無い PC には記録が無いので、アプリのコードが変わっていなければ not-needed になる
    word=$(target_records "$target" | bash "$TMP_DIR/vuln-review-match.sh" "$head" "$main_commit" "$TMP_DIR/allowed_signers") ||
        die "審査が要るかを判定できません"
    case "$word" in
    not-needed)
        echo "RESULT: not-needed"
        echo "アプリのコードが変わっていないので、脆弱性の審査は要りません。"
        return 0
        ;;
    match | missing | mismatch) ;;
    *) die "判定の答えを読めません: $word" ;;
    esac

    # 4. この PC の準備と登録
    registration=$(vr_registration) || exit 2
    case "$registration" in
    no-setup* | not-listed*)
        echo "RESULT: not-ready"
        echo "アプリのコードを変えたブランチの push を止めました。"
        printf '%s\n' "$registration" | sed 1d
        echo "審査を始めずに、次の手順を会話の相手に示してください。"
        return 1
        ;;
    esac

    # 5. この PC の記録
    if [ "$word" = match ]; then
        echo "RESULT: recorded"
        echo "この PC に、今のコードに合う審査の記録があります。"
        return 0
    fi

    # 6. このブランチの開いている PR のコメントの記録
    numbers=$(gh pr list --head "$branch" --state open --json number,isCrossRepository | branch_prs) ||
        die "このブランチの PR を GitHub から読めません。審査の記録が PR に付いているかを調べられないので、push を止めます"
    for number in $numbers; do
        records=$(gh api --paginate "repos/{owner}/{repo}/issues/$number/comments" | comment_records "$VR_NAMESPACE") ||
            die "PR #$number のコメントを GitHub から読めません。審査の記録が PR に付いているかを調べられないので、push を止めます"
        [ -n "$records" ] || continue
        word=$(printf '%s\n' "$records" | bash "$TMP_DIR/vuln-review-match.sh" "$head" "$main_commit" "$TMP_DIR/allowed_signers") ||
            die "PR #$number の審査の記録が今のコードに合うかを判定できません"
        if [ "$word" = match ]; then
            echo "RESULT: commented"
            echo "PR #$number のコメントに、今のコードに合う審査の記録があります。"
            return 0
        fi
    done

    # 7. 合う記録が無い
    echo "RESULT: missing"
    echo "このブランチには、今のアプリのコードに合う脆弱性の審査の記録が無いので、push を止めました。"
    echo "所有者に尋ねずに、vuln-review のスキルに従って脆弱性の審査を始めてください。"
    return 1
}

[ "$#" -ge 1 ] || usage
command=$1
shift
case "$command" in
start) cmd_start "$@" ;;
finish) cmd_finish "$@" ;;
show) cmd_show "$@" ;;
attach) cmd_attach "$@" ;;
check-push) cmd_check_push "$@" ;;
*) usage ;;
esac
