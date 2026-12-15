#!/bin/bash
# =====================================================================
# PreToolUse(Bash|PowerShell|mcp__terminal__run_in_terminal) hook: 脆弱性の審査が済んでいない push を止める
#
# Claude が push を打つ直前に動き、今のアプリのコードに合う審査の記録が無ければ、push を止める(exit 2)。
# Claude の道具の呼び出しだけを見るので、人がターミナルで打った push には動かない。
# 環境変数 GITHUB_ACTIONS が true(CI の中)なら、何もせずに通す。入力に push の文字が無ければ、すぐに通す。
#
# Bash の「git push origin <ブランチ>」と「git push -u origin <ブランチ>」の形だけを判定し、
# .claude/scripts/vuln-review/vuln-review.sh の check-push <ブランチ> で、push してよいかを調べる。
# git の push と読めるのにこの形でないものと、Bash のほかの道具(PowerShell とターミナル)で打つ git の push は、
# 止めて、Bash で決まった形を使うよう案内する。入力の JSON を読めないときと、check-push が途中で失敗したときも止める。
# gate-work.sh push は、中で同じ check-push を呼ぶので、ここでは調べない。
#
# 前提: bash と perl(JSON::PP)。jqには依存しない。
# テスト: .claude/hooks/tests/test-check-vuln-review-before-push.sh
# =====================================================================
set -u

# 入力は先に読み切る。読まずに終わると、入力を書く側が書き込みに失敗することがあるため
payload=$(cat)
[ "${GITHUB_ACTIONS:-}" = true ] && exit 0
case "$payload" in *push*) ;; *) exit 0 ;; esac

FIXED_FORM='  git push -u origin <ブランチ名>
  git push origin <ブランチ名>'

# 入力の JSON から、道具の名前と、Bash の command と、作業の場所と、git の push と読める道具の入力があるかを読む。
# 1行目に道具の名前、2行目に作業の場所、3行目に git の push があれば push、4行目から Bash の command を出す。
# JSON を読めなければ終了コード2で終わる
parsed=$(printf '%s' "$payload" | perl -MJSON::PP -e '
    local $/;
    my $d = eval { JSON::PP::decode_json(<STDIN>) };
    exit 2 unless ref $d eq "HASH";
    my $input = $d->{tool_input};
    my @texts;
    my $walk;
    $walk = sub {
        my ($v) = @_;
        if (ref $v eq "HASH") { $walk->($_) for values %$v }
        elsif (ref $v eq "ARRAY") { $walk->($_) for @$v }
        elsif (defined $v && !ref $v) { push @texts, $v }
    };
    $walk->($input);
    my $git_push = grep { /\bgit\b[^\n;&|]*\bpush\b/ } @texts;
    my $command = ref $input eq "HASH" && defined $input->{command} && !ref $input->{command} ? $input->{command} : "";
    binmode STDOUT, ":encoding(UTF-8)";
    print join("\n", $d->{tool_name} // "", $d->{cwd} // "", $git_push ? "push" : "", $command);
') || {
    echo "[vuln-review] フックの入力を読めないので、push してよいかを調べられません。push を止めました。" >&2
    exit 2
}
tool=$(sed -n 1p <<<"$parsed")
cwd=$(sed -n 2p <<<"$parsed")
git_push=$(sed -n 3p <<<"$parsed")
command=$(sed -n '4,$p' <<<"$parsed")

if [ "$tool" != Bash ]; then
    [ "$git_push" = push ] || exit 0
    cat >&2 <<MSG
[vuln-review] git の push は、Bash の道具で、次の形の単独のコマンドで打ってください。
$FIXED_FORM
ほかの道具($tool)で打つ push は、脆弱性の審査の記録を調べられないので止めました。
MSG
    exit 2
fi

# Bash の command のうち、git の push と読めるものを探す。区切りと前置きの読み方は protect-main.sh と同じにする。
# 決まった形なら、ブランチの名前を出す。決まった形でない git の push なら ng を出す。git の push が無ければ何も出さない
verdict=$(printf '%s' "$command" | perl -e '
    local $/; my $c = <STDIN>;
    my $opt = qr/(?:\s+(?:(?:-C|-c|--git-dir|--work-tree|--namespace|--attr-source|--config-env)\s+(?:"[^"]*"|\x27[^\x27]*\x27|[^\s"\x27;&|]+)+|-[^\s;&|]*))*/;
    my $git = qr/git$opt\s+push\b/;
    my $sep = qr/\A|&&|\|\||[;|\n(`{]|\$\(|\b(?:ba|z)?sh\s+-c\s+["\x27]/;
    my $pre = qr/(?:(?:do|then|else|elif|if|while|until|!|command|builtin|exec|env|time|nice|nohup|xargs)\s+(?:-\S+\s+)*)*/;
    exit 0 unless $c =~ /(?:$sep)\s*$pre(?:\w+=\S*\s+)*$git/;
    my $t = $c; $t =~ s/\A\s+//; $t =~ s/\s+\z//;
    if ($t =~ /\Agit push (?:-u )?origin ([A-Za-z0-9._\/-]+)\z/) { print "branch $1"; exit 0 }
    print "ng";
') || {
    echo "[vuln-review] コマンドが git の push かを判定できないので、push を止めました。" >&2
    exit 2
}
case "$verdict" in
'') exit 0 ;;
ng)
    cat >&2 <<MSG
[vuln-review] git の push は、次の形の単独のコマンドで打ってください。この形でない push は、どのブランチを push するかを読めないので止めました。
$FIXED_FORM
MSG
    exit 2
    ;;
esac
branch=${verdict#branch }

cwd=${cwd//\\//}
if [ -n "$cwd" ]; then
    cd "$cwd" 2>/dev/null || {
        echo "[vuln-review] 作業の場所に移れないので、push してよいかを調べられません。push を止めました: $cwd" >&2
        exit 2
    }
fi

out=$(bash "$(dirname "$0")/../scripts/vuln-review/vuln-review.sh" check-push "$branch" 2>&1)
rc=$?
case "$rc" in
0) exit 0 ;;
1)
    {
        echo "[vuln-review] ブランチ $branch の push を止めました。"
        printf '%s\n' "$out" | sed '/^RESULT: /d'
    } >&2
    ;;
*)
    {
        echo "[vuln-review] push してよいかを調べられなかったので、ブランチ $branch の push を止めました。理由:"
        printf '%s\n' "$out" | sed '/^RESULT: /d'
        echo "理由を直してから、同じ push を打ち直してください。"
    } >&2
    ;;
esac
exit 2
