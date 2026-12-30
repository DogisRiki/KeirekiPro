#!/bin/bash
# フックの共通の部品: 会話の作業フォルダを決める関数と、会話の作業フォルダから開いた外の作業フォルダを決める関数を置く。
# 外の作業フォルダは、会話の設定とフックを変える作業のために .claude/scripts/gate-work/gate-work.sh が作る worktree である。
# 読み込み方: フックの始めに「# shellcheck source=.claude/hooks/work-folder.sh」と「. "$(dirname "$0")/work-folder.sh"」を書く。
# kp_toplevel_of <ディレクトリ>...: 引数を左から順に調べ、git の最上位が決まった最初のディレクトリの最上位を、\ を / に替えて出す(改行は付けない)。
#   空の引数と、無いディレクトリと、git のリポジトリの外のディレクトリは飛ばす。どの引数からも決まらなければ、何も出さずに終了コード1。
#   cwd から決まらないときに CLAUDE_PROJECT_DIR を使うフックは、cwd と CLAUDE_PROJECT_DIR をこの順に渡す。
# kp_gate_work_folder <会話の作業フォルダ>: 共通の git のフォルダの keirekipro-gate-work/*.json(gate-work.sh が書く記録)のうち、
#   origin_folder が会話の作業フォルダと同じで、folder が worktree として使えるものを探し、外の作業フォルダの絶対のパスを1行出す。
#   無ければ何も出さない。2つ以上あるときは、gate-work.sh は1つを残して片付けるまで動かないので、作った時刻の新しい1つだけを出す。
#   会話の作業フォルダは git の最上位で渡す。終了コードはいつも0。
# この部品は記録を書かない。
# 前提: bash と perl(JSON::PP)と git。jqには依存しない。
kp_toplevel_of() {
    local dir top
    for dir in "$@"; do
        dir=${dir//\\//}
        [ -n "$dir" ] && [ -d "$dir" ] || continue
        top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || continue
        top=${top//\\//}
        [ -n "$top" ] || continue
        printf '%s' "$top"
        return 0
    done
    return 1
}

kp_gate_work_folder() {
    local top="${1//\\//}" common ic folder
    common=$(git -C "$top" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 0
    [ -d "$common/keirekipro-gate-work" ] || return 0
    # 大文字と小文字を区別しないファイルシステムでは、並行作業の記録(lib.sh)と同じく、小文字にそろえて比べる
    ic=$(git -C "$top" config --get core.ignorecase 2>/dev/null)
    while IFS= read -r folder; do
        [ -d "$folder" ] || continue
        # .git が消えたフォルダでは、git が上のフォルダをたどって会話の作業フォルダを返す
        [ "$(git -C "$folder" rev-parse --show-toplevel 2>/dev/null)" = "$folder" ] || continue
        printf '%s\n' "$folder"
        return 0
    done < <(perl -MJSON::PP -e '
        my ($dir, $top, $ic) = @ARGV;
        sub norm { my $p = $_[0]; $p =~ tr/A-Z/a-z/ if $ic eq "true"; $p }
        opendir my $dh, $dir or exit 0;
        binmode STDOUT;
        my @found;
        for my $name (sort readdir $dh) {
            next unless $name =~ /\.json\z/;
            open my $fh, "<:raw", "$dir/$name" or next;
            # パスは git が返したバイトのまま書かれているので、バイトのまま読んで比べる
            my $r = eval { JSON::PP->new->decode(do { local $/; <$fh> }) };
            next unless ref $r eq "HASH";
            my ($folder, $origin, $created) = map { defined $_ && !ref $_ ? $_ : "" } @{$r}{qw(folder origin_folder created_at)};
            next if $folder eq "" || $folder =~ /\n/ || norm($origin) ne norm($top);
            push @found, [$created, $folder];
        }
        print "$_->[1]\n" for sort { $b->[0] cmp $a->[0] } @found;
    ' -- "$common/keirekipro-gate-work" "$top" "$ic" 2>/dev/null)
    return 0
}
