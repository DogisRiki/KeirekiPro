#!/usr/bin/env bash
# =====================================================================
# 所有者が誤りだと認めた脆弱性の指摘を外すフック(UserPromptExpansion、matcher は vuln-accept)
#
# 所有者が会話で /vuln-accept K7Q2M-1 K7Q2M-2 と打つと動く。Claude はこのコマンドを呼べない
# (スキル vuln-accept は disable-model-invocation: true)。次の順に動く。
#   1. 所有者が認めた PC の一覧で、この PC の行が owner- で始まることを確かめる。違えば止め、そのあとの順番を出す
#   2. 番号の指摘が、この PC の審査の、残った指摘にあることを確かめる。1つでも無ければ、何も外さずに止める
#   3. 認めた指摘として、番号、種類、場所、説明、指摘の場所のコードの文字、日時を accepted/<指摘の番号>.json に控える
#   4. その審査の残りが0件になったら、審査した B0 と D で審査の記録を作る
#   5. 外した番号と、残った番号と、記録ができたかを additionalContext で Claude に渡す
# 途中で失敗したら、書いたものを元に戻し、何も外さずに終了コード2で止める。止める理由は標準エラーに出す
# (UserPromptExpansion で終了コード2を返すと、展開が止まり、標準エラーが会話の相手に見える)。
#
# テスト: .claude/hooks/tests/test-accept-vuln-finding.sh
# =====================================================================
set -uo pipefail

LIB="$(cd "$(dirname "$0")" && pwd)/../scripts/vuln-review/lib.sh"

# 入力の JSON から、コマンドの名前、作業フォルダ、指摘の番号(空白で分け、重なりを除く)を1行ずつ出す
read -r -d '' PARSE_PERL <<'EOF' || true
use strict;
use warnings;
use JSON::PP;
my $data = eval { JSON::PP->new->decode(do { local $/; <STDIN> }) };
exit 2 unless ref $data eq 'HASH';
my ($name, $cwd, $args) = map { defined $_ && !ref $_ ? "$_" : '' } @{$data}{qw(command_name cwd command_args)};
exit 2 if "$name$cwd" =~ /[\r\n]/;
my %seen;
my @ids = grep { !$seen{$_}++ } split ' ', $args;
print "$name\n$cwd\n", join(' ', @ids), "\n";
EOF

# 審査の指摘の JSON と番号を受け、番号ごとに、残った指摘なら「OK<タブ>番号<タブ>場所」を、そうでなければ「NG<タブ>番号」を出す
read -r -d '' CHECK_PERL <<'EOF' || true
use strict;
use warnings;
use JSON::PP;
my ($json, @ids) = @ARGV;
my $findings = eval { JSON::PP->new->decode($json) };
exit 2 unless ref $findings eq 'ARRAY';
my %by_id = map { ref $_ eq 'HASH' && defined $_->{id} ? ($_->{id} => $_) : () } @$findings;
for my $id (@ids) {
    my $f = $by_id{$id};
    my $place = $f ? ($f->{place} // '') : '';
    if ($f && $f->{remaining} && $place ne '' && $place !~ /[\t\r\n]/) {
        print "OK\t$id\t$place\n";
    } else {
        print "NG\t$id\n";
    }
}
EOF

# 審査の状態のファイル、控えのフォルダ、一時ファイルの名前に付ける数、日時、審査の番号と、番号とコードの文字の組を受ける。
# 番号ごとに控えを一時ファイル(.<番号>.json.tmp.<数>)に書き、1行目に残った番号を、2行目に書き換えた指摘の JSON を出す
read -r -d '' WRITE_PERL <<'EOF' || true
use strict;
use warnings;
use JSON::PP;
my ($review_file, $dir, $pid, $now, $rid, %code) = @ARGV;
my $json = JSON::PP->new->canonical;
my $pretty = JSON::PP->new->canonical->pretty;
open my $in, '<:raw', $review_file or exit 2;
my $review = eval { $json->decode(do { local $/; <$in> }) };
close $in;
exit 2 unless ref $review eq 'HASH' && ref $review->{findings} eq 'ARRAY';
my @left;
for my $f (@{ $review->{findings} }) {
    if (exists $code{ $f->{id} }) {
        my $memo = {
            id => $f->{id}, review => $rid, n => $f->{n}, kind => $f->{kind}, place => $f->{place},
            description => $f->{description}, code => $code{ $f->{id} }, accepted_at => $now + 0,
        };
        open my $out, '>:raw', "$dir/.$f->{id}.json.tmp.$pid" or exit 2;
        print {$out} $pretty->encode($memo) or exit 2;
        close $out or exit 2;
        $f->{remaining} = JSON::PP::false;
    } elsif ($f->{remaining}) {
        push @left, $f->{id};
    }
}
print join(' ', @left), "\n", $json->encode($review->{findings}), "\n";
EOF

# Claude に渡す文を、UserPromptExpansion の hookSpecificOutput の JSON にして出す
read -r -d '' OUTPUT_PERL <<'EOF' || true
use strict;
use warnings;
use JSON::PP;
my $text = do { local $/; <STDIN> };
print JSON::PP->new->canonical->encode({
    hookSpecificOutput => { hookEventName => 'UserPromptExpansion', additionalContext => $text },
}), "\n";
EOF

# 使い方: stop <理由>   理由を標準エラーに出して、終了コード2で終わる
stop() {
    printf '[vuln-accept] %s\n' "$1" >&2
    exit 2
}

# 開発者の PC と、準備や登録が済んでいない PC で出す文
OWNER_ONLY="この PC は所有者の PC ではないので、指摘を外せません。指摘が誤りかどうかは、所有者の判断が要ります。何も外していません。
このあとは、次の順に進みます。
1. 開発者が、自分で push して PR を作ります。Claude の push は、審査の記録が無いので止まったままです。
2. 所有者が、自分の PC の会話で、その PR の審査を Claude に頼みます。頼むときは、PR の番号を挙げます。
3. 所有者の PC の Claude が、その PR をはじめから審査します。同じ指摘が出たら、所有者が、自分の会話で、その指摘を誤りだと認めるかを決めます。
4. 所有者の PC でできた審査の記録が、その PR のマージに使われます。"

# --- ロックの中で外す処理 -------------------------------------------------------------
# 次の変数を使う: RID(審査の番号)、NAME(一覧の行の名前)、IDS(番号の配列)、REVIEW_FILE、TARGET_FILE、HOME_DIR
# 結果は、LEFT(残った番号)、RECORDED(記録を作ったら1)、NO_CODE(コードを読めなかった番号)に入れる

# 書いた一時ファイル、置いた控え、作った記録、写しを、書く前の状態に戻す
rollback() {
    local id
    for id in "${IDS[@]}"; do
        rm -f "$HOME_DIR/accepted/.$id.json.tmp.$$"
    done
    for id in ${MOVED:-}; do
        rm -f "$HOME_DIR/accepted/$id.json"
    done
    if [ "${RECORDED:-0}" = 1 ]; then rm -f "$(vr_record_file "$RID")"; fi
    if [ -f "$REVIEW_FILE.bak.$$" ]; then mv -f "$REVIEW_FILE.bak.$$" "$REVIEW_FILE"; fi
    if [ -f "$TARGET_FILE.bak.$$" ]; then mv -f "$TARGET_FILE.bak.$$" "$TARGET_FILE"; fi
    RECORDED=0
}

accept_in_lock() {
    local status findings checked word id place head code out base tree new_findings
    local ok_ids=() places=() pairs=() bad="" i
    status=$(vr_state_get "$REVIEW_FILE" status) || return 2
    if [ "$status" != remaining ]; then
        echo "[vuln-accept] 審査 $RID は、指摘が残った審査ではありません(状態: ${status:-なし})。何も外していません。" >&2
        return 2
    fi
    findings=$(vr_state_get "$REVIEW_FILE" findings) || return 2
    checked=$(perl -e "$CHECK_PERL" "$findings" "${IDS[@]}") ||
        { echo "[vuln-accept] 審査 $RID の指摘を読めません。何も外していません。" >&2; return 2; }
    while IFS=$'\t' read -r word id place; do
        if [ "$word" = OK ]; then
            ok_ids+=("$id")
            places+=("$place")
        else
            bad="$bad $id"
        fi
    done <<<"$checked"
    if [ -n "$bad" ] || [ "${#ok_ids[@]}" -ne "${#IDS[@]}" ]; then
        echo "[vuln-accept] 次の番号は、審査 $RID の残った指摘にありません:$bad。何も外していません。" >&2
        return 2
    fi

    head=$(vr_state_get "$REVIEW_FILE" head) || return 2
    NO_CODE=""
    for i in "${!ok_ids[@]}"; do
        code=$(vr_place_code "$head" "${places[$i]}" && echo x) || code=x
        code=${code%x}
        [ -n "$code" ] || NO_CODE="$NO_CODE ${ok_ids[$i]}"
        pairs+=("${ok_ids[$i]}" "$code")
    done

    MOVED=""
    RECORDED=0
    if ! mkdir -p "$HOME_DIR/accepted" || ! cp "$REVIEW_FILE" "$REVIEW_FILE.bak.$$" ||
        { [ -f "$TARGET_FILE" ] && ! cp "$TARGET_FILE" "$TARGET_FILE.bak.$$"; }; then
        rollback
        echo "[vuln-accept] 審査の状態の写しを作れません。何も外していません。" >&2
        return 2
    fi
    if ! out=$(perl -e "$WRITE_PERL" "$REVIEW_FILE" "$HOME_DIR/accepted" "$$" "$(date +%s)" "$RID" "${pairs[@]}"); then
        rollback
        echo "[vuln-accept] 認めた指摘の控えを書けません。何も外していません。" >&2
        return 2
    fi
    LEFT=$(printf '%s\n' "$out" | sed -n 1p)
    new_findings=$(printf '%s\n' "$out" | sed -n 2p)

    if [ -z "$LEFT" ]; then
        if ! base=$(vr_state_get "$REVIEW_FILE" base) || ! tree=$(vr_state_get "$REVIEW_FILE" tree) ||
            ! vr_make_record "$RID" "$NAME" "$base" "$tree" >/dev/null; then
            rollback
            echo "[vuln-accept] 審査の記録を作れません。何も外していません。" >&2
            return 2
        fi
        RECORDED=1
    fi
    for id in "${ok_ids[@]}"; do
        if ! mv -f "$HOME_DIR/accepted/.$id.json.tmp.$$" "$HOME_DIR/accepted/$id.json"; then
            rollback
            echo "[vuln-accept] 認めた指摘の控えを置けません。何も外していません。" >&2
            return 2
        fi
        MOVED="$MOVED $id"
    done
    if [ "$RECORDED" = 1 ]; then
        if ! vr_state_put "$REVIEW_FILE" status=recorded "findings:=$new_findings" ||
            ! vr_state_put "$TARGET_FILE" "remaining_count:=0"; then
            rollback
            echo "[vuln-accept] 審査の状態を書けません。何も外していません。" >&2
            return 2
        fi
    elif ! vr_state_put "$REVIEW_FILE" "findings:=$new_findings"; then
        rollback
        echo "[vuln-accept] 審査の状態を書けません。何も外していません。" >&2
        return 2
    fi
    rm -f "$REVIEW_FILE.bak.$$" "$TARGET_FILE.bak.$$"
    return 0
}

# --- 本体 -------------------------------------------------------------------------

main() {
    local parsed command_name cwd id_line id top registration target text
    parsed=$(perl -e "$PARSE_PERL") || stop "フックの入力を読めませんでした。何も外していません。"
    command_name=$(printf '%s\n' "$parsed" | sed -n 1p)
    cwd=$(printf '%s\n' "$parsed" | sed -n 2p)
    id_line=$(printf '%s\n' "$parsed" | sed -n 3p)
    # matcher が vuln-accept のほかの展開でこのフックを呼んでも、何もしない
    [ "$command_name" = vuln-accept ] || exit 0

    # shellcheck source=.claude/scripts/vuln-review/lib.sh
    . "$LIB" || stop "部品を読み込めません: $LIB"
    [ -n "$id_line" ] || stop "外す指摘の番号を付けて、/vuln-accept K7Q2M-1 K7Q2M-2 のように打ってください。何も外していません。"
    IDS=()
    RID=""
    for id in $id_line; do
        [[ "$id" =~ $VR_FINDING_ID_SHAPE ]] ||
            stop "指摘の番号の形が違います: $id。番号は、K7Q2M-1 のように、審査の番号のあとに -<数> を付けた形です。何も外していません。"
        [ -z "$RID" ] || [ "$RID" = "${id%-*}" ] ||
            stop "1回のコマンドで外せるのは、1つの審査の指摘だけです: $RID と ${id%-*}。何も外していません。"
        RID=${id%-*}
        IDS+=("$id")
    done

    if ! top=$(cd "$cwd" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null) || ! cd "$top"; then
        stop "会話の作業フォルダの git のリポジトリを開けません: $cwd。何も外していません。"
    fi
    git fetch -q origin main || stop "origin の main を取ってこられません。何も外していません。"
    registration=$(vr_registration) || stop "所有者が認めた PC の一覧を読めません。何も外していません。"
    case "$registration" in
    owner\ *) NAME=${registration#owner } ;;
    developer\ *) stop "$OWNER_ONLY" ;;
    *) stop "$OWNER_ONLY
$(printf '%s\n' "$registration" | sed 1d)" ;;
    esac

    HOME_DIR=$(vr_home)
    REVIEW_FILE=$(vr_review_file "$RID") || stop "審査の番号の形が違います: $RID。何も外していません。"
    [ -f "$REVIEW_FILE" ] || stop "この PC に、審査 $RID はありません。何も外していません。"
    if ! target=$(vr_state_get "$REVIEW_FILE" target) || ! TARGET_FILE=$(vr_target_file "$target"); then
        stop "審査 $RID の対象を読めません。何も外していません。"
    fi
    vr_with_lock "$target" accept_in_lock || exit 2

    text="/vuln-accept の結果: 所有者が誤りだと認めた指摘を外しました。
- 審査の番号: $RID
- 外した指摘: ${IDS[*]}
- 残った指摘: ${LEFT:-なし}"
    if [ "$RECORDED" = 1 ]; then
        text="$text
- 残った指摘が無くなったので、審査の記録を作りました。vuln-review のスキルの手順の、記録ができたあとの手順に戻ってください。"
    else
        text="$text
- 審査の記録は作っていません。残った指摘は、vuln-review のスキルの手順のとおりに、直すか、誤りだと考える理由を所有者に示してください。"
    fi
    if [ -n "${NO_CODE:-}" ]; then
        text="$text
- 次の指摘は、指摘の場所のコードを読めなかったので、あとの審査で同じ指摘が出たら残りに数えます:$NO_CODE"
    fi
    printf '%s' "$text" | perl -e "$OUTPUT_PERL" || exit 2
}

main
