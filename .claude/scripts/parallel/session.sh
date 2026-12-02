#!/bin/bash
# =====================================================================
# 着手のときの調べと記録のスクリプト(session.sh)
#
# 使い方: bash .claude/scripts/parallel/session.sh <サブコマンド> ...
#   check-start <N> [--session <ID>]
#       Issue #N に着手してよいかを調べ、標準出力に JSON を1行出す(終了コード0)。
#         folder_conflict  いまの作業フォルダの、ほかの作業中のセッションの記録(session_id started_at last_seen)
#         leftovers        Issue #N の作りかけ(folder is_self kinds branch active_session)。
#                          kinds は started spec changes branch の順。started は、ほかの作業中のセッションの着手の記録
#                          (予約か claim)。session_id が空でなく自分と違い、sessions/ にその記録があって作業フォルダが
#                          無くなっておらず、folder が開かれている作業フォルダで handed_over_from に無いもの。
#                          started の要素の active_session は、その記録のセッション
#         branch_only      Issue #N のブランチのうち、どの作業フォルダでも開かれていないもの(branch where)
#         capacity         limit(設定の数)と active(ほかに作業中のセッションのうち、返答している途中のもの。issue folder last_seen)
#       最初に prune を行う(prune の標準出力は捨て、消せなかった名前などの標準エラーはそのまま出す)。
#       Issueの記録の branch が空でなければ、錠を取る前に、そのブランチから作った PR がマージ済みかを
#       gh pr list --head <branch> --state merged で問い合わせる。マージ済みの PR が1つ以上あれば、
#       そのブランチを使い終えたものとして扱い、leftovers の started branch changes と branch_only に出さない
#       (spec の作りかけは、これまでどおり出す)。gh が無いとき、問い合わせに失敗したとき、答えが数でないときは、
#       マージ済みでないものとして扱う。
#       folder_conflict leftovers branch_only がすべて空なら、Issue #N の着手の予約を issues/<N>.json に書く。
#         記録が無ければ、いまの作業フォルダとこのセッションのIDと空の branch で作る
#         記録がいまの作業フォルダとこのセッションのものなら(同じセッションの打ち直し)、updated_at だけを書き直す
#         それ以外(閉じたセッションの予約や、片付けを待つ記録)は、folder session_id updated_at を書き直し、
#           branch を空にする(handed_over_from は残す)
#   claim <N> --branch <ブランチ> [--session <ID>]
#       Issueの記録 issues/<N>.json を、記録の錠の中で読んでから書く。
#       記録がほかのセッションのもの(folder が空でなくいまの作業フォルダと違う(core.ignorecase に従って比べる)、
#       または session_id が空でなくこのセッションのIDも空でなく2つが違う)なら、書き直さずに
#       「[parallel] 着手できない: Issue #<N> は、別のセッション(作業フォルダ <folder>、セッション <session_id>)が
#       着手したものとして記録されている。」を標準エラーに出し、終了コード1で終わる。
#       記録が無ければ作る。記録の folder と session_id が空(prune が残した記録)か、記録がこのセッションのものなら、
#       folder branch session_id updated_at を書き直す(handed_over_from は残す)。
#   end <session_id>
#       所有者が「やめた」と答えたセッションの記録 sessions/<session_id>.json を消す。
#   takeover <N> (--from <作業フォルダ> | --branch <ブランチ>) [--session <ID>]
#       Issue #N の作りかけを、いまの作業フォルダに引き継ぐ。Issueの記録のブランチを B とする。
#         --from がいまの作業フォルダ: 写しもブランチの手放しもしない。いまのブランチが B でなければ git switch B
#         --from がほかの作業フォルダ: いまの作業フォルダがきれいでなければ何もせずに終了コード1。
#           前の作業フォルダの中身を一時的な索引で1つのコミット S にまとめ(前の索引と中身は変えない)、
#           前の作業フォルダが B を開いていれば手放させて(detached)いまの作業フォルダで B を開く。
#           開いていなければ、前の HEAD がいまの HEAD の先祖でないときに、何も写さずに終了コード1で
#           次の手(前の HEAD を取り込んでから /start を打ち直す)を出す。
#           git diff --binary <前の HEAD> S | git apply --3way で写す。写せなければいまの作業フォルダを元に戻し、
#           前の作業フォルダに B を開き直させて終了コード1
#         --branch: いまの作業フォルダがきれいでなければ何もせずに終了コード1。B がローカルにあれば git switch B、
#           無ければリモート(origin)から取得して git switch -c B --track origin/B
#       どれも、Issueの記録の folder と session_id をいまのものに書き直す(無ければ作る。branch は空)。
#       前の作業フォルダがほかの作業フォルダなら handed_over_from に足す。この書き直しは記録の錠の中で行い、
#       記録の持ち主は確かめない(所有者が引き継ぐと答えたあとに呼ばれるため)。
#       標準出力に、写したファイル(--from がいまの作業フォルダのときは作りかけ)の一覧と、いまのブランチを出す。
#   check-spec <feature> --issue <N> [--session <ID>]
#       ほかの作業中のセッションが spec <feature>(英小文字・数字・ハイフンだけの名前。違えば終了コード64)を
#       直しているかを調べ、標準出力に {"conflicts":[...]} の JSON を1行出す(終了コード0)。--issue が無いか数でなければ
#       終了コード64。要素は、直しているほかの作業中のセッションごとに1つで、folder session_id started_at last_seen
#       issue(issues/ の記録を session_id で引き、無ければ folder で引く。どちらも無ければ null)reason(changes か starting)を持ち、
#       started_at の古い順に並ぶ。refs/remotes/origin/main が無ければ、
#       「[parallel] 調べられない: origin/main が手元に無い」を標準エラーに出して終了コード69で終わる。
#       記録の錠の中で、いまの作業フォルダでない作業フォルダ(ディレクトリがあり bare でないもの)のうち、
#       作業中のセッション(このセッションのIDの記録を除く)があるもの W を1つずつ調べる。
#         W の .kiro/specs/<feature> が W の中身にも HEAD の木にも無ければ、W の HEAD を S とする
#         それ以外は、W の git のディレクトリに置いた一時的な索引で、W の HEAD に spec のディレクトリだけを載せた
#           一時的なコミット S を作る(W の索引と中身は変えない。S はどのブランチにも載せない)
#         origin/main と S の分かれ目 M から S までに変わった spec のファイルごとに、W の変更が origin/main に
#           中身として入っているかを、変更のかたまり(git diff -U0 の、M のファイルの行の範囲と足した行)を M の行の位置で
#           比べて判定する。差分は M→S と M→origin/main を、作り方のオプションを固定し GIT_DIFF_OPTS を外して取る。
#           W のかたまりごとに、重なるか接する main のかたまりを集め、集めたものが無い、W が置き換えた M の行が
#           集めた main のかたまりの範囲に無い、W が足した行が集めた main のかたまりの足した行の中に同じ順で現れない、
#           のどれかに当たれば入っていない。バイナリのファイル(NUL を含む)は S と origin/main の blob が同じときだけ
#           入っている。無いファイルは0行の中身として扱う。入っていないファイルが1つでもあれば、直している
#         spec の予約 specs/<feature>.json(feature folder session_id issue updated_at)の folder が W で、session_id が
#           W の作業中のセッションのIDで、updated_at から600秒たっていなければ、予約で直している(reason は starting)。
#           updated_at が負でない整数でない予約は無視する。変更でも予約でも直しているときは、reason は changes
#       直している W の作業中のセッションを、すべて要素にする。要素が1つも無ければ、錠の中で
#       specs/<feature>.json に feature folder(いまの作業フォルダ)session_id(このセッションのID)
#       issue(--issue の値)updated_at(いまの UNIX 秒)を書く(要素があれば書かない)。
#       調べの git のコマンドが失敗したときと、差分のかたまりの本文に前後の行(空白で始まる行)があるときは、
#       JSON を出さずに、どの作業フォルダで何が起きたか(前後の行のときはファイルの名前)を
#       「[parallel] 調べられない:」で始まる文で標準エラーに出し、一時的な索引を消して、終了コード69で終わる。
#       予約を書けないときも、JSON を出さずに、予約のファイルの名前を「[parallel] 調べられない:」で始まる文で
#       標準エラーに出し、終了コード69で終わる。
#   spec-names
#       すべての作業フォルダの .kiro/specs/ のディレクトリ名を、重ならないように1行ずつ出す。
#   busy-issues [--session <ID>]
#       spec があるIssueの番号と、ほかの作業中のセッションが着手の記録(予約か claim)を持つIssueの番号を、
#       記録を書かずに調べ、標準出力に {"active":[...],"spec":[...]} の JSON を1行出す(終了コード0)。
#       どちらの配列も番号の小さい順で重なりが無く、該当が無ければ空の配列。
#         active  issues/<N>.json のうち、check-start の started と同じ4つの条件(session_id が空でなく自分と違う、
#                 sessions/ にその記録がある、その作業フォルダが無くなっていない、folder が開かれている作業フォルダで
#                 handed_over_from に無い)を満たす記録の番号。folder だけが一致する記録は数えない
#         spec    .kiro/specs/*/spec.json の issue と additional_issues の番号。読む場所は、すべての作業フォルダ
#                 (spec-names と同じ一覧)の中身と、refs/remotes/origin/main の木(無ければ飛ばす)と、
#                 issues/ の記録の branch(空でないもの)のブランチの木(refs/heads/<branch>、無ければ
#                 refs/remotes/origin/<branch>。どちらも無ければ飛ばす)
#       読めない spec.json は飛ばし、「[parallel] 読めない spec.json: <場所>」を標準エラーに出す(終了コードは0のまま)。
#       記録を書かず、prune も docker も呼ばない。呼ぶ git のコマンドは読むだけのもの。
#   folder-kind
#       いまの作業フォルダが本体のフォルダなら main、worktree なら worktree を標準出力に1行出す(終了コード0)。
#       git のディレクトリと git の共通ディレクトリが同じなら本体のフォルダとする。
#   entered-worktree [--session <ID>]
#       本体のフォルダで開いた会話が worktree に移った直後に、移った先の worktree で呼ぶ。
#       本体のフォルダの .worktreeinclude に当たり、本体の .gitignore でも無視されるファイルのうち、
#       いまの作業フォルダに無いものを本体のフォルダから写す(あるものは上書きしない)。
#       標準出力に「写したファイル:」と写したファイルの一覧、または「写したファイルは無い」を出す。
#       続けて、記録の錠の中で、このセッションの記録 sessions/<ID>.json の folder と folder_key を、
#       いまの作業フォルダのものに書き直す(記録が無ければ何もしない)。セッションのIDは --session か
#       環境変数 KP_SESSION_ID で渡す。どちらも無ければ、書き直さなかったことを標準エラーに出す。
#       いまの作業フォルダが本体のフォルダのとき、写せないファイルがあったとき(全部を試してから)、
#       記録を書けないときは、理由を「[parallel]」で始まる文で標準エラーに出し、終了コード69で終わる。
#   prune
#       作業フォルダが無くなった記録と、古くなった spec の予約と、残った枠と、作業フォルダごとのボリュームと DB を片付け、
#       片付けたことを標準出力に出す。所有者が手で打っても使える。
#         最初に git worktree prune を打ち、ディレクトリが消えた worktree を git の記録から外す
#         spec の予約 specs/<feature>.json のうち、updated_at から600秒たったものと、updated_at が負でない整数でないもの
#           (欄が無いもの、読めない JSON も含む壊れた記録)を、記録の錠の中で消す(600秒たっていない予約は残す)。
#           15秒待っても錠を取れなければ、消さずに理由を標準エラーに出す(次の片付けがもう一度消しにいく)
#         枠は、lib.sh の取り戻しの条件に当たるものを取り戻す(kp_slot_reclaim)
#         sessions/ と issues/ の記録から、folder が無くなったもの(lib.sh の kp_folder_gone)を探し、
#           無くなった作業フォルダの鍵(セッションの記録の folder_key か、folder から求めた鍵)ごとに、
#           ラベル keirekipro.folder=<鍵> のコンテナを docker rm -f で消し、owner.json の folder_key が
#           その鍵の枠を種類によらず取り戻す(コンテナを消せなければ枠は取り戻さない)。
#           続けてボリューム(kp-nm-<鍵>)と DB(kp_<鍵>)を消す
#         ボリュームと DB を消し終えた鍵の作業フォルダについてだけ、記録を片付ける。
#           セッションの記録は消す。issues/<N>.json は、branch がローカルかリモートに残っていれば
#           folder と session_id を空にして残し(check-start の branch_only はこれを引く)、branch がどこにも無ければ消す
#         消し終えていない鍵(Docker につながらない、db が動いていない、消せなかった)の記録は書き換えずに残し、
#           消せなかった名前と理由を標準エラーに出す。次の prune がもう一度消しにいく
#         folder が空の issues/<N>.json は鍵が無いので、鍵の片付けを待たずに同じ規則で扱う
#
# セッションのIDは、--session の値か環境変数 KP_SESSION_ID で渡す。どちらも無ければ、
# いまの作業フォルダのセッションの記録のうち started_at がいちばん古いもの(lib.sh の kp_session_id)。
# 作業中のセッションは、sessions/ の記録のうち、issues/ に同じ session_id か同じ folder の記録があるもの。
# ただし、folder の作業フォルダが無くなったセッションの記録(prune が消し終えるまで残す記録)は数えない。
# capacity は、作業中のセッションのうち、記録の responding が真のもの(session-registry.sh が、返答を始めたときに
# 真にし、返答を終えたときと返答を終えて入力を待っているときに偽にする)だけを数える。欄が無い記録は数えない。
# folder_conflict と leftovers の active_session は、responding によらず作業中のセッションを出す。
# このスクリプトは所有者とやり取りしない。docker を呼ぶのは prune(片付けるものがあるとき)だけ。
# check-start は、記録の錠(記録の置き場所の records.lock。lib.sh の _kp_lock で取る)の中で調べと予約を行い、
# 錠を返してから JSON を出す。15秒待っても錠を取れないときと、予約を書けないときは、JSON を出さずに終了コード69で終わる。
# claim と takeover も、Issueの記録を同じ錠の中で読み書きし、15秒待っても錠を取れなければ記録を書かずに終了コード69で終わる。
# check-spec も、同じ錠の中で調べと spec の予約を行い、錠を返してから JSON を出す。15秒待っても錠を取れないときと、
# 予約を書けないときは、JSON を出さずに終了コード69で終わる。
# busy-issues も、同じ錠の中で記録を読み、錠を返してから spec.json を読んで JSON を出す。15秒待っても錠を取れないときは、
# JSON を出さずに終了コード69で終わる。
#
# 終了コード: 0(成功)、1(claim がほかのセッションの記録を断った、takeover が引き継げなかった)、64(呼び方の誤り)、
#             69(git のリポジトリの外、設定の値の誤り、記録を書けない、記録の錠を取れない、
#             check-spec の origin/main が手元に無い、check-spec の調べの git のコマンドが失敗した、
#             check-spec の差分のかたまりに前後の行が入った、
#             entered-worktree を本体のフォルダで呼んだ、entered-worktree が写せないファイルがあった)。
# 前提: bash・perl(JSON::PP)・git。jq には依存しない。
# =====================================================================

KP_SESSION_SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=.claude/scripts/parallel/lib.sh
. "$KP_SESSION_SCRIPT_DIR/lib.sh"

_kp_ss_usage() {
    printf '[parallel] session.sh の呼び方の誤り: %s\n' "$*" >&2
    exit 64
}

# Issueの番号を確かめ、先頭の0を除いて出す
_kp_ss_issue_number() {
    case "$1" in
        '' | *[!0-9]*) _kp_ss_usage "Issueの番号 '$1' が数でない" ;;
    esac
    printf '%s\n' "$((10#$1))"
}

# 記録の錠(記録の置き場所の records.lock)を取る。持っている錠は _KP_SS_LOCK に入れる。
# 15秒待っても取れなければ、理由を標準エラーに出して終了コード69で終わる
_kp_ss_lock() { # <記録の置き場所>
    mkdir -p "$1" 2>/dev/null || _kp_die69 "[parallel] 調べられない: 記録の置き場所 $1 を作れない"
    _kp_lock "$1/records.lock" \
        || _kp_die69 "[parallel] 調べられない: 記録の錠 $1/records.lock を15秒待っても取れない(ほかのセッションが記録を読み書きしている)。少し待ってから、もう一度打つ"
    _KP_SS_LOCK="$1/records.lock"
}

# 持っている記録の錠を返す(持っていなければ何もしない)
_kp_ss_unlock() {
    [ -n "${_KP_SS_LOCK:-}" ] || return 0
    rmdir "$_KP_SS_LOCK" 2>/dev/null
    _KP_SS_LOCK=
    return 0
}

# 記録の錠を返してから、理由を標準エラーに出して終了コード69で終わる(_kp_die69 は錠を消さないため)
_kp_ss_die69() {
    _kp_ss_unlock
    _kp_die69 "$@"
}

# 作業フォルダが無くなったセッションの記録(prune が消し終えるまで残す記録)のファイル名を1行ずつ出す。
# これらは作業中に数えない。作業フォルダの一覧を取れないときは、どの記録も無くなったとはみなさない
# (作業中のセッションを見落とさないため)。git のリポジトリの外などで鍵を求められなければ終了コード69
_kp_ss_gone_sessions() { # <記録の置き場所>
    local alive rc file
    alive=$(kp_live_folders)
    rc=$?
    [ "$rc" = 69 ] && return 69
    [ "$rc" = 0 ] || return 0
    for file in "$1"/sessions/*.json; do
        [ -f "$file" ] || continue
        kp_folder_gone "$(kp_json_get "$file" folder)" "$(kp_json_get "$file" folder_key)" "$alive" \
            && printf '%s\n' "${file##*/}"
    done
    return 0
}

# 記録の読み方と、作業中のセッションの見分け(check-start と check-spec の perl が使う共通の処理)。
# perl -MJSON::PP -e "$_KP_SS_PL_ACTIVE" -e '<本体>' の形で、本体の前に置く。
# 本体は、our の $KP_IC(core.ignorecase の値)・$KP_ME_ID(norm したいまの作業フォルダ)・
# $KP_ME_KEY(いまの作業フォルダの鍵)を決めてから使う。
#   load_sessions(<記録の置き場所>, <作業フォルダが無くなったセッションの記録のファイル名(改行区切り)>)
#       sessions/ の記録のうち、作業フォルダが無くなったものを除いたもの
#   active_index(<issues/ の記録>...)
#       session_id と folder から、そのセッションが着手しているIssueの番号を引く表(updated_at の新しいものが勝つ)
#   is_active(<セッションの記録>, <表>)  作業中のセッションか(issues/ に同じ session_id か同じ folder の記録がある)
#   issue_of(<セッションの記録>, <表>)   着手しているIssueの番号(session_id で引き、無ければ folder で引く。無ければ undef)
#   in_folder(<セッションの記録>, <norm した作業フォルダ>)
#       その作業フォルダの記録か(いまの作業フォルダは鍵でも比べる。kp_session_id と同じ規則)
# shellcheck disable=SC2016 # perl のコードなので、$ を展開しない
_KP_SS_PL_ACTIVE='
    use strict; use warnings;
    our ($KP_IC, $KP_ME_ID, $KP_ME_KEY) = ("", "", "");
    my $kp_json = JSON::PP->new->utf8;

    sub norm { my $p = $_[0] // ""; $p =~ tr/A-Z/a-z/ if $KP_IC eq "true"; $p }
    sub str { my $v = $_[0]; defined $v && !ref $v ? $v : "" }
    sub load {
        open my $fh, "<:raw", $_[0] or return undef;
        local $/; my $text = <$fh>; close $fh;
        my $d = eval { $kp_json->decode($text) };
        return ref $d eq "HASH" ? $d : undef;
    }
    sub load_dir {
        my ($dir, $skip) = @_;
        opendir my $dh, $dir or return ();
        my @out;
        for my $name (sort readdir $dh) {
            next unless $name =~ /\.json\z/;
            next if $skip && $skip->{$name};
            my $d = load("$dir/$name") or next;
            push @out, $d;
        }
        return @out;
    }
    sub load_sessions {
        my ($state, $gone_list) = @_;
        my %gone = map { ($_ => 1) } grep { length } split /\n/, $gone_list // "";
        return load_dir("$state/sessions", \%gone);
    }
    sub active_index {
        my (%by_sid, %by_folder);
        for my $d (sort { (str($a->{updated_at}) || 0) <=> (str($b->{updated_at}) || 0) } @_) {
            my $s = str($d->{session_id});
            my $f = norm(str($d->{folder}));
            $by_sid{$s} = $d->{issue} if length $s;
            $by_folder{$f} = $d->{issue} if length $f;
        }
        return { sid => \%by_sid, folder => \%by_folder };
    }
    sub is_active {
        my ($s, $ix) = @_;
        my $id = str($s->{session_id});
        my $f = norm(str($s->{folder}));
        return (length $id && exists $ix->{sid}{$id}) || (length $f && exists $ix->{folder}{$f});
    }
    sub issue_of {
        my ($s, $ix) = @_;
        my $id = str($s->{session_id});
        return $ix->{sid}{$id} if length $id && exists $ix->{sid}{$id};
        return $ix->{folder}{ norm(str($s->{folder})) };
    }
    sub in_folder {
        my ($s, $fid) = @_;
        return 1 if norm(str($s->{folder})) eq $fid;
        return $fid eq $KP_ME_ID && str($s->{folder_key}) eq $KP_ME_KEY;
    }
    # started_at の古い順(同じなら session_id の順)
    sub by_start { (str($a->{started_at}) || 0) <=> (str($b->{started_at}) || 0) or str($a->{session_id}) cmp str($b->{session_id}) }
'

# 開かれている作業フォルダ(フォルダがあるもの)の最上位を1行ずつ出す
_kp_ss_worktree_paths() {
    local line path
    git worktree list --porcelain 2>/dev/null | while IFS= read -r line; do
        case "$line" in
            'worktree '*)
                path=${line#worktree }
                [ -d "$path" ] && printf '%s\n' "$path"
                ;;
        esac
    done
}

# 作業フォルダのパスの鍵(lib.sh の kp_folder_key と同じ求め方)
_kp_ss_key_of() {
    local hash
    hash=$(_kp_norm_path "$1" | git hash-object --stdin) || return 1
    printf '%s\n' "${hash:0:12}"
}

# エラーの文を1行にする(空の行を除く)
_kp_ss_one_line() {
    local s
    s=$(printf '%s\n' "$1" | grep -v '^[[:space:]]*$' | tr '\n' ' ')
    printf '%s' "${s% }"
}

# 消せなかったボリュームと DB の名前を標準エラーに出し、次の片付けがもう一度消しにいくことを添える
_kp_ss_report_left() { # <ボリュームの名前(先頭に空白)> <DB の名前(先頭に空白)>
    local what=""
    [ -n "$1" ] && what="ボリューム$1"
    [ -n "$2" ] && what+="${what:+、}DB$2"
    printf '[parallel] 消せなかった名前: %s。その作業フォルダの記録を残したので、次の片付け(/start のときの check-start か、session.sh prune)が自動でもう一度消しにいく\n' \
        "$what" >&2
}

# 鍵のラベル(keirekipro.folder=<鍵>)のコンテナを docker rm -f で消す。
# 消せなければ、理由を標準出力に出して終了コード1。
_kp_ss_remove_folder_containers() { # <鍵>
    local out
    local -a ids=()
    out=$(docker ps -aq --filter "label=keirekipro.folder=$1" 2>&1) || {
        printf '%s' "$out"
        return 1
    }
    # コンテナの ID か名前の形の行だけを使う(注意の文などを混ぜない)
    mapfile -t ids < <(printf '%s\n' "$out" | tr -d '\r' | grep -E '^[[:alnum:]_.-]+$')
    [ "${#ids[@]}" -gt 0 ] || return 0
    out=$(docker rm -f "${ids[@]}" 2>&1) || {
        printf '%s' "$out"
        return 1
    }
}

# 鍵の作業フォルダが持つ枠を、種類によらず取り戻す。
# lib.sh の取り戻しと同じ錠を使い、名前を変えてから持ち主を確かめる(確かめている間に取り直された枠を消さないため)。
_kp_ss_reclaim_key_slots() { # <記録の置き場所> <鍵>
    local state="$1" key="$2" k dir trash lock
    [ -d "$state/slots" ] || return 0
    lock="$state/slots/.reclaim.lock"
    _kp_lock "$lock" || return 1
    for k in $(_kp_slot_numbers "$state"); do
        dir="$state/slots/$k"
        [ "$(kp_json_get "$dir/owner.json" folder_key 2>/dev/null)" = "$key" ] || continue
        trash="$state/slots/.reclaim-$k-$$"
        mv "$dir" "$trash" 2>/dev/null || continue
        if [ "$(kp_json_get "$trash/owner.json" folder_key 2>/dev/null)" != "$key" ]; then
            mv -T "$trash" "$dir" 2>/dev/null
            continue
        fi
        rm -rf "$trash"
        printf '[parallel] 片付け: 作業フォルダが無くなった枠 %s を取り戻した\n' "$k"
    done
    rmdir "$lock" 2>/dev/null
    return 0
}

# 作業フォルダが無くなった鍵ごとに、ラベルのコンテナを消して枠を取り戻し、ボリュームと DB を消す。
# 消し終えた鍵を _KP_SS_DONE(鍵を改行で挟んで並べた一覧)に入れる。
# ボリュームは、docker volume rm が成功したときと、ボリュームが無かったときに消し終えたとみなす。
# DB は、db の中にその DB が無かったときと、DROP DATABASE が成功したときに消し終えたとみなす。
# Docker につながらないときと db が動いていないときは、消し終えていないとみなす。
# 標準出力の「消した」には実際に消せたものだけを書き、消せなかった名前と理由は標準エラーに出す。
_kp_ss_remove_folder_data() { # <記録の置き場所> <鍵>...
    local state="$1"
    shift
    local nl=$'\n' key name db out ok db_up=0 removed="" left_vols="" left_dbs=""
    _KP_SS_DONE=$nl
    [ $# -gt 0 ] || return 0
    if ! out=$(docker version --format '{{.Server.Version}}' 2>&1); then
        for key in "$@"; do
            left_vols+=" kp-nm-$key"
            left_dbs+=" kp_$key"
        done
        printf '[parallel] Docker につながらないので、作業フォルダごとのコンテナとボリュームと DB を消していない(鍵 %s): %s\n' \
            "$*" "$(_kp_ss_one_line "$out")" >&2
        _kp_ss_report_left "$left_vols" "$left_dbs"
        return 0
    fi
    out=$(docker compose -p keirekipro ps --status running -q db 2>/dev/null) && [ -n "$out" ] && db_up=1
    [ "$db_up" = 1 ] || printf '[parallel] db が動いていないので、DB を消していない\n' >&2
    for key in "$@"; do
        ok=1
        # 先にコンテナを消す(ボリュームを使っているコンテナが残っていると消せないため)
        if out=$(_kp_ss_remove_folder_containers "$key"); then
            _kp_ss_reclaim_key_slots "$state" "$key"
        else
            printf '[parallel] 作業フォルダ(鍵 %s)のコンテナを消せないので、その鍵の枠を取り戻していない: %s\n' \
                "$key" "$(_kp_ss_one_line "$out")" >&2
        fi
        name="kp-nm-$key"
        if out=$(docker volume rm "$name" 2>&1); then
            removed+=" $name"
        else
            case "$out" in
                *[Nn]o\ such\ volume*) ;;
                *)
                    printf '[parallel] ボリューム %s を消せない: %s\n' "$name" "$(_kp_ss_one_line "$out")" >&2
                    left_vols+=" $name"
                    ok=0
                    ;;
            esac
        fi
        db="kp_$key"
        if [ "$db_up" != 1 ]; then
            left_dbs+=" $db"
            ok=0
        elif ! out=$(docker compose -p keirekipro exec -T db psql -U postgres -tAc \
            "SELECT 1 FROM pg_database WHERE datname='$db'" 2>&1); then
            printf '[parallel] DB %s があるかを確かめられない: %s\n' "$db" "$(_kp_ss_one_line "$out")" >&2
            left_dbs+=" $db"
            ok=0
        elif [ "$(_kp_ss_one_line "$out")" = 1 ]; then
            if out=$(docker compose -p keirekipro exec -T db psql -U postgres -c "DROP DATABASE IF EXISTS $db" 2>&1); then
                removed+=" $db"
            else
                printf '[parallel] DB %s を消せない: %s\n' "$db" "$(_kp_ss_one_line "$out")" >&2
                left_dbs+=" $db"
                ok=0
            fi
        fi
        [ "$ok" = 1 ] && _KP_SS_DONE+="$key$nl"
    done
    if [ -n "$removed" ]; then
        printf '[parallel] 片付け: 作業フォルダごとのボリュームと DB を消した:%s\n' "$removed"
    fi
    if [ -n "$left_vols$left_dbs" ]; then
        _kp_ss_report_left "$left_vols" "$left_dbs"
    fi
    return 0
}

# 作業フォルダが無くなった1つの記録を片付ける
#   S: セッションの記録を消す
#   I: Issueの記録は、branch がローカルかリモートに残っていれば folder と session_id を空にして残し、
#      どこにも無ければ消す。調べている間に別のセッションが書き直した記録(folder が変わったもの)は変えない
_kp_ss_tidy_record() { # <S|I> <ファイル> <folder> <branch> <session_id>
    local cur
    case "$1" in
        S)
            rm -f "$2" && printf '[parallel] 片付け: セッションの記録 %s を消した\n' "${2##*/}"
            ;;
        I)
            cur=$(kp_json_get "$2" folder) || return 0
            [ "$cur" = "$3" ] || return 0
            if [ -n "$4" ] && { git show-ref --verify --quiet "refs/heads/$4" \
                || git show-ref --verify --quiet "refs/remotes/origin/$4"; }; then
                [ -n "$3$5" ] || return 0
                kp_json_write "$2" folder= session_id= \
                    || _kp_die69 "[parallel] Issueの記録 $2 を書けない"
                printf '[parallel] 片付け: Issueの記録 %s の作業フォルダを空にした(ブランチが残っている)\n' "${2##*/}"
            else
                rm -f "$2" && printf '[parallel] 片付け: Issueの記録 %s を消した\n' "${2##*/}"
            fi
            ;;
    esac
    return 0
}

# spec の予約 specs/<feature>.json のうち、updated_at から600秒たったものと、updated_at が負でない整数でないもの
# (欄が無いもの、読めない JSON も含む壊れた記録)を消し、消したことを標準出力に出す。
# 負でない整数の決まりは check-spec と同じ(check-spec は600秒たっていない予約だけを数える)。
# check-spec が予約を書き直すのと重ならないよう、記録の錠の中で読んで消す。15秒待っても錠を取れなければ、
# 消さずに理由を標準エラーに出す(次の片付けがもう一度消しにいく)
_kp_ss_prune_spec_reservations() { # <記録の置き場所>
    local state="$1"
    [ -d "$state/specs" ] || return 0
    if ! _kp_lock "$state/records.lock"; then
        printf '[parallel] 片付けを飛ばした: spec の予約(記録の錠 %s を15秒待っても取れない。次の片付けがもう一度消しにいく)\n' \
            "$state/records.lock" >&2
        return 0
    fi
    _KP_SS_LOCK="$state/records.lock"
    perl -MJSON::PP -e '
        use strict; use warnings;
        my ($dir) = @ARGV;
        my $json = JSON::PP->new->utf8;
        opendir my $dh, $dir or exit 0;
        for my $name (sort grep { /\.json\z/ && -f "$dir/$_" } readdir $dh) {
            my $file = "$dir/$name";
            my $at;
            if (open my $fh, "<:raw", $file) {
                local $/; my $text = <$fh>; close $fh;
                my $d = eval { $json->decode($text) };
                $at = $d->{updated_at} if ref $d eq "HASH";
            }
            next if defined $at && !ref $at && $at =~ /\A[0-9]+\z/ && time() - $at < 600;
            if (unlink $file) {
                print "[parallel] 片付け: spec の予約 $name を消した\n";
            } else {
                print STDERR "[parallel] 消せなかった名前: spec の予約 $name($!)。次の片付けがもう一度消しにいく\n";
            }
        }
    ' -- "$state/specs"
    _kp_ss_unlock
    return 0
}

# 作業フォルダが無くなった記録と、古くなった spec の予約と、残った枠と、作業フォルダごとのボリュームと DB を片付ける。
# 片付けたことを標準出力に出す(check-start から呼ぶときは捨てる)。
kp_session_prune() {
    [ $# -eq 0 ] || _kp_ss_usage "prune は引数を取らない"
    local nl=$'\n' sep=$'\x1f'
    # gone_keys は、鍵を改行で挟んで並べた一覧(連想配列を使わない)
    local state alive rc records kind file f b sid key entry gone_keys="$nl"
    local -a gone=() pending=()
    state=$(kp_state_dir) || exit $?

    # ディレクトリが消えた worktree を git の記録から外す(そのブランチを開けるようにする)
    git worktree prune 2>/dev/null

    # 古くなった spec の予約と壊れた spec の予約を消す(作業フォルダの一覧によらない)
    _kp_ss_prune_spec_reservations "$state"

    # 残っている作業フォルダと鍵。一覧を取れなかったとき(いまの作業フォルダが一覧に無いときも)は、
    # 残っている作業フォルダの記録まで消さないよう、何もせずに終わる
    alive=$(kp_live_folders)
    rc=$?
    case "$rc" in
        0) ;;
        69) exit 69 ;;
        *)
            printf '[parallel] 片付けを飛ばした: 作業フォルダの一覧(git worktree list)を取れない\n' >&2
            return 0
            ;;
    esac

    # 記録を1行ずつ出す(perl は記録を読むだけ。欄は \x1f で区切る)
    #   S <ファイル> <folder> <folder_key>
    #   I <ファイル> <folder> <branch> <session_id>
    records=$(perl -MJSON::PP -e '
        use strict; use warnings;
        my ($state) = @ARGV;
        my $json = JSON::PP->new->utf8;
        sub str { my $v = $_[0]; defined $v && !ref $v ? $v : "" }
        sub load {
            open my $fh, "<:raw", $_[0] or return undef;
            local $/; my $text = <$fh>; close $fh;
            my $d = eval { $json->decode($text) };
            return ref $d eq "HASH" ? $d : undef;
        }
        sub out { my $line = join("\x1f", @_) . "\n"; utf8::encode($line) if utf8::is_utf8($line); print $line }
        sub files {
            my $dir = shift;
            opendir my $dh, $dir or return ();
            return map { "$dir/$_" } sort grep { /\.json\z/ } readdir $dh;
        }
        for my $file (files("$state/sessions")) {
            my $d = load($file) or next;
            out("S", $file, str($d->{folder}), str($d->{folder_key}));
        }
        for my $file (files("$state/issues")) {
            my $d = load($file) or next;
            out("I", $file, str($d->{folder}), str($d->{branch}), str($d->{session_id}));
        }
    ' -- "$state") || _kp_die69 "[parallel] 記録を読めない: $state"

    # 作業フォルダが無くなった記録と、その鍵を集める。Issueの記録の handed_over_from からは鍵を求めない
    while IFS="$sep" read -r -u 3 kind file f b sid; do
        case "$kind" in
            S)
                # b はセッションの記録の folder_key
                kp_folder_gone "$f" "$b" "$alive" || continue
                key=$b
                [ -n "$key" ] || key=$(_kp_ss_key_of "$f") || continue
                ;;
            I)
                if [ -z "$f" ]; then
                    # folder が空のIssueの記録は鍵が無いので、鍵の片付けを待たずに扱う
                    _kp_ss_tidy_record I "$file" "" "$b" "$sid"
                    continue
                fi
                kp_folder_gone "$f" "" "$alive" || continue
                key=$(_kp_ss_key_of "$f") || continue
                ;;
            *) continue ;;
        esac
        # 鍵の形(16進の12文字)でない記録は、消すボリュームと DB の名前が無いので、そのまま片付ける
        if ! [[ "$key" =~ ^[0-9a-f]{12}$ ]]; then
            _kp_ss_tidy_record "$kind" "$file" "$f" "$b" "$sid"
            continue
        fi
        case "$gone_keys" in
            *"$nl$key$nl"*) ;;
            *)
                gone_keys+="$key$nl"
                gone+=("$key")
                ;;
        esac
        pending+=("$key$sep$kind$sep$file$sep$f$sep$b$sep$sid")
    done 3<<<"$records"

    # 枠は lib.sh の取り戻しの条件で取り戻す
    kp_slot_reclaim || true

    # 鍵ごとにコンテナを消して枠を取り戻し、ボリュームと DB を消す
    _kp_ss_remove_folder_data "$state" "${gone[@]}"

    # ボリュームと DB を消し終えた鍵の作業フォルダについてだけ、記録を片付ける。
    # 消し終えていない鍵の記録は書き換えずに残す(次の prune がもう一度消しにいく)
    for entry in "${pending[@]}"; do
        IFS="$sep" read -r key kind file f b sid <<<"$entry"
        case "$_KP_SS_DONE" in
            *"$nl$key$nl"*) _kp_ss_tidy_record "$kind" "$file" "$f" "$b" "$sid" ;;
        esac
    done
    return 0
}

# Issueの記録のブランチから作った PR がマージ済みなら、そのブランチの名前を出す。
# 記録やブランチが無いとき、gh が無いとき、問い合わせに失敗したとき、マージ済みの PR が無いときは何も出さない
_kp_ss_merged_branch() { # <Issueの記録>
    local branch count
    [ -f "$1" ] || return 0
    branch=$(kp_json_get "$1" branch 2>/dev/null) || return 0
    [ -n "$branch" ] || return 0
    command -v gh >/dev/null 2>&1 || return 0
    count=$(gh pr list --head "$branch" --state merged --limit 1 --json number --jq length 2>/dev/null) || return 0
    case "$count" in
        '' | *[!0-9]* | 0) return 0 ;;
    esac
    printf '%s' "$branch"
}

kp_session_check_start() {
    local n="" session="" state sid limit me key ic merged gone_sessions out mode f now
    while [ $# -gt 0 ]; do
        case "$1" in
            --session)
                [ $# -ge 2 ] || _kp_ss_usage "--session の値が無い"
                session=$2
                shift 2
                ;;
            -*) _kp_ss_usage "知らないオプション $1" ;;
            *)
                [ -z "$n" ] || _kp_ss_usage "引数が多い: $1"
                n=$(_kp_ss_issue_number "$1") || exit $?
                shift
                ;;
        esac
    done
    [ -n "$n" ] || _kp_ss_usage "check-start <N> [--session <ID>]"

    kp_session_prune >/dev/null || exit $?
    state=$(kp_state_dir) || exit $?
    sid=$(kp_session_id "${session:-${KP_SESSION_ID:-}}") || exit $?
    limit=$(kp_slots) || exit $?
    me=$(kp_folder) || exit $?
    key=$(kp_folder_key) || exit $?
    ic=$(git config --get core.ignorecase 2>/dev/null)
    merged=$(_kp_ss_merged_branch "$state/issues/$n.json")

    # ここから予約を書き終えるまで、記録の錠の中で調べる
    _kp_ss_lock "$state"

    # 作業フォルダが無くなったセッションの記録(prune が消し終えるまで残す記録)は作業中に数えない
    gone_sessions=$(_kp_ss_gone_sessions "$state") \
        || _kp_ss_die69 "[parallel] 調べられない: 作業フォルダの一覧から、無くなったセッションの記録を見分けられない"

    out=$(perl -MJSON::PP -e "$_KP_SS_PL_ACTIVE" -e '
        use strict; use warnings;
        my ($state, $n, $sid, $limit, $me, $me_key, $ic, $gone_list, $merged) = @ARGV;
        utf8::decode($_) for ($state, $sid, $me, $merged);
        ($KP_IC, $KP_ME_KEY) = ($ic, $me_key);
        $KP_ME_ID = norm($me);

        # git を呼んで標準出力を返す(標準エラーは捨てる)。失敗したら undef
        sub git_out {
            my @args = @_;
            my $pid = open(my $fh, "-|");
            return undef unless defined $pid;
            if (!$pid) {
                open STDERR, ">", "/dev/null";
                exec "git", @args;
                exit 127;
            }
            local $/; my $out = <$fh>;
            close $fh;
            return undef if $?;
            return $out // "";
        }
        sub issue_matches {
            my ($v) = @_;
            return 0 unless defined $v && !ref $v;
            (my $s = $v) =~ s/\A#//;
            return $s =~ /\A0*([0-9]+)\z/ && $1 == $n;
        }

        my $me_id = $KP_ME_ID;

        # 開かれている作業フォルダ(フォルダがあるもの)と、そこで開かれているブランチ
        my @worktrees;
        my $list = git_out("worktree", "list", "--porcelain") // "";
        utf8::decode($list);
        my $cur;
        for my $line (split /\n/, $list) {
            if ($line =~ /\Aworktree (.+)\z/) {
                $cur = { path => $1, branch => undef };
                push @worktrees, $cur;
            } elsif ($cur && $line =~ m{\Abranch refs/heads/(.+)\z}) {
                $cur->{branch} = $1;
            } elsif ($cur && $line eq "bare") {
                $cur->{bare} = 1;
            }
        }
        @worktrees = grep { !$_->{bare} && -d $_->{path} } @worktrees;

        my @sessions = load_sessions($state, $gone_list);
        my $iss = load("$state/issues/$n.json");

        # 作業中のセッション: issues/ に同じ session_id か同じ folder の記録があるもの
        my $ix = active_index(load_dir("$state/issues"));
        # 返答している途中か(記録の responding が真。欄が無い記録は返答していないとみなす)
        sub responding { my $v = $_[0]->{responding}; JSON::PP::is_bool($v) && $v }
        sub brief { my $s = shift; +{ map { $_ => $s->{$_} } qw(session_id started_at last_seen) } }

        # folder_conflict(作業中のセッションだけ。要件3.6・5.1)
        my @conflict = map { brief($_) }
            sort by_start grep { in_folder($_, $me_id) && str($_->{session_id}) ne $sid
                && is_active($_, $ix) } @sessions;

        # leftovers
        my %handed = map { (norm(str($_)) => 1) } (ref $iss && ref $iss->{handed_over_from} eq "ARRAY" ? @{ $iss->{handed_over_from} } : ());
        my $iss_branch = $iss ? str($iss->{branch}) : "";
        # PR がマージ済みのブランチは使い終えたものとして扱い、ブランチの作りかけと着手の記録に数えない
        my $done = length $iss_branch && length $merged && $iss_branch eq $merged;
        $iss_branch = "" if $done;
        my $own = $iss && length $sid && norm(str($iss->{folder})) eq $me_id && str($iss->{session_id}) eq $sid;
        # started: ほかの作業中のセッションの着手の記録(予約か claim)。記録の session_id が空でなく自分と違い、
        # sessions/<session_id>.json があって作業フォルダが無くなっていないもの(記録の folder と handed_over_from は下で比べる)
        my ($started_fid, $started_s);
        if ($iss && !$done) {
            my $isid = str($iss->{session_id});
            my %gone = map { ($_ => 1) } grep { length } split /\n/, $gone_list;
            if (length $isid && $isid ne $sid && $isid !~ m{[/\\]} && !$gone{"$isid.json"}) {
                $started_s = load("$state/sessions/$isid.json");
                $started_fid = norm(str($iss->{folder})) if $started_s;
            }
        }
        my @leftovers;
        for my $w (@worktrees) {
            my $fid = norm($w->{path});
            next if $handed{$fid};
            next if $own && $fid eq $me_id;
            my (%kind);
            $kind{started} = 1 if defined $started_fid && length $started_fid && $fid eq $started_fid;
            my @names;
            if (opendir my $sd, "$w->{path}/.kiro/specs") {
                @names = sort grep { !/\A\.\.?\z/ && -d "$w->{path}/.kiro/specs/$_" } readdir $sd;
                closedir $sd;
            }
            for my $name (@names) {
                my $d = load("$w->{path}/.kiro/specs/$name/spec.json") or next;
                my $hit = issue_matches($d->{issue});
                if (!$hit && ref $d->{additional_issues} eq "ARRAY") {
                    $hit = grep { issue_matches($_) } @{ $d->{additional_issues} };
                }
                next unless $hit;
                my $st = git_out("-C", $w->{path}, "status", "--porcelain", "--", ".kiro/specs/$name");
                $kind{spec} = 1 if defined $st && length $st;
            }
            if (length $iss_branch && defined $w->{branch} && $w->{branch} eq $iss_branch) {
                $kind{branch} = 1;
                my $st = git_out("-C", $w->{path}, "status", "--porcelain");
                $kind{changes} = 1 if defined $st && length $st;
            }
            next unless %kind;
            my ($active) = $kind{started} ? ($started_s) : sort by_start
                grep { in_folder($_, $fid) && str($_->{session_id}) ne $sid && is_active($_, $ix) } @sessions;
            push @leftovers, {
                folder => $w->{path},
                is_self => ($fid eq $me_id ? JSON::PP::true : JSON::PP::false),
                kinds => [ grep { $kind{$_} } qw(started spec changes branch) ],
                branch => $w->{branch},
                active_session => ($active ? brief($active) : undef),
            };
        }

        # branch_only
        my @branch_only;
        if (length $iss_branch && !grep { defined $_->{branch} && $_->{branch} eq $iss_branch } @worktrees) {
            if (defined git_out("show-ref", "--verify", "--quiet", "refs/heads/$iss_branch")) {
                push @branch_only, { branch => $iss_branch, where => "local" };
            } elsif (defined git_out("show-ref", "--verify", "--quiet", "refs/remotes/origin/$iss_branch")) {
                push @branch_only, { branch => $iss_branch, where => "remote" };
            }
        }

        # capacity(作業中のセッションのうち、返答している途中のものだけ)
        my @active;
        for my $s (sort by_start grep { str($_->{session_id}) ne $sid && is_active($_, $ix) && responding($_) } @sessions) {
            push @active, { issue => issue_of($s, $ix), folder => $s->{folder}, last_seen => $s->{last_seen} };
        }

        # 着手の予約の書き方(1行目に出す): none(書かない)、new(作る)、touch(updated_at だけ)、rewrite(書き直す)
        my $mode = "none";
        if (!@conflict && !@leftovers && !@branch_only) {
            if (!$iss) { $mode = "new" }
            elsif (norm(str($iss->{folder})) eq $me_id && str($iss->{session_id}) eq $sid) { $mode = "touch" }
            else { $mode = "rewrite" }
        }
        print "$mode\n";
        print JSON::PP->new->utf8->canonical->encode({
            folder_conflict => \@conflict,
            leftovers => \@leftovers,
            branch_only => \@branch_only,
            capacity => { limit => $limit + 0, active => \@active },
        }), "\n";
    ' -- "$state" "$n" "$sid" "$limit" "$me" "$key" "$ic" "$gone_sessions" "$merged") \
        || _kp_ss_die69 "[parallel] 調べられない: Issue #$n の記録と作業フォルダを読めない"
    mode=${out%%$'\n'*}
    out=${out#*$'\n'}

    # 何も見つからなければ、錠の中で着手の予約を書く
    f="$state/issues/$n.json"
    now=$(date +%s)
    case "$mode" in
        new)
            mkdir -p "$state/issues" 2>/dev/null \
                && kp_json_write "$f" issue:="$n" folder="$me" branch="" session_id="$sid" \
                    updated_at:="$now" 'handed_over_from:=[]'
            ;;
        touch) kp_json_write "$f" updated_at:="$now" ;;
        rewrite) kp_json_write "$f" folder="$me" branch="" session_id="$sid" updated_at:="$now" ;;
        none) true ;;
        *) false ;;
    esac || _kp_ss_die69 "[parallel] 調べられない: Issue #$n の着手の予約を $f に書けない"

    # 錠を返してから JSON を出す
    _kp_ss_unlock
    printf '%s\n' "$out"
}

kp_session_claim() {
    local n="" branch="" session="" have_branch=0 state folder sid f now rec_folder rec_sid
    while [ $# -gt 0 ]; do
        case "$1" in
            --branch)
                [ $# -ge 2 ] || _kp_ss_usage "--branch の値が無い"
                branch=$2
                have_branch=1
                shift 2
                ;;
            --session)
                [ $# -ge 2 ] || _kp_ss_usage "--session の値が無い"
                session=$2
                shift 2
                ;;
            -*) _kp_ss_usage "知らないオプション $1" ;;
            *)
                [ -z "$n" ] || _kp_ss_usage "引数が多い: $1"
                n=$(_kp_ss_issue_number "$1") || exit $?
                shift
                ;;
        esac
    done
    [ -n "$n" ] && [ "$have_branch" = 1 ] && [ -n "$branch" ] \
        || _kp_ss_usage "claim <N> --branch <ブランチ> [--session <ID>]"

    state=$(kp_state_dir) || exit $?
    folder=$(kp_folder) || exit $?
    sid=$(kp_session_id "${session:-${KP_SESSION_ID:-}}") || exit $?
    f="$state/issues/$n.json"

    # 記録を読んでから書き終えるまで、記録の錠の中で行う
    _kp_ss_lock "$state"
    mkdir -p "$state/issues" 2>/dev/null || _kp_ss_die69 "記録の置き場所 $state/issues を作れない"
    if [ -f "$f" ]; then
        # ほかのセッションの記録(folder が空でなくいまの作業フォルダと違う、または session_id が空でなく
        # このセッションのIDも空でなく2つが違う)なら、書き直さずに断る
        rec_folder=$(kp_json_get "$f" folder) || _kp_ss_die69 "Issueの記録 $f を読めない"
        rec_sid=$(kp_json_get "$f" session_id) || _kp_ss_die69 "Issueの記録 $f を読めない"
        if { [ -n "$rec_folder" ] && [ "$(_kp_norm_path "$rec_folder")" != "$(_kp_norm_path "$folder")" ]; } \
            || { [ -n "$rec_sid" ] && [ -n "$sid" ] && [ "$rec_sid" != "$sid" ]; }; then
            _kp_ss_unlock
            printf '[parallel] 着手できない: Issue #%s は、別のセッション(作業フォルダ %s、セッション %s)が着手したものとして記録されている。\n' \
                "$n" "$rec_folder" "$rec_sid" >&2
            exit 1
        fi
    fi
    now=$(date +%s)
    if [ -f "$f" ]; then
        kp_json_write "$f" folder="$folder" branch="$branch" session_id="$sid" updated_at:="$now" \
            || _kp_ss_die69 "Issueの記録 $f を書けない"
    else
        kp_json_write "$f" issue:="$n" folder="$folder" branch="$branch" session_id="$sid" \
            updated_at:="$now" 'handed_over_from:=[]' \
            || _kp_ss_die69 "Issueの記録 $f を書けない"
    fi
    _kp_ss_unlock
}

kp_session_end() {
    local id="${1:-}" state
    [ $# -eq 1 ] && [ -n "$id" ] || _kp_ss_usage "end <session_id>"
    case "$id" in
        . | .. | */* | *\\*) _kp_ss_usage "セッションのID '$id' にパスの区切りが含まれる" ;;
    esac
    state=$(kp_state_dir) || exit $?
    rm -f "$state/sessions/$id.json" || _kp_die69 "セッションの記録 $state/sessions/$id.json を消せない"
}

# 作業フォルダに、git の管理下の変更か、無視されていない git の管理外のファイルがあれば真
# (git status を打てないときも、きれいとはみなさない)
_kp_ss_dirty() { # <作業フォルダ>
    local out
    out=$(git -C "$1" status --porcelain --untracked-files=normal 2>/dev/null) || return 0
    [ -n "$out" ]
}

# いまの作業フォルダのブランチ(detached なら空)
_kp_ss_branch() { # <作業フォルダ>
    git -C "$1" symbolic-ref -q --short HEAD 2>/dev/null
}

# 引き継いだあとの handed_over_from を JSON で出す。
# いまの作業フォルダを除き、前の作業フォルダ(空でなければ)を足す。比べるときは core.ignorecase に従う
_kp_ss_handed_json() { # <Issueの記録> <いまの作業フォルダ> <前の作業フォルダ>
    perl -MJSON::PP -e '
        use strict; use warnings;
        my ($file, $me, $prev, $ic) = @ARGV;
        utf8::decode($_) for ($me, $prev);
        sub norm { my $p = $_[0] // ""; $p =~ tr/A-Z/a-z/ if $ic eq "true"; $p }
        my @old;
        if (open my $fh, "<:raw", $file) {
            local $/; my $text = <$fh>; close $fh;
            my $d = eval { JSON::PP->new->utf8->decode($text) };
            @old = grep { defined $_ && !ref $_ && length $_ } @{ $d->{handed_over_from} }
                if ref $d eq "HASH" && ref $d->{handed_over_from} eq "ARRAY";
        }
        my @out = grep { norm($_) ne norm($me) } @old;
        push @out, $prev if length $prev && norm($prev) ne norm($me) && !grep { norm($_) eq norm($prev) } @out;
        print JSON::PP->new->utf8->encode(\@out);
    ' -- "$1" "$2" "$3" "$(git config --get core.ignorecase 2>/dev/null)"
}

# Issueの記録の folder と session_id をいまのものに書き直す(無ければ作る。branch は空)。
# <ブランチ> が空でなければ branch も書き直す。<前の作業フォルダ> が空でなければ handed_over_from に足す。
# 記録を読んでから書き終えるまで、記録の錠の中で行う(記録の持ち主は確かめない)。
# 錠を取れないときと、読み書きできないときは、錠を返してから終了コード69で終わる
_kp_ss_write_takeover() { # <Issueの記録> <N> <いまの作業フォルダ> <セッションのID> <ブランチ> <前の作業フォルダ>
    local f="$1" n="$2" me="$3" sid="$4" branch="$5" prev="$6" handed now
    # Issueの記録は <記録の置き場所>/issues/<N>.json
    _kp_ss_lock "${f%/issues/*}"
    handed=$(_kp_ss_handed_json "$f" "$me" "$prev") || _kp_ss_die69 "[parallel] Issueの記録 $f を読めない"
    now=$(date +%s)
    if [ -f "$f" ]; then
        if [ -n "$branch" ]; then
            kp_json_write "$f" folder="$me" branch="$branch" session_id="$sid" updated_at:="$now" \
                "handed_over_from:=$handed" || _kp_ss_die69 "[parallel] Issueの記録 $f を書けない"
        else
            kp_json_write "$f" folder="$me" session_id="$sid" updated_at:="$now" \
                "handed_over_from:=$handed" || _kp_ss_die69 "[parallel] Issueの記録 $f を書けない"
        fi
    else
        mkdir -p "${f%/*}" 2>/dev/null || _kp_ss_die69 "[parallel] 記録の置き場所 ${f%/*} を作れない"
        kp_json_write "$f" issue:="$n" folder="$me" branch="$branch" session_id="$sid" updated_at:="$now" \
            "handed_over_from:=$handed" || _kp_ss_die69 "[parallel] Issueの記録 $f を書けない"
    fi
    _kp_ss_unlock
}

# 引き継ぎの結果を標準出力に出す
_kp_ss_takeover_report() { # <1行目> <一覧の見出し> <一覧(1行に1つ)>
    local cur line
    printf '[parallel] %s\n' "$1"
    printf '[parallel] %s:\n' "$2"
    if [ -n "$3" ]; then
        while IFS= read -r line; do
            printf '  %s\n' "$line"
        done <<<"$3"
    else
        printf '  (なし)\n'
    fi
    cur=$(_kp_ss_branch .)
    [ -n "$cur" ] || cur="(ブランチ無し: $(git rev-parse --short HEAD 2>/dev/null))"
    printf '[parallel] いまのブランチ: %s\n' "$cur"
}

# 引き継ぎが失敗したことを出して、終了コード1で終わる
_kp_ss_takeover_fail() {
    printf '[parallel] 引き継げない: %s\n' "$*" >&2
    exit 1
}

# takeover --from <いまの作業フォルダ>: 写しもブランチの手放しもせず、記録だけを書き直す
_kp_ss_takeover_self() { # <N> <Issueの記録> <いまの作業フォルダ> <セッションのID> <Issueの記録のブランチ>
    local n="$1" f="$2" me="$3" sid="$4" b="$5" out list
    if [ -n "$b" ] && [ "$(_kp_ss_branch .)" != "$b" ]; then
        # コミットしていない変更は git がそのまま持ち越す。持ち越せなければ git switch が失敗する
        out=$(git switch -q "$b" 2>&1) \
            || _kp_ss_takeover_fail "ブランチ $b に切り替えられない: $(_kp_ss_one_line "$out")"
    fi
    _kp_ss_write_takeover "$f" "$n" "$me" "$sid" "" ""
    list=$(git status --porcelain --untracked-files=all 2>/dev/null)
    _kp_ss_takeover_report "引き継ぎ: Issue #$n の作りかけを、いまの作業フォルダのまま引き継いだ" \
        "作りかけ(コミットしていない変更)" "$list"
}

# takeover --from <ほかの作業フォルダ>: 前の作業フォルダの作りかけを、いまの作業フォルダに写す
_kp_ss_takeover_other() { # <N> <Issueの記録> <いまの作業フォルダ> <セッションのID> <Issueの記録のブランチ> <前の作業フォルダ>
    local n="$1" f="$2" me="$3" sid="$4" b="$5" prev="$6"
    local prev_head gitdir idx tree snap orig orig_branch prev_branch released=0 patch names out
    # 2. いまの作業フォルダがきれいでなければ、何もしない
    if _kp_ss_dirty .; then
        _kp_ss_takeover_fail "いまの作業フォルダ $me に、コミットしていない変更か git の管理外のファイルがある。片付けてから、もう一度 takeover を打つ"
    fi
    prev_head=$(git -C "$prev" rev-parse --verify -q HEAD) \
        || _kp_ss_takeover_fail "前の作業フォルダ $prev の HEAD を読めない"

    # 3. 一時的な索引で、前の作業フォルダの中身を1つのコミット S にまとめる(前の索引と中身は変えない)
    gitdir=$(git -C "$prev" rev-parse --path-format=absolute --git-dir 2>/dev/null) \
        || _kp_ss_takeover_fail "前の作業フォルダ $prev の git のディレクトリを読めない"
    idx="${gitdir//\\//}/kp-takeover-index.$$"
    rm -f "$idx"
    if out=$(GIT_INDEX_FILE="$idx" git -C "$prev" read-tree "$prev_head" 2>&1 \
        && GIT_INDEX_FILE="$idx" git -C "$prev" add -A 2>&1 \
        && GIT_INDEX_FILE="$idx" git -C "$prev" write-tree 2>&1); then
        tree=$(printf '%s\n' "$out" | tail -n 1)
    else
        rm -f "$idx"
        _kp_ss_takeover_fail "前の作業フォルダ $prev の中身をまとめられない: $(_kp_ss_one_line "$out")"
    fi
    rm -f "$idx"
    # S はどのブランチにも載せない一時的なコミットなので、作者は固定の名前にする
    snap=$(GIT_AUTHOR_NAME=keirekipro-parallel GIT_AUTHOR_EMAIL=keirekipro-parallel@localhost \
        GIT_COMMITTER_NAME=keirekipro-parallel GIT_COMMITTER_EMAIL=keirekipro-parallel@localhost \
        git commit-tree --no-gpg-sign -p "$prev_head" -m "keirekipro-parallel takeover #$n" "$tree" 2>&1) \
        || _kp_ss_takeover_fail "前の作業フォルダ $prev の中身をまとめられない: $(_kp_ss_one_line "$snap")"

    # 4. 前の作業フォルダが Issueのブランチを開いていれば手放させ、いまの作業フォルダで開く。
    #    開いていなければ、前の HEAD がいまの HEAD の先祖であることを確かめる
    orig_branch=$(_kp_ss_branch .)
    orig=$(git rev-parse HEAD)
    prev_branch=$(_kp_ss_branch "$prev")
    if [ -n "$b" ] && [ "$prev_branch" = "$b" ]; then
        out=$(git -C "$prev" switch -q --detach 2>&1) \
            || _kp_ss_takeover_fail "前の作業フォルダ $prev にブランチ $b を手放させられない: $(_kp_ss_one_line "$out")"
        released=1
        if ! out=$(git switch -q "$b" 2>&1); then
            git -C "$prev" switch -q "$b" 2>/dev/null
            _kp_ss_takeover_fail "ブランチ $b に切り替えられない: $(_kp_ss_one_line "$out")"
        fi
    elif ! git merge-base --is-ancestor "$prev_head" HEAD 2>/dev/null; then
        _kp_ss_takeover_fail "前の作業フォルダの土台(${prev} の HEAD ${prev_head})が、いまのブランチ ${orig_branch:-(ブランチ無し)} に含まれていない。何も写していない。" \
            "次の手: いまの作業フォルダのブランチに前の作業フォルダの HEAD(前の土台 ${prev_head})を取り込んでから、もう一度 /start を打つ"
    fi

    # 5. 前の HEAD を土台にした差分で、コミットしていない変更と spec を写す
    names=$(git diff --no-renames --name-only "$prev_head" "$snap" 2>/dev/null)
    if [ -n "$names" ]; then
        patch="$(git rev-parse --path-format=absolute --git-dir)/kp-takeover-patch.$$"
        patch=${patch//\\//}
        if ! out=$( { git diff --no-renames --binary "$prev_head" "$snap" >"$patch" \
            && git apply --3way "$patch"; } 2>&1); then
            rm -f "$patch"
            # いまの作業フォルダは引き継ぎの前にきれいだったので、写したものだけを戻す。
            # git apply --3way は写したファイルを索引に載せるので、git reset --hard が写したファイルを消す
            git reset -q --hard 2>/dev/null
            if [ "$released" = 1 ]; then
                if [ -n "$orig_branch" ]; then
                    git checkout -q -f "$orig_branch" 2>/dev/null
                else
                    git checkout -q -f --detach "$orig" 2>/dev/null
                fi
                git -C "$prev" switch -q "$b" 2>/dev/null
            fi
            _kp_ss_takeover_fail "前の作業フォルダ $prev の作りかけを写せない(いまの作業フォルダを元に戻した): $(_kp_ss_one_line "$out")"
        fi
        rm -f "$patch"
    fi

    # 7. Issueの記録を書き直し、前の作業フォルダを handed_over_from に足す
    if [ "$released" = 1 ]; then
        _kp_ss_write_takeover "$f" "$n" "$me" "$sid" "$b" "$prev"
    else
        _kp_ss_write_takeover "$f" "$n" "$me" "$sid" "" "$prev"
    fi
    # 8. 写したファイルの一覧といまのブランチを出す
    _kp_ss_takeover_report "引き継ぎ: Issue #$n の作りかけを $prev から写した" "写したファイル" "$names"
}

# takeover --branch <ブランチ>: どこでも開かれていないIssueのブランチに切り替える
_kp_ss_takeover_branch() { # <N> <Issueの記録> <いまの作業フォルダ> <セッションのID> <ブランチ>
    local n="$1" f="$2" me="$3" sid="$4" b="$5" out
    if _kp_ss_dirty .; then
        _kp_ss_takeover_fail "いまの作業フォルダ $me に、コミットしていない変更か git の管理外のファイルがある。片付けてから、もう一度 takeover を打つ"
    fi
    if [ "$(_kp_ss_branch .)" != "$b" ]; then
        if git show-ref --verify --quiet "refs/heads/$b"; then
            out=$(git switch -q "$b" 2>&1) \
                || _kp_ss_takeover_fail "ブランチ $b に切り替えられない: $(_kp_ss_one_line "$out")"
        else
            # ローカルに無ければ、リモートから取得する(取得できなくても、リモートのブランチの記録があれば使う)
            if ! out=$(git fetch -q origin "+refs/heads/$b:refs/remotes/origin/$b" 2>&1); then
                git show-ref --verify --quiet "refs/remotes/origin/$b" \
                    || _kp_ss_takeover_fail "ブランチ $b がローカルにも無く、リモートからも取得できない: $(_kp_ss_one_line "$out")"
                printf '[parallel] リモートからブランチ %s を取得できないので、手元にあるリモートのブランチの記録を使う: %s\n' \
                    "$b" "$(_kp_ss_one_line "$out")" >&2
            fi
            out=$(git switch -q -c "$b" --track "origin/$b" 2>&1) \
                || _kp_ss_takeover_fail "リモートのブランチ origin/$b に切り替えられない: $(_kp_ss_one_line "$out")"
        fi
    fi
    _kp_ss_write_takeover "$f" "$n" "$me" "$sid" "$b" ""
    _kp_ss_takeover_report "引き継ぎ: Issue #$n のブランチ $b に切り替えた" "写したファイル" ""
}

kp_session_takeover() {
    local n="" from="" branch="" session="" have_from=0 have_branch=0
    local usage="takeover <N> (--from <作業フォルダ> | --branch <ブランチ>) [--session <ID>]"
    local state me sid f b="" prev common mine
    while [ $# -gt 0 ]; do
        case "$1" in
            --from)
                [ $# -ge 2 ] || _kp_ss_usage "--from の値が無い"
                from=$2
                have_from=1
                shift 2
                ;;
            --branch)
                [ $# -ge 2 ] || _kp_ss_usage "--branch の値が無い"
                branch=$2
                have_branch=1
                shift 2
                ;;
            --session)
                [ $# -ge 2 ] || _kp_ss_usage "--session の値が無い"
                session=$2
                shift 2
                ;;
            -*) _kp_ss_usage "知らないオプション $1" ;;
            *)
                [ -z "$n" ] || _kp_ss_usage "引数が多い: $1"
                n=$(_kp_ss_issue_number "$1") || exit $?
                shift
                ;;
        esac
    done
    [ -n "$n" ] && [ $((have_from + have_branch)) = 1 ] && [ -n "$from$branch" ] || _kp_ss_usage "$usage"

    state=$(kp_state_dir) || exit $?
    me=$(kp_folder) || exit $?
    sid=$(kp_session_id "${session:-${KP_SESSION_ID:-}}") || exit $?
    cd "$me" || _kp_die69 "[parallel] いまの作業フォルダ $me に移れない"
    f="$state/issues/$n.json"
    if [ -f "$f" ]; then
        b=$(kp_json_get "$f" branch) || _kp_die69 "[parallel] Issueの記録 $f を読めない"
    fi

    if [ "$have_branch" = 1 ]; then
        _kp_ss_takeover_branch "$n" "$f" "$me" "$sid" "$branch"
        return 0
    fi

    # --from は、このリポジトリの作業フォルダの最上位に読み替える
    prev=$(git -C "$from" rev-parse --show-toplevel 2>/dev/null) \
        || _kp_ss_usage "--from の '$from' が git の作業フォルダでない"
    prev=${prev//\\//}
    common=$(git -C "$prev" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
    mine=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
    [ "$(_kp_norm_path "${common//\\//}")" = "$(_kp_norm_path "${mine//\\//}")" ] \
        || _kp_ss_usage "--from の '$from' がこのリポジトリの作業フォルダでない"

    if [ "$(_kp_norm_path "$prev")" = "$(_kp_norm_path "$me")" ]; then
        _kp_ss_takeover_self "$n" "$f" "$me" "$sid" "$b"
    else
        _kp_ss_takeover_other "$n" "$f" "$me" "$sid" "$b" "$prev"
    fi
}

# check-spec の一時的な索引のパス(作っている間だけ入れる)。失敗したときに消す
_KP_SS_SPEC_IDX=

# check-spec の一時的な索引を消す(作っていなければ何もしない)
_kp_ss_spec_rm_index() {
    [ -z "$_KP_SS_SPEC_IDX" ] || rm -f "$_KP_SS_SPEC_IDX"
    _KP_SS_SPEC_IDX=
}

# check-spec の調べの git が失敗したときに、一時的な索引を消し、錠を返して終了コード69で終わる
_kp_ss_spec_fail() { # <作業フォルダ> <何が失敗したか> <git の文>
    _kp_ss_spec_rm_index
    _kp_ss_die69 "[parallel] 調べられない: 作業フォルダ $1 で、$2 に失敗した: $(_kp_ss_one_line "$3")"
}

# check-spec の判定(手順4の3と4)。perl -e "$_KP_SS_PL_SPEC_JUDGE" -- <いまの作業フォルダ> <M> <S> <origin/main> <spec のディレクトリ>
# の形で呼ぶ。M から S までに変わった spec のファイルごとに、W の変更が origin/main に中身として入っているかを、
# 変更のかたまりを M の行の位置で比べて判定する。
#   かたまり: M のファイルの行の間の位置で [始まり, 終わり) と、足した行の並び。行を足しただけのかたまりは始まりと終わりが同じ
#   W のかたまりごとに、重なるか接する(始まりと終わりの位置を含む)main のかたまりを集める。集めたものが無い、
#   W が置き換えた M の行のどれかが集めた main のかたまりの範囲に無い、W が足した行が集めた main のかたまりの足した行の中に
#   同じ順で現れない(続いていなくてよい)、のどれかに当たれば、W の変更は入っていない
#   ファイルの中身(M・S・origin/main のどれか)に NUL があるか、git がバイナリとみなしたときは、S と origin/main の
#   blob が同じ(どちらにも無いときを含む)ときだけ入っている。無いファイルは0行の中身として扱う
# 終了コード: 0(どのファイルも入っている。直していない)、1(入っていないファイルがある。直している)、
#   2(git のコマンドが失敗した。標準出力に「何が失敗したか \x1f git の文」)、
#   3(差分のかたまりの本文に前後の行(空白で始まる行)か読めない行がある。標準出力にファイルの名前)、
#   4(perl の処理が止まった。標準出力に理由)
# 差分の作り方のオプションは固定し、GIT_DIFF_OPTS は外す(-U0 より優先され、差分に前後の行が入るため)
# shellcheck disable=SC2016 # perl のコードなので、$ を展開しない
_KP_SS_PL_SPEC_JUDGE='
    use strict; use warnings;
    use File::Temp ();
    use POSIX ();
    my ($top, $m, $s, $mn, $dir) = @ARGV;
    delete $ENV{GIT_DIFF_OPTS};
    $SIG{__DIE__} = sub { print "perl: @_"; exit 4 };

    sub git_fail { my ($what, $msg) = @_; print $what, "\x1f", $msg; exit 2 }

    # git を打ち、標準出力を返す(<標準入力> が undef でなければ、それを標準入力に渡す)。失敗したら git_fail
    sub git_out {
        my ($what, $in, @args) = @_;
        my $err = File::Temp->new;
        my $inf;
        if (defined $in) {
            $inf = File::Temp->new;
            binmode $inf;
            print {$inf} $in;
            $inf->flush;
        }
        my $pid = open(my $fh, "-|");
        git_fail($what, "git を起動できない: $!") unless defined $pid;
        if (!$pid) {
            open(STDERR, ">&", $err) or POSIX::_exit(127);
            if (defined $inf) { open(STDIN, "<", $inf->filename) or POSIX::_exit(127) }
            exec("git", "--literal-pathspecs", "-C", $top, @args) or POSIX::_exit(127);
        }
        binmode $fh;
        my $out = do { local $/; <$fh> } // "";
        close $fh;
        if ($?) {
            my $code = $? >> 8;
            seek($err, 0, 0);
            my $msg = do { local $/; <$err> } // "";
            git_fail($what, length $msg ? $msg : "git の終了コード $code");
        }
        return $out;
    }

    # <コミット> の spec のディレクトリの blob の表(パス => オブジェクト)。無いファイルは表に入らない
    sub tree_blobs {
        my ($rev) = @_;
        my %b;
        for my $e (split /\0/, git_out("spec のファイルの一覧を読むこと", undef,
                "ls-tree", "-r", "-z", "--full-tree", $rev, "--", $dir)) {
            $b{$2} = $1 if $e =~ /\A\d+ blob ([0-9a-f]+)\t(.*)\z/s;
        }
        return \%b;
    }

    # 中身に NUL の文字がある blob の表
    sub nul_blobs {
        my @oids = @_;
        my %nul;
        return \%nul unless @oids;
        my $what = "spec のファイルの中身を読むこと";
        my $out = git_out($what, join("", map { "$_\n" } @oids), "cat-file", "--batch");
        my $pos = 0;
        for my $oid (@oids) {
            my $nl = index($out, "\n", $pos);
            my $head = $nl < 0 ? substr($out, $pos) : substr($out, $pos, $nl - $pos);
            git_fail($what, "cat-file の出力を読めない: $head") unless $nl >= 0 && $head =~ /\A\Q$oid\E \S+ (\d+)\z/;
            $nul{$oid} = 1 if index(substr($out, $nl + 1, $1), "\0") >= 0;
            $pos = $nl + 1 + $1 + 1;
        }
        return \%nul;
    }

    # M から <コミット> までの <パス> の変更のかたまり: [始まり, 終わり, [足した行...]]。
    # git がバイナリとみなしたら undef。かたまりの本文に前後の行か読めない行があれば、ファイルの名前を出して終了コード3
    sub hunks {
        my ($rev, $path) = @_;
        my $out = git_out("spec のファイルの差分を取ること", undef, "diff", "-U0", "--diff-algorithm=myers",
            "--indent-heuristic", "--inter-hunk-context=0", "--no-renames", "--no-color", "--no-ext-diff",
            "--no-textconv", $m, $rev, "--", $path);
        my $bad = sub { print $path; exit 3 };
        my (@h, $cur, $del, $add, $prev);
        for my $line (split /\n/, $out) {
            if ($line =~ /\A\@\@ -(\d+)(?:,(\d+))? \+\d+(?:,(\d+))? \@\@/) {
                $bad->() if $cur && ($del || $add);
                my $len = $2 // 1;
                my $start = $len ? $1 - 1 : $1;
                $cur = [ $start, $start + $len, [] ];
                ($del, $add, $prev) = ($len, $3 // 1, "");
                push @h, $cur;
            } elsif (!$cur) {
                return undef if $line =~ /\ABinary files /;
            } elsif ($line =~ /\A-/) {
                ($del, $prev) = ($del - 1, "-");
            } elsif ($line =~ /\A\+(.*)\z/s) {
                push @{ $cur->[2] }, $1;
                ($add, $prev) = ($add - 1, "+");
            } elsif ($line =~ /\A\\/) {
                # 終わりに改行の無い行は、改行のある行と別の中身として比べる
                $cur->[2][-1] .= "\n" if $prev eq "+";
            } else {
                # 前後の行(空白で始まる行)と読めない行
                $bad->();
            }
        }
        $bad->() if $cur && ($del || $add);
        return \@h;
    }

    # W のかたまりが、どれも main のかたまりに入っているか
    sub contained {
        my ($wh, $mh) = @_;
        for my $h (@$wh) {
            # M の行の位置で重なるか接する main のかたまり
            my @near = grep { $h->[0] <= $_->[1] && $_->[0] <= $h->[1] } @$mh;
            return 0 unless @near;
            # W が置き換えた M の行は、どれも集めた main のかたまりの範囲に入っていなければならない(位置だけで比べる)
            for my $i ($h->[0] .. $h->[1] - 1) {
                return 0 unless grep { $_->[0] <= $i && $i < $_->[1] } @near;
            }
            # W が足した行は、集めた main のかたまりが足した行の中に、同じ順で現れなければならない
            my @plus = map { @{ $_->[2] } } @near;
            my $k = 0;
            for my $line (@{ $h->[2] }) {
                $k++ while $k < @plus && $plus[$k] ne $line;
                return 0 if $k >= @plus;
                $k++;
            }
        }
        return 1;
    }

    my @files = grep { length } split /\0/, git_out("spec の差分を取ること", undef,
        "diff", "--name-only", "-z", "--no-renames", "--no-color", $m, $s, "--", $dir);
    exit 0 unless @files;
    my @trees = map { tree_blobs($_) } ($m, $s, $mn);
    my %want;
    for my $p (@files) {
        defined $_->{$p} and $want{ $_->{$p} } = 1 for @trees;
    }
    my $nul = nul_blobs(sort keys %want);
    for my $path (@files) {
        my ($om, $os, $on) = map { $_->{$path} } @trees;
        my $binary = grep { defined $_ && $nul->{$_} } ($om, $os, $on);
        my ($wh, $mh);
        if (!$binary) {
            $wh = hunks($s, $path);
            $mh = hunks($mn, $path);
            $binary = !($wh && $mh);
        }
        if ($binary) {
            exit 1 if ($os // "") ne ($on // "");
            next;
        }
        exit 1 unless contained($wh, $mh);
    }
    exit 0;
'

# 作業フォルダ W が spec <feature> を直しているか(main にまだ入っていない変更を持つか)を判定する。
# 直していれば終了コード0、直していなければ1。W の索引と中身は変えず、一時的なコミット S はどのブランチにも載せない。
# git のコマンドが失敗したときと、差分のかたまりの本文に前後の行があるときは、一時的な索引を消し、
# 錠を返して終了コード69で終わる
_kp_ss_spec_changed() { # <作業フォルダ W> <feature> <origin/main のコミット> <いまの作業フォルダ>
    local w="$1" main="$3" me="$4" dir=".kiro/specs/$2"
    local head out tree snap base wgit judged rc
    head=$(git -C "$w" rev-parse --verify HEAD 2>&1) || _kp_ss_spec_fail "$w" "HEAD を読むこと" "$head"

    if [ ! -e "$w/$dir" ] && ! git -C "$w" cat-file -e "$head:$dir" 2>/dev/null; then
        # 1. spec のディレクトリが、W の中身にも HEAD の木にも無ければ、W の HEAD を S とする
        #    (W が spec のディレクトリを消してコミットしていれば、分かれ目から S までの差分に出る)
        snap=$head
    else
        # 2. W の git のディレクトリに置いた一時的な索引に W の HEAD を読み込み、spec のディレクトリだけを載せて、
        #    一時的なコミット S を作る
        wgit=$(git -C "$w" rev-parse --path-format=absolute --git-dir 2>&1) \
            || _kp_ss_spec_fail "$w" "git のディレクトリを読むこと" "$wgit"
        _KP_SS_SPEC_IDX="${wgit//\\//}/kp-check-spec-index.$$"
        rm -f "$_KP_SS_SPEC_IDX"
        out=$(GIT_INDEX_FILE="$_KP_SS_SPEC_IDX" git -C "$w" read-tree "$head" 2>&1) \
            || _kp_ss_spec_fail "$w" "一時的な索引に HEAD を読み込むこと" "$out"
        out=$(GIT_INDEX_FILE="$_KP_SS_SPEC_IDX" git -C "$w" add -A -- "$dir" 2>&1) \
            || _kp_ss_spec_fail "$w" "一時的な索引に spec のディレクトリを載せること" "$out"
        tree=$(GIT_INDEX_FILE="$_KP_SS_SPEC_IDX" git -C "$w" write-tree 2>&1) \
            || _kp_ss_spec_fail "$w" "一時的な索引の木を作ること" "$tree"
        # S はどのブランチにも載せない一時的なコミットなので、作者は固定の名前にする
        snap=$(GIT_AUTHOR_NAME=keirekipro-parallel GIT_AUTHOR_EMAIL=keirekipro-parallel@localhost \
            GIT_COMMITTER_NAME=keirekipro-parallel GIT_COMMITTER_EMAIL=keirekipro-parallel@localhost \
            git -C "$w" commit-tree --no-gpg-sign -p "$head" -m "keirekipro-parallel check-spec $2" "$tree" 2>&1) \
            || _kp_ss_spec_fail "$w" "spec の中身を一時的なコミットにまとめること" "$snap"
    fi

    # 3. S と origin/main の分かれ目のコミット M を求める
    base=$(git -C "$me" merge-base "$main" "$snap" 2>&1) \
        || _kp_ss_spec_fail "$w" "origin/main との分かれ目を求めること" "$base"
    # 3 と 4. M から S までに変わった spec のファイルごとに、W の変更が origin/main に中身として入っているかを、
    #    変更のかたまりを M の行の位置で比べて判定する(_KP_SS_PL_SPEC_JUDGE)
    judged=$(perl -e "$_KP_SS_PL_SPEC_JUDGE" -- "$me" "$base" "$snap" "$main" "$dir" 2>&1)
    rc=$?
    case "$rc" in
        0 | 1) ;;
        2) _kp_ss_spec_fail "$w" "${judged%%$'\x1f'*}" "${judged#*$'\x1f'}" ;;
        3)
            _kp_ss_spec_rm_index
            _kp_ss_die69 "[parallel] 調べられない: 作業フォルダ $w の spec のファイル $judged の差分のかたまりに、前後の行(空白で始まる行)か読めない行が入っていて、変更のかたまりを比べられない"
            ;;
        *) _kp_ss_spec_fail "$w" "spec の変更のかたまりを比べること" "$judged" ;;
    esac

    # 5. 一時的な索引を消す
    _kp_ss_spec_rm_index
    [ "$rc" = 1 ]
}

kp_session_check_spec() {
    local feature="" have_feature=0 n="" session="" state sid me key ic main gone_sessions wl cand w by_rsv els out rsv
    local -a found=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --issue)
                [ $# -ge 2 ] || _kp_ss_usage "--issue の値が無い"
                n=$(_kp_ss_issue_number "$2") || exit $?
                shift 2
                ;;
            --session)
                [ $# -ge 2 ] || _kp_ss_usage "--session の値が無い"
                session=$2
                shift 2
                ;;
            -*) _kp_ss_usage "知らないオプション $1" ;;
            *)
                [ "$have_feature" = 0 ] || _kp_ss_usage "引数が多い: $1"
                feature=$1
                have_feature=1
                shift
                ;;
        esac
    done
    [ -n "$feature" ] && [ -n "$n" ] || _kp_ss_usage "check-spec <feature> --issue <N> [--session <ID>]"
    # 名前は英小文字・数字・ハイフンだけ(ロケールによらないよう、文字を並べて比べる)
    case "$feature" in
        *[!abcdefghijklmnopqrstuvwxyz0123456789-]*)
            _kp_ss_usage "spec の名前 '$feature' に、英小文字・数字・ハイフンのほかの文字が含まれる"
            ;;
    esac

    state=$(kp_state_dir) || exit $?
    sid=$(kp_session_id "${session:-${KP_SESSION_ID:-}}") || exit $?
    me=$(kp_folder) || exit $?
    key=$(kp_folder_key) || exit $?
    ic=$(git config --get core.ignorecase 2>/dev/null)

    # 1. origin/main を読む
    main=$(git rev-parse --verify -q 'refs/remotes/origin/main^{commit}') \
        || _kp_die69 "[parallel] 調べられない: origin/main が手元に無い"

    # 2. ここから JSON を作り終えるまで、記録の錠の中で調べる
    _kp_ss_lock "$state"

    # 作業フォルダが無くなったセッションの記録(prune が消し終えるまで残す記録)は作業中に数えない
    gone_sessions=$(_kp_ss_gone_sessions "$state") \
        || _kp_ss_die69 "[parallel] 調べられない: 作業フォルダの一覧から、無くなったセッションの記録を見分けられない"
    wl=$(git worktree list --porcelain 2>&1) \
        || _kp_ss_die69 "[parallel] 調べられない: 作業フォルダの一覧(git worktree list)を取れない: $(_kp_ss_one_line "$wl")"

    # 3. いまの作業フォルダでない作業フォルダ(ディレクトリがあり bare でないもの)のうち、作業中のセッション
    #    (このセッションのIDの記録を除く)があるものを、
    #    「作業フォルダ \x1f 予約で直しているときの要素の JSON の配列(予約に当たらなければ -) \x1f 要素の JSON の配列」
    #    の行で出す。要素は、その作業フォルダの作業中のセッションごとに1つ。
    # 5. spec の予約 specs/<feature>.json の folder がその作業フォルダで、session_id がその作業フォルダの作業中の
    #    セッションのIDで、updated_at から600秒たっていなければ、予約で直している(reason は starting)
    cand=$(perl -MJSON::PP -e "$_KP_SS_PL_ACTIVE" -e '
        use strict; use warnings;
        my ($state, $sid, $me, $me_key, $ic, $gone_list, $wl, $feature) = @ARGV;
        utf8::decode($_) for ($state, $sid, $me, $wl);
        ($KP_IC, $KP_ME_KEY) = ($ic, $me_key);
        $KP_ME_ID = norm($me);

        my (@worktrees, $cur);
        for my $line (split /\r?\n/, $wl) {
            if ($line =~ /\Aworktree (.+)\z/) {
                $cur = { path => $1 };
                push @worktrees, $cur;
            } elsif ($cur && $line eq "bare") {
                $cur->{bare} = 1;
            }
        }
        my @sessions = load_sessions($state, $gone_list);
        my $ix = active_index(load_dir("$state/issues"));
        my $enc = JSON::PP->new->utf8->canonical;

        # 600秒以内の spec の予約(無いとき、壊れているとき、session_id が空のとき、updated_at が負でない整数でないとき、
        # 古いときは undef)
        my $rsv = load("$state/specs/$feature.json");
        if ($rsv) {
            my $at = $rsv->{updated_at};
            $rsv = undef unless length str($rsv->{session_id})
                && defined $at && $at =~ /\A[0-9]+\z/ && time() - $at < 600;
        }

        for my $w (grep { !$_->{bare} && -d $_->{path} } @worktrees) {
            my $fid = norm($w->{path});
            next if $fid eq $KP_ME_ID;
            my @active = sort by_start
                grep { in_folder($_, $fid) && str($_->{session_id}) ne $sid && is_active($_, $ix) } @sessions;
            next unless @active;
            my $starting = $rsv && norm(str($rsv->{folder})) eq $fid
                && grep { str($_->{session_id}) eq str($rsv->{session_id}) } @active;
            my @els = map { +{
                folder => $w->{path},
                session_id => $_->{session_id},
                started_at => $_->{started_at},
                last_seen => $_->{last_seen},
                issue => issue_of($_, $ix),
                reason => "changes",
            } } @active;
            my $by_rsv = $starting ? $enc->encode([ map { +{ %$_, reason => "starting" } } @els ]) : "-";
            my $path = $w->{path};
            utf8::encode($path);
            print $path, "\x1f", $by_rsv, "\x1f", $enc->encode(\@els), "\n";
        }
    ' -- "$state" "$sid" "$me" "$key" "$ic" "$gone_sessions" "$wl" "$feature") \
        || _kp_ss_die69 "[parallel] 調べられない: セッションの記録と作業フォルダの一覧を読めない"

    # 4. 作業中のセッションがある作業フォルダ W ごとに、W が spec を直しているかを判定する。
    #    4(変更)と5(予約)の両方に当たるときは、reason を changes にする。
    # 6. 直している W の作業中のセッションを、すべて要素にする
    while IFS=$'\x1f' read -r -u 3 w by_rsv els; do
        [ -n "$w" ] || continue
        if _kp_ss_spec_changed "$w" "$feature" "$main" "$me"; then
            found+=("$els")
        elif [ "$by_rsv" != - ]; then
            found+=("$by_rsv")
        fi
    done 3<<<"$cand"

    # 要素を started_at の古い順に並べる
    out=$(perl -MJSON::PP -e "$_KP_SS_PL_ACTIVE" -e '
        use strict; use warnings;
        my $json = JSON::PP->new->utf8->canonical;
        my @all = map { @{ $json->decode($_) } } @ARGV;
        print $json->encode({ conflicts => [ sort by_start @all ] }), "\n";
    ' -- "${found[@]}") || _kp_ss_die69 "[parallel] 調べられない: 調べの結果を JSON にできない"

    # 7. 要素が1つも無ければ、錠の中で spec の予約を書く(要素があれば書かない)
    if [ "${#found[@]}" = 0 ]; then
        rsv="$state/specs/$feature.json"
        { mkdir -p "$state/specs" 2>/dev/null \
            && kp_json_write "$rsv" feature="$feature" folder="$me" session_id="$sid" issue:="$n" \
                updated_at:="$(date +%s)"; } \
            || _kp_ss_die69 "[parallel] 調べられない: spec $feature の予約を $rsv に書けない"
    fi

    # 8. 錠を返してから JSON を出す
    _kp_ss_unlock
    printf '%s\n' "$out"
}

kp_session_spec_names() {
    [ $# -eq 0 ] || _kp_ss_usage "spec-names は引数を取らない"
    kp_state_dir >/dev/null || exit $?
    local w d
    _kp_ss_worktree_paths | while IFS= read -r w; do
        for d in "$w"/.kiro/specs/*/; do
            [ -d "$d" ] || continue
            basename "$d"
        done
    done | LC_ALL=C sort -u
}

# spec があるIssueの番号と、ほかの作業中のセッションが着手の記録(予約か claim)を持つIssueの番号を、
# 記録を書かずに JSON で出す。記録の錠の中で記録を読み、錠を返してから spec.json を読んで JSON を出す。
# ブランチの木の spec.json は、ブランチの数によらず決まった回数の git cat-file でまとめて読む
# (ブランチやファイルごとに git を呼ぶと、記録が増えるほど遅くなり、Windows では数分かかるため)
kp_session_busy_issues() {
    local session="" state sid ic paths gone_sessions recs out
    while [ $# -gt 0 ]; do
        case "$1" in
            --session)
                [ $# -ge 2 ] || _kp_ss_usage "--session の値が無い"
                session=$2
                shift 2
                ;;
            -*) _kp_ss_usage "知らないオプション $1" ;;
            *) _kp_ss_usage "引数が多い: $1" ;;
        esac
    done

    state=$(kp_state_dir) || exit $?
    sid=$(kp_session_id "${session:-${KP_SESSION_ID:-}}") || exit $?
    ic=$(git config --get core.ignorecase 2>/dev/null)
    # spec-names と同じ作業フォルダの一覧
    paths=$(_kp_ss_worktree_paths)

    # ここから記録を読み終えるまで、記録の錠の中で読む(記録は書かない)
    _kp_ss_lock "$state"

    # 作業フォルダが無くなったセッションの記録(prune が消し終えるまで残す記録)は作業中に数えない
    gone_sessions=$(_kp_ss_gone_sessions "$state") \
        || _kp_ss_die69 "[parallel] 調べられない: 作業フォルダの一覧から、無くなったセッションの記録を見分けられない"

    # 記録から、作業中のIssueの番号(A の行)と、記録の branch(B の行)を出す
    recs=$(perl -MJSON::PP -e "$_KP_SS_PL_ACTIVE" -e '
        use strict; use warnings;
        my ($state, $sid, $ic, $gone_list) = @ARGV;
        utf8::decode($_) for ($state, $sid);
        $KP_IC = $ic;

        # git を呼んで標準出力を返す(標準エラーは捨てる)。失敗したら undef
        sub git_out {
            my @args = @_;
            my $pid = open(my $fh, "-|");
            return undef unless defined $pid;
            if (!$pid) {
                open STDERR, ">", "/dev/null";
                exec "git", @args;
                exit 127;
            }
            local $/; my $out = <$fh>;
            close $fh;
            return undef if $?;
            return $out // "";
        }
        # Issueの番号(数か "#<数>" の文字列)。番号でなければ undef
        sub num {
            my ($v) = @_;
            return undef unless defined $v && !ref $v;
            (my $s = $v) =~ s/\A#//;
            return $s =~ /\A0*([0-9]+)\z/ ? $1 + 0 : undef;
        }

        # active: check-start の leftovers の started と同じ4つの条件を満たす記録の番号
        # (session_id が空でなく自分と違い、sessions/<session_id>.json があって作業フォルダが無くなっておらず、
        # folder が開かれている作業フォルダで handed_over_from に無いもの)
        my %gone = map { ($_ => 1) } grep { length } split /\n/, $gone_list;
        my (@worktrees, $cur);
        my $list = git_out("worktree", "list", "--porcelain") // "";
        utf8::decode($list);
        for my $line (split /\r?\n/, $list) {
            if ($line =~ /\Aworktree (.+)\z/) {
                $cur = { path => $1 };
                push @worktrees, $cur;
            } elsif ($cur && $line eq "bare") {
                $cur->{bare} = 1;
            }
        }
        my %open = map { (norm($_->{path}) => 1) } grep { !$_->{bare} && -d $_->{path} } @worktrees;

        my (%active, %branches);
        for my $d (load_dir("$state/issues")) {
            my $br = str($d->{branch});
            $branches{$br} = 1 if length $br && $br !~ /\n/;
            my $n = num($d->{issue});
            next unless defined $n;
            my $isid = str($d->{session_id});
            next unless length $isid && $isid ne $sid && $isid !~ m{[/\\]} && !$gone{"$isid.json"};
            next unless load("$state/sessions/$isid.json");
            my $fid = norm(str($d->{folder}));
            next unless length $fid && $open{$fid};
            my %handed = map { (norm(str($_)) => 1) }
                (ref $d->{handed_over_from} eq "ARRAY" ? @{ $d->{handed_over_from} } : ());
            next if $handed{$fid};
            $active{$n} = 1;
        }
        for my $br (sort keys %branches) {
            utf8::encode($br);
            print "B\t$br\n";
        }
        print "A\t$_\n" for sort { $a <=> $b } keys %active;
    ' -- "$state" "$sid" "$ic" "$gone_sessions") \
        || _kp_ss_die69 "[parallel] 調べられない: 記録を読めない"

    # 錠を返してから spec.json を読む(spec.json を読む間、ほかのセッションの記録の読み書きを待たせないため)
    _kp_ss_unlock

    out=$(perl -MJSON::PP -e '
        use strict; use warnings;
        use File::Temp ();
        use POSIX ();
        my ($recs, $paths) = @ARGV;
        my (@active, @branches);
        for my $line (split /\n/, $recs) {
            push @active, $1 + 0 if $line =~ /\AA\t([0-9]+)\z/;
            push @branches, $1 if $line =~ /\AB\t(.+)\z/;
        }

        # Issueの番号(数か "#<数>" の文字列)。番号でなければ undef
        sub num {
            my ($v) = @_;
            return undef unless defined $v && !ref $v;
            (my $s = $v) =~ s/\A#//;
            return $s =~ /\A0*([0-9]+)\z/ ? $1 + 0 : undef;
        }

        # spec: spec.json の issue と additional_issues の番号
        my %spec;
        sub bad {
            my ($where) = @_;
            utf8::encode($where) if utf8::is_utf8($where);
            print STDERR "[parallel] 読めない spec.json: $where\n";
        }
        sub add_spec { # <中身> <場所>
            my ($text, $where) = @_;
            my $d = defined $text ? eval { JSON::PP->new->utf8->decode($text) } : undef;
            return bad($where) unless ref $d eq "HASH";
            for my $v ($d->{issue}, (ref $d->{additional_issues} eq "ARRAY" ? @{ $d->{additional_issues} } : ())) {
                my $n = num($v);
                $spec{$n} = 1 if defined $n;
            }
        }

        # git cat-file に <名前> を1行ずつ渡し、名前ごとに [種類, 中身] を返す(無い名前は undef)。
        # <batch> が真なら中身も読み、偽なら種類とオブジェクトだけを読む([種類, オブジェクト])。
        # git を起動できないか git が失敗したら、終了コード69で終わる
        sub cat_file {
            my ($batch, @names) = @_;
            return () unless @names;
            my $in = File::Temp->new;
            binmode $in;
            print {$in} map { "$_\n" } @names;
            $in->flush;
            my $pid = open(my $fh, "-|");
            die "git を起動できない: $!\n" unless defined $pid;
            if (!$pid) {
                open(STDERR, ">", "/dev/null");
                open(STDIN, "<", $in->filename) or POSIX::_exit(127);
                exec("git", "cat-file", $batch ? "--batch" : "--batch-check") or POSIX::_exit(127);
            }
            binmode $fh;
            my $out = do { local $/; <$fh> } // "";
            close $fh;
            die "git cat-file が失敗した\n" if $?;
            my ($pos, @res) = (0);
            for my $name (@names) {
                my $nl = index($out, "\n", $pos);
                die "git cat-file の出力が途中で切れた\n" if $nl < 0;
                my $head = substr($out, $pos, $nl - $pos);
                $pos = $nl + 1;
                if ($head =~ /\A([0-9a-f]+) (\S+) ([0-9]+)\z/) {
                    if ($batch) {
                        push @res, [ $2, substr($out, $pos, $3) ];
                        $pos += $3 + 1;
                    } else {
                        push @res, [ $2, $1 ];
                    }
                } else {
                    push @res, undef;
                }
            }
            return @res;
        }

        # 1. すべての作業フォルダの中身
        for my $w (grep { length } split /\n/, $paths) {
            opendir my $dh, "$w/.kiro/specs" or next;
            my @names = sort grep { !/\A\./ } readdir $dh;
            closedir $dh;
            for my $name (@names) {
                my $file = "$w/.kiro/specs/$name/spec.json";
                next unless -f $file;
                my $text;
                if (open my $fh, "<:raw", $file) {
                    local $/; $text = <$fh>; close $fh;
                }
                add_spec($text, $file);
            }
        }

        # 2. refs/remotes/origin/main の木と、3. 記録の branch のブランチの木(refs/heads/<branch>、
        #    無ければ refs/remotes/origin/<branch>)。無い参照は飛ばす。同じコミットは1回だけ読む
        my @try = ("refs/remotes/origin/main", map { ("refs/heads/$_", "refs/remotes/origin/$_") } @branches);
        my %commit_of;
        my @found = cat_file(0, map { "$_^{commit}" } @try);
        for my $i (0 .. $#try) {
            $commit_of{ $try[$i] } = $found[$i][1] if $found[$i] && $found[$i][0] eq "commit";
        }
        my (@refs, %seen);
        for my $ref ("refs/remotes/origin/main", @branches) {
            my $r = $ref eq "refs/remotes/origin/main" ? $ref
                : (exists $commit_of{"refs/heads/$ref"} ? "refs/heads/$ref" : "refs/remotes/origin/$ref");
            my $c = $commit_of{$r};
            next unless defined $c && !$seen{$c}++;
            push @refs, [ $r, $c ];
        }

        # コミットごとの .kiro/specs の木を読み、spec.json を持ちうる下のディレクトリ(名前と木)を取る
        my @trees = cat_file(1, map { "$_->[1]:.kiro/specs" } @refs);
        my (@entries, %want);
        for my $i (0 .. $#refs) {
            my $t = $trees[$i];
            next unless $t && $t->[0] eq "tree";
            my $raw = length($refs[$i][1]) / 2;
            my ($data, $pos, @dirs) = ($t->[1], 0);
            while ($pos < length $data) {
                my $nul = index($data, "\0", $pos);
                last if $nul < 0;
                my ($mode, $name) = split / /, substr($data, $pos, $nul - $pos), 2;
                my $oid = unpack("H*", substr($data, $nul + 1, $raw));
                $pos = $nul + 1 + $raw;
                next unless $mode eq "40000" && defined $name && $name !~ /\A\./;
                push @dirs, [ $name, $oid ];
                $want{$oid} = 1;
            }
            # git ls-tree -r の並び(<名前>/spec.json の順)と同じ順にする
            push @entries, map { [ $refs[$i][0], $_->[0], $_->[1] ] }
                sort { "$a->[0]/spec.json" cmp "$b->[0]/spec.json" } @dirs;
        }

        # 下のディレクトリの木ごとに spec.json を1回だけ読む(同じ木は同じ中身のため)
        my @dir_oids = sort keys %want;
        my @blobs = cat_file(1, map { "$_:spec.json" } @dir_oids);
        my %text_of;
        for my $i (0 .. $#dir_oids) {
            $text_of{ $dir_oids[$i] } = $blobs[$i][1] if $blobs[$i] && $blobs[$i][0] eq "blob";
        }
        for my $e (@entries) {
            my ($ref, $name, $oid) = @$e;
            next unless exists $text_of{$oid};
            add_spec($text_of{$oid}, "$ref:.kiro/specs/$name/spec.json");
        }

        print JSON::PP->new->canonical->encode({
            active => [ @active ],
            spec => [ map { $_ + 0 } sort { $a <=> $b } keys %spec ],
        }), "\n";
    ' -- "$recs" "$paths") \
        || _kp_die69 "[parallel] 調べられない: spec.json を読めない"

    printf '%s\n' "$out"
}

kp_session_folder_kind() {
    local gd common
    [ $# -eq 0 ] || _kp_ss_usage "folder-kind は引数を取らない"
    gd=$(git rev-parse --path-format=absolute --git-dir 2>/dev/null) \
        || _kp_die69 "[parallel] 調べられない: git のリポジトリの外で呼ばれた"
    common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) \
        || _kp_die69 "[parallel] 調べられない: git のリポジトリの外で呼ばれた"
    if [ "$(_kp_norm_path "${gd//\\//}")" = "$(_kp_norm_path "${common//\\//}")" ]; then
        printf 'main\n'
    else
        printf 'worktree\n'
    fi
}

kp_session_entered_worktree() {
    local session="" kind main folder state sid key rec p failed=0 copied=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --session)
                [ $# -ge 2 ] || _kp_ss_usage "--session の値が無い"
                session=$2
                shift 2
                ;;
            *) _kp_ss_usage "entered-worktree [--session <ID>]" ;;
        esac
    done
    kind=$(kp_session_folder_kind) || exit $?
    [ "$kind" = worktree ] \
        || _kp_die69 "[parallel] 写せない: いまの作業フォルダは本体のフォルダで、worktree ではない"
    main=$(kp_main_folder) || exit $?
    folder=$(kp_folder) || exit $?
    state=$(kp_state_dir) || exit $?

    # 本体の .worktreeinclude に当たり、本体の .gitignore でも無視されるファイルのうち、
    # いまの作業フォルダに無いものを写す(あるものは上書きしない)
    if [ -f "$main/.worktreeinclude" ]; then
        while IFS= read -r -d '' p; do
            [ -n "$p" ] || continue
            git -C "$main" check-ignore -q -- "$p" 2>/dev/null || continue
            [ -e "$folder/$p" ] && continue
            if mkdir -p "$(dirname "$folder/$p")" 2>/dev/null && cp -p "$main/$p" "$folder/$p" 2>/dev/null; then
                copied="$copied$p"$'\n'
            else
                printf '[parallel] 写せない: %s を本体のフォルダから写せなかった\n' "$p" >&2
                failed=1
            fi
        done < <(git -C "$main" ls-files -z --others --ignored --exclude-from="$main/.worktreeinclude" 2>/dev/null)
    fi
    if [ -n "$copied" ]; then
        printf '写したファイル:\n%s' "$copied"
    else
        printf '写したファイルは無い\n'
    fi

    # このセッションの記録の作業フォルダを、いまの作業フォルダに書き直す
    sid=${session:-${KP_SESSION_ID:-}}
    if [ -z "$sid" ]; then
        printf '[parallel] セッションのIDが渡されなかったので、セッションの記録の作業フォルダを書き直さなかった\n' >&2
    else
        case "$sid" in
            . | .. | */* | *\\*) _kp_ss_usage "セッションのID '$sid' にパスの区切りが含まれる" ;;
        esac
        rec="$state/sessions/$sid.json"
        key=$(kp_folder_key) || exit $?
        _kp_ss_lock "$state"
        if [ -f "$rec" ]; then
            kp_json_write "$rec" folder="$folder" folder_key="$key" \
                || _kp_ss_die69 "[parallel] 書けない: セッションの記録 $rec を書き直せない"
        fi
        _kp_ss_unlock
    fi
    [ "$failed" = 0 ] || exit 69
}

kp_session_main() {
    local cmd="${1:-}"
    [ $# -gt 0 ] && shift
    case "$cmd" in
        check-start) kp_session_check_start "$@" ;;
        claim) kp_session_claim "$@" ;;
        end) kp_session_end "$@" ;;
        spec-names) kp_session_spec_names "$@" ;;
        prune) kp_session_prune "$@" ;;
        takeover) kp_session_takeover "$@" ;;
        check-spec) kp_session_check_spec "$@" ;;
        busy-issues) kp_session_busy_issues "$@" ;;
        folder-kind) kp_session_folder_kind "$@" ;;
        entered-worktree) kp_session_entered_worktree "$@" ;;
        *) _kp_ss_usage "サブコマンドは check-start / claim / end / takeover / check-spec / spec-names / busy-issues / folder-kind / entered-worktree / prune のどれか" ;;
    esac
}

# 読み込まれただけ(source)のときは本体の処理を動かさない
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    kp_session_main "$@"
fi
