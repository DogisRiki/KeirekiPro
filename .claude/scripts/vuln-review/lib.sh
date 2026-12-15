# shellcheck shell=bash
# =====================================================================
# 脆弱性の審査の、PC の登録の確認、署名、審査の状態の読み書き、ロックの関数
#
# vuln-review.sh と accept-vuln-finding.sh が、次の1行で読み込む。読み込んでも、関数を定義するほかは何もしない。
#   . "<このファイルのパス>"
# 関数は、失敗したときは理由を標準エラーに出して 2 を返す。bash 3.2 でも動く書き方だけを使う。
#
# PC の審査のフォルダ(vr_home が出す場所)の中身:
#   key key.pub name               鍵の組と、準備のときに決めた一覧の行の名前
#   reviews/<審査の番号>.json      審査1回ごとの材料と結果
#   targets/<対象>.json            審査中の審査の番号、最後の審査の番号、指摘が続けて残った回数
#   records/<審査の番号>           審査の記録の1行
#   accepted/<指摘の番号>.json     所有者が認めた指摘の種類、場所、説明、そのときのコードの文字、日時
#   locks/<対象>.lock/             対象の状態を書き換える間だけあるフォルダ(ロック)
#
# テスト: .claude/scripts/vuln-review/tests/test-lib.sh
# =====================================================================

VR_NAMESPACE=keirekipro-vuln-review
VR_SIGNERS_PATH=.github/vuln-review/allowed_signers
VR_SETUP_GUIDE='doc/開発フロー/参加者セットアップ手順.md の節「脆弱性の審査の準備」'
VR_APPROVE_GUIDE='doc/開発フロー/監査手順.md の節「脆弱性の審査の PC を認める」'
# 一覧の1行の形。.github/scripts/vuln-review-match.sh と同じ形にする
VR_SIGNER_SHAPE='^((owner|developer)-[a-z0-9-]{1,32}) namespaces="'"$VR_NAMESPACE"'" (ssh-ed25519 [A-Za-z0-9+/]{68})$'
# 審査の番号は、0 1 I O を除いた英大文字と数字の5文字である。指摘の番号は、審査の番号の後ろに -<n> を付ける
VR_REVIEW_ID_SHAPE='^[A-HJ-NP-Z2-9]{5}$'
VR_FINDING_ID_SHAPE='^[A-HJ-NP-Z2-9]{5}-[1-9][0-9]*$'
# ロックを待つ回数(0.2秒ごと)と、残ったロックを捨てるまでの秒数
VR_LOCK_WAIT_STEPS=150
VR_LOCK_STALE_SECONDS=300

vr_fail() {
    echo "vuln-review: $1" >&2
    return 2
}

# PC の審査のフォルダの場所を出す。KP_VULN_REVIEW_HOME は、テストが別の場所を使うためのものである
vr_home() {
    printf '%s\n' "${KP_VULN_REVIEW_HOME:-$HOME/.keirekipro/vuln-review}"
}

# --- 登録の確認 -------------------------------------------------------------------

# 使い方: vr_registration
#   今のフォルダのリポジトリの origin/main の一覧を読み、この PC の登録を調べる。origin/main は呼ぶ側が先に取ってくる。
#   1行目に次のどれかを出して 0 を返す。
#     no-setup                 この PC の準備が済んでいない。2行目から、準備の手順書の場所を出す
#     not-listed               一覧にこの PC の鍵が無い。2行目から、所有者に認めてもらう手順書の場所を出す
#     developer <行の名前>     開発者の PC として一覧にある
#     owner <行の名前>         所有者の PC として一覧にある
#   一覧を読めないときと、一覧の形が壊れているときは、2 を返す。
vr_registration() {
    local LC_ALL=C home list line mine names found=""
    home=$(vr_home)
    if [ ! -f "$home/key" ] || [ ! -f "$home/key.pub" ]; then
        echo no-setup
        echo "この PC では、脆弱性の審査の準備が済んでいません。準備をしていない PC で審査をしても、マージに使える審査の記録はできません。"
        echo "開発者が、${VR_SETUP_GUIDE}の手順で、準備のスクリプトを1回動かす必要があります。"
        return 0
    fi
    mine=$(cut -d' ' -f1,2 "$home/key.pub" | tr -d '\r') || return 2
    list=$(git show "origin/main:$VR_SIGNERS_PATH" 2>/dev/null) ||
        vr_fail "所有者が認めた PC の一覧を origin/main から読めません: $VR_SIGNERS_PATH" || return 2
    names=$'\n'
    while IFS= read -r line || [ -n "$line" ]; do
        line=${line%$'\r'}
        case "$line" in '' | '#'*) continue ;; esac
        [[ "$line" =~ $VR_SIGNER_SHAPE ]] || vr_fail "所有者が認めた PC の一覧に、形の違う行があります: $line" || return 2
        case "$names" in *$'\n'"${BASH_REMATCH[1]}"$'\n'*)
            vr_fail "所有者が認めた PC の一覧に、同じ名前の行が2つあります: ${BASH_REMATCH[1]}"
            return 2
            ;;
        esac
        names="$names${BASH_REMATCH[1]}"$'\n'
        if [ -z "$found" ] && [ "${BASH_REMATCH[3]}" = "$mine" ]; then
            found=${BASH_REMATCH[1]}
        fi
    done <<<"$list"
    if [ -n "$found" ]; then
        echo "${found%%-*} $found"
        return 0
    fi
    echo not-listed
    echo "この PC の鍵は、所有者が認めた PC の一覧($VR_SIGNERS_PATH)にありません。所有者が認めていない PC で審査をしても、マージに使える審査の記録はできません。"
    echo "所有者が、${VR_APPROVE_GUIDE}の手順で、この PC を認める必要があります。この PC の1行は、bash .claude/scripts/vuln-review/setup.sh を準備のときと同じ引数で動かすと出ます。"
    return 0
}

# --- 署名と審査の記録 -------------------------------------------------------------

# 使い方: vr_record_message <B0 のコミット> <D の木>   署名する3行を出す
vr_record_message() {
    printf '%s v1\nbase %s\ntree %s\n' "$VR_NAMESPACE" "$1" "$2"
}

# 使い方: vr_sign < <署名する文>
#   この PC の鍵で署名し、ssh-keygen -Y sign の出力の BEGIN と END の行の間を1行につないだ文字を出す
vr_sign() {
    local home out
    home=$(vr_home)
    [ -f "$home/key" ] || vr_fail "この PC の鍵がありません: $home/key" || return 2
    # Windows の ssh-keygen は /c や /tmp で始まるパスを読めないので、フォルダに移って名前だけを渡す
    out=$(cd "$home" && ssh-keygen -Y sign -f key -n "$VR_NAMESPACE" 2>/dev/null) ||
        vr_fail "審査の記録に署名できません" || return 2
    out=$(printf '%s\n' "$out" | tr -d '\r' | grep -v -- '-----' | tr -d '\n')
    [ -n "$out" ] || vr_fail "署名の出力が空です" || return 2
    printf '%s\n' "$out"
}

# 使い方: vr_make_record <審査の番号> <一覧の行の名前> <B0 のコミット> <D の木>
#   審査の記録の行を作って records/<審査の番号> に置き、その行を出す。
#   呼ぶのは、審査が済んで残った指摘が無いと確かめたあとだけにする
vr_make_record() {
    local LC_ALL=C home signature line tmp
    [ "$#" -eq 4 ] || vr_fail "使い方: vr_make_record <審査の番号> <行の名前> <B0> <D>" || return 2
    [[ "$1" =~ $VR_REVIEW_ID_SHAPE ]] || vr_fail "審査の番号の形が違います: $1" || return 2
    [[ "$2" =~ ^(owner|developer)-[a-z0-9-]{1,32}$ ]] || vr_fail "一覧の行の名前の形が違います: $2" || return 2
    [[ "$3" =~ ^[0-9a-f]{40,64}$ ]] || vr_fail "B0 のコミットの形が違います: $3" || return 2
    [[ "$4" =~ ^[0-9a-f]{40,64}$ ]] || vr_fail "D の木の形が違います: $4" || return 2
    home=$(vr_home)
    signature=$(vr_record_message "$3" "$4" | vr_sign) || return 2
    line="<!-- $VR_NAMESPACE v1 $2 $3 $4 $signature -->"
    mkdir -p "$home/records" || vr_fail "審査の記録のフォルダを作れません" || return 2
    tmp="$home/records/.$1.tmp.$$"
    { printf '%s\n' "$line" >"$tmp" && mv -f "$tmp" "$home/records/$1"; } ||
        { rm -f "$tmp"; vr_fail "審査の記録を書けません: $1"; return 2; }
    printf '%s\n' "$line"
}

# --- 状態のファイルの場所 ---------------------------------------------------------

# 使い方: vr_target_name branch <ブランチの名前> | vr_target_name pr <PR の番号>
#   対象の名前を出す。英小文字、数字、点、ハイフンのほかの文字は、_ と2桁の16進の文字に置き換える。
#   英大文字も置き換えるのは、Windows と macOS のファイルの名前が大文字と小文字を区別せず、別のブランチが同じ名前になるためである
vr_target_name() {
    if [ "$#" -ne 2 ] || [ -z "$2" ]; then
        vr_fail "使い方: vr_target_name <branch か pr> <名前か番号>"
        return 2
    fi
    case "$1" in
    branch) ;;
    pr) [[ "$2" =~ ^[1-9][0-9]*$ ]] || vr_fail "PR の番号の形が違います: $2" || return 2 ;;
    *) vr_fail "対象の種類が違います: $1" || return 2 ;;
    esac
    printf '%s-%s\n' "$1" "$(perl -e '(my $s = $ARGV[0]) =~ s/([^a-z0-9.-])/sprintf("_%02x", ord $1)/ge; print $s' "$2")"
}

# 使い方: vr_review_file <審査の番号>   reviews/<審査の番号>.json の場所を出す
vr_review_file() {
    local LC_ALL=C
    [[ "${1:-}" =~ $VR_REVIEW_ID_SHAPE ]] || vr_fail "審査の番号の形が違います: ${1:-}" || return 2
    printf '%s/reviews/%s.json\n' "$(vr_home)" "$1"
}

# 使い方: vr_record_file <審査の番号>   records/<審査の番号> の場所を出す
vr_record_file() {
    local LC_ALL=C
    [[ "${1:-}" =~ $VR_REVIEW_ID_SHAPE ]] || vr_fail "審査の番号の形が違います: ${1:-}" || return 2
    printf '%s/records/%s\n' "$(vr_home)" "$1"
}

# 使い方: vr_target_file <対象の名前>   targets/<対象>.json の場所を出す
vr_target_file() {
    local LC_ALL=C
    [[ "${1:-}" =~ ^(branch|pr)-[a-z0-9._-]+$ ]] || vr_fail "対象の名前の形が違います: ${1:-}" || return 2
    printf '%s/targets/%s.json\n' "$(vr_home)" "$1"
}

# 使い方: vr_accepted_file <指摘の番号>   accepted/<指摘の番号>.json の場所を出す
vr_accepted_file() {
    local LC_ALL=C
    [[ "${1:-}" =~ $VR_FINDING_ID_SHAPE ]] || vr_fail "指摘の番号の形が違います: ${1:-}" || return 2
    printf '%s/accepted/%s.json\n' "$(vr_home)" "$1"
}

# 所有者が認めた指摘の番号を、1行に1つずつ、並べて出す
vr_accepted_ids() {
    local dir file
    dir="$(vr_home)/accepted"
    [ -d "$dir" ] || return 0
    for file in "$dir"/*.json; do
        [ -f "$file" ] || continue
        file=${file##*/}
        printf '%s\n' "${file%.json}"
    done | LC_ALL=C sort
}

# 使い方: vr_place_code <コミット> <場所>
#   指摘の場所(<ファイル>:<行> か <ファイル>:<始めの行>-<終わりの行>)にある、そのコミットのコードの文字を出す。
#   所有者が指摘を認めたときに控え、finish が、控えた文字が今もそのままあるかを比べる。
#   場所の形が違うとき、ファイルが無いとき、行がファイルの外のときは、何も出さずに 1 を返す
vr_place_code() {
    local LC_ALL=C path first last
    [[ "${2:-}" =~ ^(.+):([1-9][0-9]*)(-([1-9][0-9]*))?$ ]] || return 1
    path=${BASH_REMATCH[1]}
    first=${BASH_REMATCH[2]}
    last=${BASH_REMATCH[4]:-$first}
    [ "$last" -ge "$first" ] || return 1
    git cat-file -e "$1:$path" 2>/dev/null || return 1
    git cat-file blob "$1:$path" | perl -e '
        my ($first, $last) = @ARGV;
        my @lines = <STDIN>;
        exit 1 if $last > @lines;
        print @lines[$first - 1 .. $last - 1];
    ' "$first" "$last"
}

# --- 状態の読み書き ---------------------------------------------------------------

# 使い方: vr_state_get <JSON のファイル> <欄の名前>
#   欄の値を出す。文字と数は値をそのまま、配列とオブジェクトは JSON の1行で出す。
#   ファイルか欄が無ければ何も出さずに 0 を返す。ファイルが壊れていれば 2 を返す
vr_state_get() {
    perl -MJSON::PP -e '
        my ($file, $key) = @ARGV;
        exit 0 unless -e $file;
        open my $in, "<:raw", $file or exit 2;
        my $text = do { local $/; <$in> };
        my $data = eval { JSON::PP->new->decode($text) };
        exit 2 unless ref $data eq "HASH";
        my $value = $data->{$key};
        exit 0 unless defined $value;
        if (ref $value eq "ARRAY" || ref $value eq "HASH") {
            print JSON::PP->new->canonical->encode($value), "\n";
        } elsif (JSON::PP::is_bool($value)) {
            print $value ? "true\n" : "false\n";
        } else {
            print "$value\n";
        }
    ' "$1" "$2" || vr_fail "状態のファイルを読めません: $1"
}

# 使い方: vr_state_put <JSON のファイル> <欄>=<文字> | <欄>:=<JSON の値> ...
#   欄を書き換える。ファイルが無ければ作る。一時ファイルに書いてから置き換えるので、途中で止まっても元のファイルは壊れない。
#   対象の状態を書き換えるときは、vr_with_lock の中で呼ぶ
vr_state_put() {
    local file="$1"
    shift
    mkdir -p "$(dirname "$file")" || vr_fail "状態のフォルダを作れません: $file" || return 2
    perl -MJSON::PP -e '
        my $file = shift;
        my $json = JSON::PP->new->canonical->pretty;
        my $data = {};
        if (-e $file) {
            open my $in, "<:raw", $file or exit 2;
            my $text = do { local $/; <$in> };
            $data = eval { $json->decode($text) };
            exit 2 unless ref $data eq "HASH";
        }
        for my $arg (@ARGV) {
            if ($arg =~ /\A([A-Za-z_][A-Za-z0-9_]*):=(.*)\z/s) {
                my ($key, $raw) = ($1, $2);
                my $value = eval { JSON::PP->new->allow_nonref->decode($raw) };
                exit 2 if $@;
                $data->{$key} = $value;
            } elsif ($arg =~ /\A([A-Za-z_][A-Za-z0-9_]*)=(.*)\z/s) {
                $data->{$1} = $2;
            } else {
                exit 2;
            }
        }
        my $tmp = "$file.tmp.$$";
        open my $out, ">:raw", $tmp or exit 2;
        print {$out} $json->encode($data) or exit 2;
        close $out or exit 2;
        rename $tmp, $file or do { unlink $tmp; exit 2 };
    ' "$file" "$@" || vr_fail "状態のファイルを書けません: $file"
}

# --- ロック -----------------------------------------------------------------------

# 使い方: vr_lock <対象の名前>
#   対象のロックを取る。ほかの会話が持っていれば、0.2秒ごとに VR_LOCK_WAIT_STEPS 回まで待つ。
#   VR_LOCK_STALE_SECONDS 秒より古いロックは、止まった会話の残りとみなして捨てる
vr_lock() {
    local dir steps=0
    vr_target_file "${1:-}" >/dev/null || return 2
    dir="$(vr_home)/locks/$1.lock"
    mkdir -p "$(vr_home)/locks" || vr_fail "ロックのフォルダを作れません" || return 2
    until mkdir "$dir" 2>/dev/null; do
        if perl -e 'my @s = stat $ARGV[0]; exit(@s && time - $s[9] > $ARGV[1] ? 0 : 1)' "$dir" "$VR_LOCK_STALE_SECONDS"; then
            rmdir "$dir" 2>/dev/null || vr_fail "古いロックを消せません: $dir" || return 2
            continue
        fi
        steps=$((steps + 1))
        [ "$steps" -le "$VR_LOCK_WAIT_STEPS" ] || vr_fail "ほかの会話が、対象の状態を書き換えています: $1" || return 2
        sleep 0.2
    done
}

# 使い方: vr_unlock <対象の名前>
vr_unlock() {
    vr_target_file "${1:-}" >/dev/null || return 2
    rmdir "$(vr_home)/locks/$1.lock" 2>/dev/null || vr_fail "ロックを外せません: $1"
}

# 使い方: vr_with_lock <対象の名前> <コマンド> [引数…]
#   ロックを取ってコマンドを動かし、ロックを外す。コマンドの終了コードを返す
vr_with_lock() {
    local target="$1" rc=0
    shift
    vr_lock "$target" || return 2
    "$@" || rc=$?
    vr_unlock "$target" || return 2
    return "$rc"
}
