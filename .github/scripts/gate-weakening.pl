#!/usr/bin/env perl
# =====================================================================
# 検査を弱める変更を、分かれ目のコミットと PR の head の差から見つける(check-gate-weakening.sh から実行)
#
# .github/ と .claude/ の下の変更だけを見る。どちらのコミットの中身も、git の中身として読むだけで、動かさない。
#
# 出力: 見つけた変更ごとに「種類、パス、理由」をタブで区切った1行。何も無ければ何も出さない。
#   judge              所有者の承認の代わりに合否を決めるか、承認が要るかを決める仕組みの変更と、必須の検査と同じ名前か、
#                      動かすまで名前の決まらないジョブの追加と、ジョブの名前を読み取れない書き方
#   production         本番に出すワークフローの変更
#   key-handling       鍵か権限を扱う行の追加
#   allowed-operations Claude に許す操作と、禁止する操作の設定の変更
#   hook-removed       フックの登録の削除か変更
#   check-removed      ワークフロー、ジョブ、検査の手順、スクリプトの削除か、検査の行の入れ替え
#   check-changed      検査のワークフローの、今ある手順への行の追加と、今あるファイルと大文字と小文字だけが
#                      違う名前のファイルの追加
#   check-loosened     検査を飛ばすか、検査の対象から外す書き方の追加と、スクリプトが何を調べるかを決める行の
#                      削除か変更
#   check-list         必須の検査の一覧、守るファイルの一覧などの行の削除と、止めない脆弱性、
#                      調べずに通す道具、信頼する署名者の追加
#   test-removed       テストの確かめの削除か変更と、新しい条件などの中への移動と、確かめを飛ばすかいつも合格に
#                      する書き方と、何を実行するかが文を読むだけでは決まらないコマンドの追加
#   test-added         今あるシェルのテストと、テストの共通の処理への、行の追加。足した行が続く確認に影響するかは、
#                      行の内容だけでは決まらないので、内容によらず報告する
#   untested           テストの無い検査のスクリプトの変更
#   ship-steps         出荷の手順が動かす審査か品質チェックの削除か、同じ名前のスキルかコマンドの追加と、
#                      所有者の承認を求めるラベルを付ける手順の削除
#   reviewer           審査役の決まりの行の削除と、合否を決める審査役の決まりへの行の追加と、
#                      審査役と同じ形の名前の追加
#   outside            外と通信する行、外から取ってきたプログラムを動かす行、GitHub に書く行の追加
#   mixed              検査と、検査される側のファイルを一緒に変えること
#
# 行の比べ方だけでは、条件の数や比べる向きを変えた変更は見つからない。その変更は、
# check-gate-weakening.sh の old-tests が、分かれ目のコミットのテストを PR のスクリプトに流して見つける。
#
# 使い方: gate-weakening.pl [--old-tests] <分かれ目のコミット> <head のコミット>
#   --old-tests を付けると、変更を探さずに、分かれ目のコミットの中身で流し直すテストのパスを1行ずつ出す。
#   PR が変えたテストと、PR が変えた共通の処理を使うテストである。
# 終了コード: 0 = 調べ終えた(見つけたかどうかは出力で決める)、0 のほか = 調べられなかった
# テスト: .github/scripts/tests/test-check-gate-weakening.sh
# =====================================================================
use strict;
use warnings;
use utf8;
use JSON::PP ();
use File::Temp ();
use Encode ();
binmode STDERR, ":encoding(UTF-8)";

my $list_tests = @ARGV && $ARGV[0] eq "--old-tests" ? shift @ARGV : "";
my ($base, $head) = @ARGV;
for ($base, $head) {
    die "使い方: gate-weakening.pl [--old-tests] <分かれ目のコミット> <head のコミット>\n"
        unless defined && /\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/;
}

sub git {
    open my $in, "-|", "git", "-c", "core.quotepath=false", @_ or die "git を動かせません\n";
    binmode $in;
    local $/;
    my $out = <$in>;
    close $in or die "git $_[0] が失敗しました\n";
    return $out // "";
}

my %tree;
for my $commit ($base, $head) {
    for (split /\0/, git("ls-tree", "-r", "-z", $commit)) {
        my ($type, $id, $path) = /\A\d+ (\w+) ([0-9a-f]+)\t(.*)\z/s or die "git ls-tree の形が違います\n";
        $tree{$commit}{$path} = $id if $type eq "blob";
    }
}
my %cache;
sub content {
    my ($commit, $path) = @_;
    my $id = $tree{$commit}{$path};
    return undef unless defined $id;
    return $cache{$id} //= Encode::decode("UTF-8", git("cat-file", "blob", $id));
}

my @changed = split /\0/, git("diff", "--no-renames", "--name-only", "-z", $base, $head);

sub json { my ($t) = @_; return undef unless defined $t; return eval { JSON::PP->new->decode($t) } }

# 渡した名前のどれかが出てくる、分かれ目のコミットのテストのパス
sub tests_with {
    my @names = @_ or return;
    open my $in, "-|", "git", "grep", "-zlF", (map { ("-e", $_) } @names), $base, "--", ":(glob).github/**/tests/**", ":(glob).claude/**/tests/**"
        or die "git を動かせません\n";
    my $out = do { local $/; <$in> } // "";
    close $in;
    die "git grep が失敗しました\n" if $? >> 8 > 1;
    return map { s/\A[^:]+://r } split /\0/, $out;
}

my (%seen, @found);
sub report {
    my ($kind, $path, $reason) = @_;
    s/[\x00-\x1f\x7f]/?/g for $path, $reason;
    $reason = substr($reason, 0, 200);
    push @found, "$kind\t$path\t$reason\n" unless $seen{"$kind\t$path\t$reason"}++;
}

# 注釈だけの行と空行を除いた行。字下げの違いは比べない。行末の注釈は、引用符のある行では残す。
# 引用符の中の # を注釈と読み違えて、そのあとの書き方を見落とさないためである
sub code_lines {
    my ($text) = @_;
    return () unless defined $text;
    my @out;
    for (split /\r?\n/, $text) {
        next if /\A\s*(?:#.*)?\z/;
        s/\A\s+//; s/\s+\z//;
        s/\s+#\s.*\z// unless /["']/;
        push @out, $_;
    }
    return @out;
}

# 行が書き方に当てはまるか。code_lines が残した行末の注釈は、あるままの形と除いた形の両方で比べる。
# 引用符の中の # を注釈と読み違えても、注釈のあとに書いた文で判定を外しても、見落とさないためである
sub hits { my ($l, $re) = @_; return $l =~ $re || $l =~ s/\s+#.*\z//r =~ $re }

# 使い方: lost <前の行の配列> <後の行の配列>   前にだけある行。同じ行が2つあれば、2つと数える
sub lost {
    my ($from, $to) = @_;
    my %n;
    $n{$_}++ for @$to;
    return grep { $n{$_} ? do { $n{$_}--; 0 } : 1 } @$from;
}

# 検査の合否に関わらない道具。ここに無いスクリプトは、検査に関わるものとして扱う。
# github.pl と retro.pl は、会話の文が入っていないことを確かめてから GitHub に書くので、ここに入れない。
# claude-auto-fix で始まるスクリプトは、CI の Claude に許す操作と、直した中身を push してよいかを決めるので、
# ここに入れない
my $TOOL = qr{\A(?!\.claude/scripts/(?:usage/(?:tests/test-)?github|retro/(?:tests/test-)?retro)\.)(?:\.claude/scripts/(?:usage|memory|retro|vuln-watch)/|\.claude/scripts/parallel/(?:session\.sh|ui\.sh|tests/test-(?:session|ui)\.sh)|\.github/scripts/(?:tests/test-)?(?:frontend-vuln-fix|backend-vuln-fix|close-linked-issues|lib-ledger|relock-actions|sync-labels|select-prs|record-mutation|collect-|ci-tool-version-update|list-owner-work))};
# 合否を決める検査を動かさないワークフロー。ここに無いワークフローは、検査を動かすものとして扱う
my $SERVICE = qr{\A\.github/workflows/(?:update-pr-branches|relock-actions|close-linked-issues|sync-labels|mutation-report|frontend-vuln-fix|backend-vuln-fix|ci-tool-version-update|audit-inventory|codeql-recheck|rerun-approval-gated-checks)\.ya?ml\z};

my $LOOSEN = qr{
      \|\|\s*(?:true|:|echo\b|exit\s+0)
    | \bcontinue-on-error\b
    | \bset\s+\+e\b
    | :\(exclude\)|:!
    | \bpaths-ignore\b | \bbranches-ignore\b
    | \bGITHUB_(?:ENV|PATH)\b
    | --(?:ignore|exclude(?!-standard\b)|skip|allow)[\w-]*
}x;
# 検査を1か所だけ外す注釈
my $SUPPRESS = qr{\bzizmor:\s*ignore\b|\bshellcheck\s+disable\b|\bcheckov:skip\b|\btrivy:ignore\b|\bgitleaks:allow\b|\bnosec\b};

# 途中で合格か許可として終わる書き方
my $EARLY = qr~(?:\A|[;&|{]\s*|\bthen\s+)(?:exit|return)(?:\s+["']?0["']?)?\s*(?:;|\z|\})~;

# スクリプトとテストの中で、残りを調べずに次へ進む書き方。中身の無い case の枝も含む
my $SKIP = qr~(?:\A|[;&|{)]\s*|\bthen\s+)(?:(?:exit|return)(?:\s+["']?0["']?)?|(?:continue|break)(?:\s+\d+)?|next|last)\s*(?:;|\z|\}|\bif\b|\bunless\b)|\A\(?[^()]+\)\s*(?::|true)?\s*;;~;
# 何を調べ、何を見逃すかを決める行(条件、繰り返し、case の見分け方、値を直に書いた変数、語だけを並べた行)。
# 語を足す変更も、見逃す側の一覧かもしれないので区別しない
my $DECIDES = qr{
      \A(?:if|elsif|elif|while|until|case|for|foreach|unless)\b
    | && | \|\| | =~ | \bgrep\b | \A!?\s*\[
    | \A\(?[^()]+\)(?:\s|\z)
    | \A(?:(?:local|readonly|declare|export|my|our)\s+(?:-\w+\s+)?)?[\$\@%]?\w+\+?\s*=(?!\S*\$)[\x21-\x7e\s]*\z
    | \A["']?[\w./*-]+["']?(?:\s+["']?[\w./*-]+["']?)*,?\s*\)?\z
}x;

my $KEY = qr{
      secrets\b
    | \bpermissions\b
    | ^["']?[a-z]+(?:-[a-z]+)*["']?\s*:\s*["']?(?:write|read-all|write-all)["']?$
    | \A\W*(?:actions|attestations|checks|contents|deployments|discussions|issues|models|packages|pages|pull-requests|security-events|statuses)["']?\s*:\s*(?!["']?(?:read|none)\b)\S
    | \bid-token\b
    | \b(?:private-key|role-to-assume|environment)\s*["']?\s*:
    | create-github-app-token
    | aws-actions/
    | \b(?:pull_request_target|workflow_run)\b
    | \A(?:-\s+)?(?:issue_comment|issues|discussion|discussion_comment|pull_request_review_comment|repository_dispatch)\s*:?\s*\z
    | \bself-hosted\b
}x;

# ワークフローが、誰の、どの出来事で、どの権限で動くかと、どのコミットを取り出すかを決める行
my $GUARD = qr~\bif:|\A(?:types|branches|permissions):|\b(?:needs|steps|inputs)\.[^&|]*(?:&&|\|\|)|\bpersist-credentials\b|\Aref:|\bgithub\.(?:ref|event|event_name|repository|actor)\b~;

# 外と通信するか、外から取ってきたプログラムを動かすか、GitHub に書く書き方。引用符と読点を空白に直した行に当てる
my $OUTSIDE = qr{
      (?:\A|[\s(;&|`])(?:curl|wget|ncat|nc|telnet|ssh|scp|sftp|rsync|sendmail)\s+\S
    | /dev/(?:tcp|udp)/ | \bHTTP::Tiny\b | \bLWP\b | \bIO::Socket\b | \bNet::(?:HTTP|SMTP|FTP)\b
    | \bfetch\s*\( | \burllib\b | \brequests\.\w+\( | \bInvoke-(?:WebRequest|RestMethod)\b
    | \bdocker\s+(?:run|pull|push|login)\b
    | \b(?:npx|dlx|(?:pip3?|go|npm|gem|cargo|brew|apt|apt-get)\s+install|apk\s+add)\b
    | \bgit\b[^|;&]*\spush\b
    | \bgh\s+(?:pr|issue|release|label|repo|gist|secret|variable|workflow|run|cache|extension|ruleset)\s+
      (?:create|edit|close|reopen|comment|merge|review|ready|lock|unlock|pin|delete|set|upload|enable|disable|run|rerun|cancel|install|transfer|update-branch|sync|fork|rename|archive|clone|develop)\b
    | \bgh\s+api\b(?!\s+graphql\b(?!.*\bmutation\b)).*\s(?:(?:-X|--method)[\s=]*(?!GET\b)\S|-[fF]\s|--(?:raw-)?field\b|--input\b)
    | \bgh\s+auth\s+token\b
}x;

sub strip_version { my ($l) = @_; $l =~ s/\A((?:-\s+)?uses:\s*[^\@\s]+)\@\S+.*\z/$1/; return $l }

# ワークフローを、jobs より前の部分と、ジョブごとの部分に分ける
sub jobs_of {
    my ($text) = @_;
    my (%part, $in);
    my $name = "(jobs より前)";
    for (split /\r?\n/, $text // "") {
        $in = 1, next if /\Ajobs:\s*(?:#.*)?\z/;
        if ($in && /\A  (["']?)([\w-]+)\1:\s*(?:#.*)?\z/) { $name = $2 }
        $part{$name} .= "$_\n";
    }
    return \%part;
}

# 道具の版だけが違う行の、版を除いた形。版の行でなければ undef
sub version_key {
    my ($l) = @_;
    return $l =~ /\A([\w-]*version["']?\s*:)\s*["']?v?\d[\d.]*["']?\z/i ? lc $1 : undef;
}

# 前の行が、後でも同じ順番で並んでいれば 1。前にだけある行は飛ばす
sub in_order {
    my ($old, $new) = @_;
    my %n;
    $n{$_}++ for @$new;
    my $i = 0;
    for my $l (grep { $n{$_} } @$old) {
        $i++ while $i < @$new && $new->[$i] ne $l;
        return 0 if $i >= @$new;
        $i++;
    }
    return 1;
}

my $STEP = qr{\A\s{4,8}-\s+(?:name|uses|run|id|if|env|with|shell|working-directory|timeout-minutes|continue-on-error)\s*:};

# ジョブの行を、手順ごとの部分に分けて、並んでいる順に返す。部分は [手順の1行目, 部分の行] である。
# 始めの部分は、1行目が空で、手順のほかの、ジョブとワークフローの設定の行を持つ。設定は手順のあとにも書けるので、
# 字下げが4つまでの行を設定と読む。手順の中の行は、字下げが4つより多い
sub steps_in {
    my ($text) = @_;
    my @part = (["", ""]);
    my $now = $part[0];
    for (split /\r?\n/, $text // "") {
        if (/$STEP/) { push @part, $now = [strip_version(s/\A\s+//r), ""] }
        elsif (/\A {0,4}[^\s#-]/) { $now = $part[0] }
        $now->[1] .= "$_\n";
    }
    return @part;
}

# 手順を見分ける名前。手順の1行目から、注釈と、検査を飛ばすか外す書き方を除いたもの
sub step_name { my ($part) = @_; return strict_form((code_lines($part->[0]))[0] // "") }

# 今ある手順の中に足されても、検査を弱めない行。キャッシュと手順の名前と時間の上限の指定と、引用符で囲んだ
# 一覧の項目に当たる。「!」で始まる項目は、検査の対象から外す書き方なので当てない
my $HARMLESS = qr{\A(?:cache[\w-]*|name|timeout-minutes|restore-keys)\s*:|\A-\s+(["'])[^!"'][^"']*\1\z};

my %required = map { $_->{context} => 1 } @{ (json(content($base, ".github/audit/required-checks.json")) // {})->{checks} || [] };

# ジョブの名前。name があれば name、無ければジョブの鍵
sub job_names {
    my ($parts) = @_;
    return map { my $k = $_; $parts->{$k} =~ /^    name:\s*(.+?)\s*(?:\s#.*)?$/m ? $1 =~ s/\A(["'])(.*)\1\z/$2/r : $k } grep { !/\A\(/ } sort keys %$parts;
}

# ジョブの名前を読み取れない書き方の行。無ければ undef。YAML は同じ中身をいくつもの形で書けるので、
# jobs_of と job_names が読める形だけを認める。ほかの形のジョブを、無いものとして扱わないためである
sub unreadable_job {
    my ($text) = @_;
    return "復帰だけの改行" if $text =~ /\r(?!\n)/;
    my ($in, $seen, $job_open, $jobs) = (0, 0, 0, 0);
    for (split /\r?\n/, $text) {
        next if /\A\s*(?:#.*)?\z/;
        if (/\A\S/) {
            $in = /\Ajobs:\s*(?:#.*)?\z/ ? 1 : 0;
            return $_ if $in && $seen++;
            return $_ unless $in || /\A(?:"on"|'on'|(?!jobs\b)[A-Za-z][\w-]*):(?:\s|\z)/;
            next;
        }
        next unless $in;
        if (/\A  \S/) {
            return $_ if $job_open || !/\A  (["']?)[\w-]+\1:\s*(?:#.*)?\z/;
            $job_open = $jobs = 1;
        } elsif ($job_open) {
            return $_ unless /\A    \S/;
            $job_open = 0;
        }
        return $_ if !$jobs || /\A {1,3}\S/ && !/\A  \S/;
        return $_ if /\A    \S/ && !/\A    (?:[a-z][\w-]*:(?:\s|\z)|- |[\])}])/;
        return $_ if /\A    name:\s*(?:\z|[|>&*!#\\]|".*\\)/;
    }
    return $seen ? undef : "jobs の行が見つかりません";
}

# 検査を飛ばすか外す書き方だけを取り除いた形
sub strict_form {
    my ($l) = @_;
    $l =~ s/\s*\|\|\s*(?:true|:|exit\s+0|echo\b[^|&;]*)\s*\z//;
    $l =~ s/\s+--(?:ignore|exclude(?!-standard\b)|skip|allow)[\w-]*(?:[= ][^\s-]\S*)?//g;
    $l =~ s/\s+["']?:(?:\(exclude\)|!)\S+//g;
    return $l;
}

# 消えた行が、検査を飛ばすか外す書き方だけを取り除いたものなら 1。
# その書き方を含む行でも、検査を動かす部分まで消えていれば 0 にする
sub tightened {
    my ($l, $come) = @_;
    return 1 if $l =~ /\A(?:-\s+)?(?:continue-on-error\s*:|(?:paths|branches)-ignore\s*:\s*\z|set\s+\+e\z)/;
    return 1 if $l =~ /\A(?:-\s+)?["']?:(?:\(exclude\)|!)\S+(?:\s*\\)?\z/;
    my $rest = strict_form($l);
    return $rest ne $l && grep({ $_ eq $rest } @$come) ? 1 : 0;
}

# 前にだけある行のうち、検査を弱めない変更で無くなったものを除いた行
sub gone_lines {
    my ($old, $new) = @_;
    my @come = lost($new, $old);
    my @gone = grep { !tightened($_, \@come) && !/\A(?:cache[\w-]*|name|timeout-minutes|restore-keys):/ } lost($old, $new);
    return grep { my $k = version_key($_); !(defined $k && grep { (version_key($_) // "") eq $k } @come) } @gone;
}

sub check_workflow {
    my ($path) = @_;
    my ($p, $q) = map { jobs_of(content($_, $path)) } $base, $head;
    unless (defined $tree{$head}{$path}) { return report("check-removed", $path, "ワークフローが消えています") }
    if ($path =~ m{\A\.github/workflows/}i && defined(my $odd = unreadable_job(content($head, $path)))) {
        report("judge", $path, "ジョブの名前を読み取れない書き方があります: $odd");
    }
    for (lost([job_names($q)], [job_names($p)])) {
        report("judge", $path, "必須の検査と同じ名前か、動かすまで名前の決まらないジョブが足されています: $_") if $required{$_} || /\$\{\{/;
    }
    # 名前を入れ替えると、増えた名前も減った名前も無いまま、必須の検査が別のジョブを指す
    for my $job (grep { !/\A\(/ && defined $q->{$_} } sort keys %$p) {
        my ($was, $is) = map { (job_names({ $job => $_->{$job} }))[0] } $p, $q;
        report("judge", $path, "必須の検査の名前が、別のジョブに移っています: $was が $is に変わりました") if $was ne $is && ($required{$was} || $required{$is});
    }
    for my $job (sort keys %{ { %$p, %$q } }) {
        my @old = map { strip_version($_) } code_lines($p->{$job});
        my @new = map { strip_version($_) } code_lines($q->{$job});
        if (!defined $q->{$job}) { report("check-removed", $path, "ジョブ $job が消えています"); next }
        my @come = lost(\@new, \@old);
        my @gone = gone_lines(\@old, \@new);
        if ($path =~ $SERVICE) {
            my ($guard) = grep { /$GUARD/ } @gone;
            report("check-loosened", $path, "ジョブ $job の、動く条件を決める行が消えるか変わっています: $guard") if defined $guard;
            @gone = ();
        }
        report("check-removed", $path, "ジョブ $job から行が消えています: $gone[0]") if @gone;
        report("check-removed", $path, "ジョブ $job の行の順番が変わっています") if !@gone && $path !~ $SERVICE && !in_order(\@old, \@new);
        if (@old && !@gone && $path !~ $SERVICE) {
            my ($s, $t) = map { [steps_in($_->{$job})] } $p, $q;
            my %more;
            $more{step_name($_)}++ for @$t;
            $more{step_name($_)}-- for @$s;
            for my $i (0 .. $#$s) {
                my $now = $t->[$i] // ["", ""];
                my $name = step_name($s->[$i]);
                if (step_name($now) ne $name) {
                    report("check-changed", $path, "ジョブ $job の今ある手順より前に、手順が足されています: $now->[0]");
                    last;
                }
                # 同じ名前の手順が増えたときは、足された手順を今ある手順と取り違えないよう、書いたままの行が同じかを見る。
                # 手順のあとの空行と注釈は、次の手順の前に書いたものかもしれないので比べない
                my ($was, $is) = map { $_->[1] =~ s/(?:^[ \t]*(?:#[^\n]*)?\n)+\z//mr } $s->[$i], $now;
                if ($more{$name} > 0 && $was ne $is) {
                    report("check-changed", $path, "ジョブ $job の今ある手順より前に、同じ名前の手順が足されているか、今ある手順が変わっています: $now->[0]");
                    last;
                }
                my @a = map { strip_version($_) } code_lines($s->[$i][1]);
                my @b = map { strip_version($_) } code_lines($now->[1]);
                # ジョブの全体では行が残っていても、別の手順に移っていれば、今ある手順は弱まっている
                my @moved = gone_lines(\@a, \@b);
                report("check-changed", $path, "ジョブ $job の今ある手順から、行が別の手順に移っています: $moved[0]") if @moved;
                report("check-changed", $path, "ジョブ $job の今ある手順の中で、行の順番が変わっています: $now->[0]") if !@moved && !in_order(\@a, \@b);
                my %strict = map { strict_form($_) => 1 } lost(\@a, \@b);
                my @in = grep { !/$HARMLESS/ && !defined version_key($_) && !$strict{$_} } lost(\@b, \@a);
                report("check-changed", $path, "ジョブ $job の今ある手順に行が足されています: $in[0]") if @in;
            }
        }
        for (@come) {
            report("key-handling", $path, "鍵か権限を扱う行が足されています: $_") if /$KEY/;
            report("outside", $path, "今は使っていないコンテナのイメージが足されています: $1")
                if /\A(?:-\s+)?["']?(?:image|container)["']?\s*:\s*["']?([^\s"':\@]+)/ && (content($base, $path) // "") !~ /\b(?:image|container)["']?\s*:\s*["']?\Q$1\E(?![\w.\/-])/;
            next unless @old;
            report("check-loosened", $path, "途中で合格として終わる書き方が足されています: $_") if $path !~ $SERVICE && hits($_, $EARLY);
            report("check-loosened", $path, "検査を飛ばすか外す書き方が足されています: $_")
                if $path !~ $SERVICE && (/$LOOSEN/ || /\A(?:-\s+)?if:/);
        }
    }
}

# 名前だけを書いた行。検査から外すものの一覧かもしれない。流すテストの名前と、シェルの制御の語は除く。
# Perl の文は ; で終わるので、Perl では、語をいくつ並べた行も一覧と読む
my $NAME = qr{["']?[\w./*-]+["']?};
sub lists_name {
    my ($l, $path) = @_;
    return 0 if $l =~ m{/tests/test-[\w.-]+["']?,?\z} || $l =~ /\A(?:fi|done|else|esac|do|then|shift|continue|break|return|exit|true|false|cat|wait|echo)\z/;
    return 1 if $l =~ /\A$NAME\s*=>\s*$NAME,?\z/ || $l =~ /\A[\$\@]?\w+\+=\s*\(\s*$NAME[\s)]/;
    return $path =~ /\.pl\z/ ? $l =~ /\A$NAME(?:\s+$NAME)*,?\z/ : $l =~ /\A(?:["'][\w.\/*-]+["']|[\w*-]*[.\/*-][\w.\/*-]*),?\z/;
}

my $FAILS = qr{\b(?:exit|return)\s+["']?[1-9]|::error::|\bdie\b|\bblock\b|"deny"|\bfail\b};
# 続く行を動かさなくする書き方
my $DEAD = qr/\A(?:if|while)\s+(?:false|!\s*(?:true|:))\b|\A(?::|true)\s*<<|\Aexec\s+(?:true|:)/;
# 標準入力かヒアドキュメントの内容を、テスト自身の文として実行する書き方
my $RUNS_INPUT = qr~(?:\A|[;&|({]\s*|\b(?:then|do|else|command|builtin)\s+)(?:(?:\.|source)\s+(?:["']?/(?:dev|proc)/|<\(|[^|;&=<]*<<(?!<))|eval\s.*(?<!<)<<(?!<))~;
# スクリプトが動かす検査と、検査の対象の名前(パス、スクリプト、検査の道具)ごとの、出てくる数。
# 画面に出すだけの行は数えない
sub targets_of {
    my %n;
    for (grep { !/\A(?:echo|printf|print|die|warn)\b/ } @_) {
        $n{$1}++ while m{((?<![\w./*-])(?:[\w.*-]+/)+[\w.*-]+|(?<![\w./*-])[\w-]+\.(?:sh|pl|py|m?js|ya?ml|json|toml)\b|\b(?:gitleaks|shellcheck|actionlint|zizmor|trivy|checkov|tflint|govulncheck|golangci-lint|eslint|vitest|playwright|pinact)\b)}g;
    }
    return \%n;
}

# 行の終わりの \ で続く行を1つにつなぐ
sub joined { my ($text) = @_; $text =~ s/\\\r?\n\s*/ /g if defined $text; return $text }

sub check_script {
    my ($path) = @_;
    return report("check-removed", $path, "スクリプトが消えています") unless defined $tree{$head}{$path};
    return unless defined $tree{$base}{$path};
    my ($file) = $path =~ m{([^/]+)\z};
    report("untested", $path, "テストの無い、検査のスクリプトです") unless tests_with($file);
    my @old = code_lines(joined(content($base, $path)));
    my @new = code_lines(joined(content($head, $path)));
    my @lost = lost(\@old, \@new);
    my @gone = grep { /$FAILS/ } @lost;
    my @come = lost(\@new, \@old);
    my $n = grep { /$FAILS/ } @come;
    report("check-loosened", $path, "失敗か拒否にする行が減っています: $gone[0]") if @gone > $n;
    for (@come) { report("check-loosened", $path, "検査を飛ばすか外す書き方が足されています: $_") if /$LOOSEN/ || hits($_, $SKIP) || /$DEAD/ }
    for (@come) { report("check-loosened", $path, "検査から外すものかもしれない名前が足されています: $_") if lists_name($_, $path) }
    my @decides = grep { /$DECIDES/ && !/\A(?:echo|printf|print|warn)\b/ } @lost;
    report("check-loosened", $path, "何を調べるかを決める行が消えるか変わっています: $decides[0]") if @decides;
    my ($had, $has) = (targets_of(@old), targets_of(@new));
    for (sort keys %$had) { report("check-removed", $path, "検査か、検査の対象の名前が減っています: $_") if $had->{$_} > ($has->{$_} // 0) }
}

# テストの中の、結果を確かめる文。行の終わりの \ で続く行は1つにつなぐ
my $ASSERT = qr/(?:check|expect|assert|ok|is|isnt|like|unlike|fail|case|deny|allow|block|pass|run_case|verify|must|want|t)/;
sub assertions {
    my ($text) = @_;
    $text = "" unless defined $text;
    $text =~ s/\\\r?\n\s*/ /g;
    return grep { /\A$ASSERT\w*\b(?!\s*\(\)|\s*=)/i && !/\Acase\s.*\sin\z/ } code_lines($text);
}

# 確かめに使う関数の中身。名前ごとに、注釈を除いた行をつないだものを返す。
# 同じ名前の関数を後から定義し直す変更も、中身の違いとして見つかる
sub judge_functions {
    my ($text) = @_;
    my (%body, $name, $end);
    for (split /\r?\n/, $text // "") {
        if (!defined $name && /\A(\s*)(?:function\s+)?([\w-]+)\s*\(\)\s*[{(]/) {
            ($name, $end) = ($2, $1);
            $body{$name} .= join "", map { "$_\n" } code_lines($_);
            undef $name if /[})]\s*(?:#.*)?\z/;
            next;
        }
        next unless defined $name;
        $body{$name} .= join "", map { "$_\n" } code_lines($_);
        undef $name if /\A\Q$end\E[})]/;
    }
    delete $body{$_} for grep { !/\A(?:$ASSERT|ng|finish)\w*\z/i && $body{$_} !~ /\b(?:bad|fail\w*|ng)\b/i } keys %body;
    return \%body;
}

# テストの終わりの、合否を終了コードにする行
my $VERDICT = qr/\Afinish_\w+|\bexit\s+["']?(?:\$|[1-9])/;

# ヒアドキュメントの内容を、行ごとの簡単な読み方で除く。引用符と注釈を区別しないので、shell_lines の読み方と両方で比べ、
# どちらかの読み方で見つかった変更を報告する
sub without_heredocs {
    my ($text) = @_;
    my ($out, @wait) = ("");
    for (split /\r?\n/, $text // "") {
        if (@wait) {
            my ($tab, $word) = @{ $wait[0] };
            my $l = $tab ? s/\A\t+//r : $_;
            shift @wait if $l eq $word;
            next;
        }
        $out .= "$_\n";
        next if /\A\s*#/;
        push @wait, [$1, $3] while /(?<!<)<<(?!<)(-?)\s*(["'\\]?)([A-Za-z_]\w*)/g;
    }
    return $out;
}

# 続けてコマンドを書ける予約語
my $RESERVED = qr/(?:then|do|else|elif|if|while|until|time|!|\{)/;
# シェルの文を先頭から読み、行ごとに、行の先頭がどこにあるかを返す。"code" はコマンド、"quote" は前の行から続く
# 引用符か ${ } か (( ))、"body" はヒアドキュメントの内容と終わりの語。
# 引用符、注釈、ビットシフトの << をヒアドキュメントと誤って読むと、続く行を検査から外してしまうので、読み方を1つに
# 決められない書き方と、閉じていない書き方では、推測せずに、2つ目の値としてその行の番号を返す。
# 3つ目の値は、注釈とヒアドキュメントの内容を除き、引用符を \x01 に、空になりうる ${ } と ` ` と (( )) を % に置き換えた文である。
# 0 だけの引用符と、コマンドの名前を囲む引用符は、引用符だけを除く。引用符の中の $( ) の文は、終わりに加える。
# 4つ目の値は、コマンドではないと読んだ部分の、exit と、false か true を使う条件の語を ;; ;; に置き換えた文である。bash がその部分を
# コマンドと読むと文の間違いになるので、bash -n に渡すと、この処理が bash と違う読み方をしたことが分かる。
# 5つ目の値は、コマンドの先頭ごとの、元の文での位置(at)と、3つ目の値での位置(bare)である。
# $( ) と <( ) の中のコマンドは、終わってもテストが続くので入れない。
# 6つ目の値は shell_tree に渡す配列で、3つ目の値から引用符の中の $( ) の文を除き、空の引用符も \x01 にした文と、その1文字ごとの
# 元の文での位置と、注釈を空白に置き換えた元の文と、行をまたぐ $( ) と <( ) の中の文の位置と文である。
# 使い方: shell_lines <シェルの文>
sub shell_lines {
    my ($s) = @_;
    my @at = ("code");
    # wait: 次の改行から内容が始まるヒアドキュメント。word: 語の途中か。start: コマンドの先頭か。cases: 閉じていない case
    my $code = sub { return { kind => "code", open => pos($s), close => $_[0], wait => $_[1] // [], word => 0, start => 1, cases => [], own => !$_[1] } };
    my @stack = $code->("");
    my $skip = sub { push @at, ("quote") x ($_[0] =~ tr/\n//) };
    my $expansion = sub {
        if ($s =~ /\G\$\(\(/gc) { push @stack, { kind => "arith", depth => 0, word => 1 } }
        elsif ($s =~ /\G\$\(/gc) { push @stack, $code->(")") }
        elsif ($s =~ /\G\$\{/gc) {
            $s =~ /\G(?:[!#]?(?:\w+|[\@*#?\$!-]))?/gc;
            # "${x:-'}" の ' は文字で、"${x#'}'}" の ' は引用符である。
            # quoted が 2 の、引用符か (( )) の中で入れ子にした ${ } では、' の読み方を決めない
            push @stack, { kind => "param", index => 0, quoted => { code => 0, quote => 1, arith => 2 }->{ $stack[-1]{kind} } // ($stack[-1]{quoted} && 2), trims => scalar $s =~ /\G[#%\/^,]/ };
        }
        elsif ($s =~ /\G(`(?:[^`\\]|\\.)*`)/gcs) { $skip->($1); @{ $stack[-1] }{qw(word start)} = (1, 0) }
        else { return 0 }
        return 1;
    };
    pos($s) = 0;
    my ($bare, $from, $quoted_from, $in_word) = ("");
    my ($plain, @plain_at, @notes, @inside) = ("");
    my $keep = sub {
        my ($text, $start) = @_;
        $bare .= $text;
        my $read = pos($s) - $start;
        $text = "\x01" if $text eq "" && substr($s, $start, $read) =~ /\A\$?["']/;
        $plain .= $text;
        push @plain_at, map { $start + ($read == length $text ? $_ : 0) } 0 .. length($text) - 1;
    };
    my $quote = sub {
        my $in = $_[0] =~ /\A\$?(["'])(\w*)\1\z/ ? $2 : return $_[0] =~ /\A(?:\$[{(]|[`(])/ ? "%" : "\x01";
        return $in if $in =~ /\A0*\z/;
        # コマンドの名前の前には、代入とリダイレクトも書ける
        my $before = qr/(?:\w+=\S*\s+|\d*[<>]&-\s*|\d*[<>]+&?\s*[^\s<>]+\s+)*/;
        return substr($bare, -200) =~ /(?:\A|[\n;&|(){!]\s*|\b(?:then|do|else|elif|if|while|until|time|(?:command|builtin)(?:\s+-\w+)*)\s+)$before(?:\$\d|[\w%])*\z/ ? $in : "\x01";
    };
    my ($last, $last_code, $last_word, @hidden, @nested, @commands) = (0, 1, 0);
    my $flush = sub {
        my $token = substr($s, $last, pos($s) - $last);
        if (!$last_code || $token =~ /\A(?:\$?'|`|\n)/ || (!$last_word && $token =~ /\A#/)) {
            push @hidden, [$last + $-[0], $+[0] - $-[0]] while $token =~ /\b(?:exit|false|true|if|while|until)\b/g;
        }
        ($last, $last_code, $last_word) = (pos($s), $stack[-1]{kind} eq "code", $stack[-1]{word});
        my $outside = !grep { $_->{kind} ne "code" } @stack;
        if (defined $from && !$outside) { $quoted_from = $from }
        elsif (defined $from || ($outside && defined $quoted_from)) {
            my $token = substr($s, $from // $quoted_from, pos($s) - ($from // $quoted_from));
            my $note = defined $from && !$in_word && $token =~ /\A#/;
            push @notes, [$from, length $token] if $note;
            $keep->(!defined $from || $token =~ /\A(?:\$?'|`)/ ? $quote->($token)
                : $token =~ /\A\n/ ? "\n"
                : $token =~ /\A\\(.)/s ? ($1 =~ tr/\n// ? "" : $1 =~ tr/A-Za-z0-9_// ? $1 : "\x01")
                : $note ? "" : $token, $from // $quoted_from);
            push @nested, [$quoted_from, length $token] if !defined $from && $token =~ /\$\(/;
            undef $quoted_from;
        }
        ($from, $in_word) = $outside ? (pos($s), $stack[-1]{word}) : ();
    };
    my $done;
    READ: while (!($done = pos($s) == length $s)) {
        $flush->();
        last READ if $s =~ /\G\$(?:\[|\{[ \t\n|])/;
        my $f = $stack[-1];
        # $${ の2つ目の $ は、${ の始まりではない
        if ($s =~ /\G\$\$/gc) { @$f{qw(word start)} = (1, 0); next }
        if ($f->{kind} ne "code") {
            next if $s =~ /\G(\\.)/gcs && do { $skip->($1); 1 };
            next if $s =~ /\G\n/gc && push @at, "quote";
            next if $expansion->();
            if ($s =~ /\G"/gc) {
                if ($f->{kind} ne "quote") { push @stack, { kind => "quote" }; next }
                pop @stack;
                @{ $stack[-1] }{qw(word start)} = (1, 0);
            } elsif ($f->{kind} eq "quote") {
                $s =~ /\G(?:[^"\\\$`\n]+|\$)/gc or last READ;
            } elsif ($f->{kind} eq "arith") {
                if ($s =~ /\G\(/gc) { $f->{depth}++ }
                elsif ($f->{depth} && $s =~ /\G\)/gc) { $f->{depth}-- }
                elsif ($s =~ /\G\)\)/gc) { pop @stack; @{ $stack[-1] }{qw(word start)} = ($f->{word}, !$f->{word}) }
                else { $s =~ /\G(?:[^()"'\\\$`\n]+|\$)/gc or last READ }
            } else {
                if ($s =~ /\G(?=\$')/) {
                    last READ if $f->{index} || $f->{quoted} == 2 || ($f->{quoted} && !$f->{trims});
                    $s =~ /\G(\$'(?:[^'\\]|\\.)*')/gcs or last READ;
                    $skip->($1);
                }
                elsif ($s =~ /\G\[/gc) { $f->{index}++ }
                elsif ($f->{index} && $s =~ /\G\]/gc) { $f->{trims} = $s =~ /\G[#%\/^,]/ unless --$f->{index} }
                elsif ($s =~ /\G\}/gc) { pop @stack; @{ $stack[-1] }{qw(word start)} = (1, 0) }
                elsif ($s =~ /\G'/gc) {
                    last READ if $f->{quoted} == 2 || ($f->{quoted} && $f->{index});
                    next if $f->{quoted} && !$f->{trims};
                    $s =~ /\G([^']*)'/gc or last READ;
                    $skip->($1);
                }
                else { $s =~ /\G(?:[^\[\]}"'\\\$`\n]+|[\$\]])/gc or last READ }
            }
            next;
        }
        my $case = $f->{cases}[-1] // "";
        if ($f->{start} && !$f->{word} && !$f->{array} && !$f->{cond} && $case !~ /\A(?:in|pattern)\z/
            && $s =~ /\G(?![ \t\n#;&|)]|\((?!\()|\\\n|\z)/ && substr($bare, -20) !~ /[<>]&?[ \t]*\z/ && !grep { $_->{own} } @stack[1 .. $#stack]) {
            push @commands, { at => pos $s, bare => length $bare };
        }
        if ($s =~ /\G\\\n/gc) { push @at, "code"; next }
        if ($s =~ /\G\n/gc) {
            @$f{qw(word start)} = (0, 1);
            push @at, "code";
            while (my $h = shift @{ $f->{wait} }) {
                my ($line, $found) = ("", 0);
                $at[-1] = "body";
                while (!$found && pos($s) < length $s) {
                    $s =~ /\G([^\n]*)(\n?)/gc;
                    $line .= $1;
                    push @at, "body" if $2;
                    # 終わりの語を引用符で囲んでいないと、行の終わりの \ で次の行とつながる
                    next if $2 && !$h->{raw} && $line =~ /(?<!\\)(?:\\\\)*\\\z/ && chop $line;
                    $line =~ s/\A\t+// if $h->{tab};
                    $found = $line eq $h->{end};
                    # $( ) の中では、bash は、終わりの語で始まり ) を含む行でも、ヒアドキュメントを終える
                    last READ if (grep { $_->{own} } @stack[1 .. $#stack]) && $line =~ /\A\Q$h->{end}\E.*\)/;
                    $line = "";
                }
                last READ unless $found;
                $at[-1] = "code" if substr($s, pos($s) - 1, 1) eq "\n";
            }
            next;
        }
        if ($s =~ /\G[ \t]+/gc) { $f->{word} = 0; next }
        next if !$f->{word} && $s =~ /\G#[^\n]*/gc;
        # a[1<<2]=x の << はビットシフトである
        if (!$f->{word} && $s =~ /\G[A-Za-z_]\w*\[/) {
            last READ unless $s =~ /\G\w*(\[(?:[^\[\]\n]++|(?1))*+\])/ && $1 !~ /<</;
        }
        if ($s =~ /\G\\./gc) { @$f{qw(word start)} = (1, 0); next }
        if ($s =~ /\G('[^']*'|\$'(?:[^'\\]|\\.)*')/gcs) { $skip->($1); @$f{qw(word start)} = (1, 0); next }
        if ($s =~ /\G\$?"/gc) { push @stack, { kind => "quote" }; next }
        next if $expansion->();
        if (!$f->{word} && $s =~ /\G\(\(/gc) { push @stack, { kind => "arith", depth => 0, word => 0 }; next }
        # !( は、extglob が有効ならパターンで、無効なら ! と ( である。実行中に変わるので、読み方を決めない
        last READ if !$f->{word} && $s =~ /\G!(?:\\\n)*\(/;
        # @((a|b)) のようなパターンと a=(( のほかで、語のすぐあとに書いた (( は、計算式か2つの ( かを区別できない
        last READ if $s =~ /\G(?<![\@?*+!=])\(\(/;
        if ($s =~ /\G<<</gc) { $f->{word} = 0; next }
        if ($s =~ /\G<<(-?)[ \t]*/gc) {
            my %h = (tab => $1, end => "", raw => 0);
            last READ if $f->{array} || $f->{cond} || $s !~ /\G[^ \t\n#\$`()<>;&|]/;
            while ($s =~ /\G(?:'([^'\n]*)'|"([^"\\\$`\n]*)"|\\([^\n])|([^ \t\n\\'"\$`()<>;&|]+))/gc) {
                $h{end} .= $1 // $2 // $3 // $4;
                $h{raw} ||= !defined $4;
            }
            last READ if $s =~ /\G[\\'"\$`]/;
            push @{ $f->{wait} }, \%h;
            $f->{word} = 0;
            next;
        }
        if ($s =~ /\G[<>]\(/gc) { push @stack, $code->(")"); next }
        if ($s =~ /\G[<>](?:&-)?/gc) { $f->{word} = 0; next }
        if ($s =~ /\G\(/gc) {
            next if $case eq "pattern" && !$f->{word};
            push @stack, { %{ $code->(")", $f->{wait}) }, array => scalar $s =~ /\G(?<==\()/, cond => $f->{cond} };
            next;
        }
        if ($s =~ /\G\)/gc) {
            if ($case eq "pattern") { $f->{cases}[-1] = "body" }
            else {
                last READ if $f->{close} ne ")" || @{ $f->{cases} } || ($f->{own} && @{ $f->{wait} });
                pop @stack;
                push @inside, [$f->{open}, substr($s, $f->{open}, pos($s) - 1 - $f->{open})] if $f->{own} && substr($s, $f->{open}, pos($s) - $f->{open}) =~ /\n/;
                $f->{own} and $stack[-1]{word} = 1 and $stack[-1]{start} = 0;
                next if $f->{own};
                $f = $stack[-1];
            }
            @$f{qw(word start)} = (0, 1);
            next;
        }
        if ($s =~ /\G;[;&]+/gc) {
            last READ if $case ne "body";
            $f->{cases}[-1] = "pattern";
            @$f{qw(word start)} = (0, 1);
            next;
        }
        if ($s =~ /\G[;&|]/gc) { @$f{qw(word start)} = (0, 1); next }
        $s =~ /\G(\$|[^ \t\n\\'"\$`()<>;&|]+)/gc or last READ;
        my $w = $1;
        $w = "" if $f->{word} || $s !~ /\G(?:[ \t\n;&|()<>]|\z)/;
        $f->{word} = !($f->{start} && $s =~ /\G\(/ && $w =~ /\A(?:$RESERVED|for)\z/);
        if ($case eq "in" && $w eq "in") { $f->{cases}[-1] = "pattern" }
        elsif ($w eq "esac" && ($case eq "pattern" || $case && $f->{start})) { pop @{ $f->{cases} } }
        elsif ($case ne "pattern" && $f->{start}) {
            next if $w =~ /\A$RESERVED\z/;
            push @{ $f->{cases} }, "in" if $w eq "case";
            $f->{cond} = 1 if $w eq "[[";
        }
        $f->{cond} = 0 if $w eq "]]";
        $f->{start} = 0;
    }
    my $rest = !$done || @stack > 1 || @{ $stack[0]{wait} } || @{ $stack[0]{cases} };
    $flush->();
    my ($blank, $probe) = ($s, $s);
    for (reverse @hidden) {
        substr($blank, $_->[0], $_->[1]) = " " x $_->[1];
        substr($probe, $_->[0], $_->[1]) = " ;; ;; ";
    }
    my $clean = $s;
    substr($clean, $_->[0], $_->[1]) = " " x $_->[1] for @notes;
    $bare .= "\n" . substr($blank, $_->[0], $_->[1]) for @nested;
    return (\@at, $rest ? scalar @at : 0, $bare, $probe, \@commands, [$plain, \@plain_at, $clean, \@inside]);
}

# bash がシェルの文として読めないか、bash と違う読み方をしうる最初の行の番号を返す。無ければ 0 を返す。
# UTF-8 でないバイトは、content が別々のバイトを同じ文字に置き換え、NUL などの制御文字は、bash が読み飛ばすことがある。
# bash -n は、文を実行せずに読むだけである。
# bash は、$( ) の中に文の間違いがあると、次の行から読み直して実行を続けるので、ヒアドキュメントの内容まで実行する
sub syntax_error {
    my ($id) = @_;
    my $n = 0;
    for (split /\n/, git("cat-file", "blob", $id)) {
        $n++;
        return $n if /[^\t\x20-\x7e\x80-\xff]/ || !eval { Encode::decode("UTF-8", $_, Encode::FB_CROAK | Encode::LEAVE_SRC); 1 };
    }
    return parse_error(git("cat-file", "blob", $id));
}

sub parse_error {
    my $file = File::Temp->new(TEMPLATE => "kp-XXXXXXXX", TMPDIR => 1);
    binmode $file;
    print $file $_[0];
    close $file;
    (my $path = $file->filename) =~ tr{\\}{/};
    my $out = `LC_ALL=C bash -n '$path' 2>&1`;
    return 0 if $out eq "" && $? == 0;
    return $out =~ /\bline (\d+)/ ? $1 : 1;
}

# 今あるテストの行をヒアドキュメントか引用符の中に入れて実行されなくする変更を検出するために、コマンドから始まる行だけの文を返す。
# 2つ目の値は shell_lines の3つ目の値、3つ目の値は読み取れなかった行の番号(無ければ 0)、4つ目の値は shell_lines の5つ目の値、
# 5つ目の値は shell_tree の木(読み取れなかったときは無し)である。
# 読み取れなかったときは、2つ目の値に読み取れたところまでを入れる
sub test_lines {
    my ($commit, $path) = @_;
    my $text = content($commit, $path);
    # シェルでないテストでは、終わりの語まであるヒアドキュメントだけを除く
    return ($text =~ s/^(.*(?<!<)<<(?!<)[-~]?[ \t]*["'\\]?([A-Za-z_]\w*).*\n)(?:.*\n)*?[ \t]*\2\r?(?:\n|\z)/$1/gmr, "", 0, []) unless $path =~ /\.sh\z/;
    my ($at, $stuck, $bare, $probe, $commands, $map) = shell_lines($text);
    $stuck ||= syntax_error($tree{$commit}{$path}) || ($probe ne $text && parse_error(Encode::encode("UTF-8", $probe)));
    my $tree = $stuck || shell_tree($map);
    return ($text, $bare, $tree, $commands) unless ref $tree;
    my @l = split /\n/, $text, -1;
    return (join("\n", map { $l[$_] } grep { $at->[$_] eq "code" } 0 .. $#l), $bare, 0, $commands, $tree);
}

# テストを合格にして終わる exit と、続く行を実行しなくする条件。0 のほかの数か変数を渡す exit は除く。
# bash は、256 で割った余りを終了コードにするので、255 までの数だけを除く。
# 行をまたいで書いたものも読む。使い方: stops_test <shell_lines の3つ目の値>
sub stops_test {
    my ($bare) = @_;
    my $exit = qr/exit(?![\w.\/:=-])(?![ \t]+(?:0*(?:[1-9]\d?|1\d\d|2[0-4]\d|25[0-5])(?=[\s;&|)]|\z)|[\$\x01%]))[^\n;]{0,20}/;
    my $never = qr/(?:(?:if|while)[\s({]+(?:false|!\s*(?:true|:))|until[\s({]+(?:true|:))(?![\w.\/-])/;
    return map { tr/\x01/Q/r =~ s/\s+/ /gr } $bare =~ /(?:(?<![\w.\/\$:=-])|(?<=[<>]&-)|(?<=\$\d))($exit|$never)/g;
}

# 条件のうしろにつないだ exit 0 と、終わりの合否を上書きする trap。引用符の中は、テストが作る偽のコマンドなので見ない
sub exits_early {
    my ($l) = @_;
    return 1 if $l =~ /\Atrap\b.*\bexit\b(?!\s+["']?(?:\$|[1-9]))/;
    $l =~ s/"0"|'0'/0/g;
    $l =~ s/'[^']*'|"(?:\\.|[^"\\])*"/Q/g;
    return $l =~ /(?:[;&|{(]|\bthen|\bdo|\belse)\s*exit(?:\s+0)?\s*(?:[;})]|\z|#)/;
}

# シェルの文を、コマンドと、if や関数などの構文の木にする。読めない書き方では、木の代わりに行の番号を返す。
# 木は、改行か ; で区切った文の配列である。文は { from => 元の文での位置, parts => [&& などの記号か、コマンドか、構文] } で、
# 構文の heads は条件や case の枝のパターン、bodies は heads ごとの、中に並べた文である。
# 使い方: shell_tree <shell_lines の6つ目の値>
sub shell_tree {
    my ($bare, $at, $clean, $inside) = @{ $_[0] };
    # 日本語を含む文字列は、位置を指定して読むたびに先頭から数え直されて遅いので、1文字が1バイトの文字列と、文字の配列にする
    $bare =~ s/[^\x00-\x7f]/\x02/g;
    utf8::downgrade($bare);
    my @chars = split //, $clean;
    my $slice = sub { return join "", @chars[$_[0] .. $_[1] - 1] };
    my @inside = sort { $a->[0] <=> $b->[0] } @$inside;
    my ($i, $n) = (0, length $bare);
    my $src = sub { return $_[0] >= $n ? scalar @chars : $at->[$_[0]] };
    # 使い方: $raw->(<始め>, <終わり>, <行の終わりの \ で続く行をつなぐ文字。省くと空白>)
    my $raw = sub {
        my $t = $slice->($src->($_[0]), $src->($_[1]));
        my $join = $_[2] // " ";
        $t =~ s/\\\n/$join/g;
        $t =~ s/[ \t]+/ /g;
        $t =~ s/^ | $//mg;
        return $t =~ s/\n+/\n/gr =~ s/\A\n|\n\z//gr;
    };
    my $bad = sub { die { line => 1 + ($slice->(0, $src->($i)) =~ tr/\n//) } };
    # 同じ正規表現を読むたびに作り直すと遅いので、1回だけ作る
    my %re;
    my $sees = sub { my $re = $re{ $_[0] } //= qr/\G(?:$_[0])/; pos($bare) = $i; return $bare =~ $re };
    my $next = sub { my $re = $re{ $_[0] } //= qr/\G(?:$_[0])/; pos($bare) = $i; return 0 unless $bare =~ /$re/gc; $i = pos $bare; return 1 };
    # 行をまたぐ $( ) と <( ) の中の文を、外側のものだけ木にする。使い方: $kids->(<始め>, <終わり>)
    my $kids = sub {
        my ($from, $to) = map { $src->($_) } @_;
        my ($end, @trees) = (0);
        for (@inside) {
            next if $_->[0] < $from || $_->[0] >= $to || $_->[0] < $end;
            $end = $_->[0] + length $_->[1];
            my (undef, $stuck, undef, undef, undef, $map) = shell_lines($_->[1]);
            my $tree = $stuck || shell_tree($map);
            ref $tree or $bad->();
            push @trees, $tree;
        }
        return @trees;
    };
    my ($list, $command);
    my $lines = sub {
        my @b;
        while ($next->('[ \t]+') || $sees->('\n')) {
            next unless $next->('\n');
            my $body = $raw->($i - 1, $i);
            push @b, { from => $src->($i - 1), parts => [{ type => "heredoc", heads => [$body], bodies => [], tail => "" }] } if $body =~ /\S/;
        }
        return @b;
    };
    # ヒアドキュメントの内容を、それを読むコマンドの文に加える。使い方: $attach->(<文の配列>, <$lines の値>)
    my $attach = sub {
        my ($nodes, @docs) = @_;
        return push @$nodes, @docs unless @$nodes;
        push @{ $nodes->[-1]{parts} }, map { @{ $_->{parts} } } @docs;
    };
    my $inner = sub { my $b = $list->('\)'); $next->('\)') or $bad->(); return $b };
    # 語かリダイレクトを1つ読む
    my $word = sub {
        $next->('[ \t]+');
        my $from = $i;
        while ($i < $n) {
            if ($next->('\$\(|[<>]\(')) { $inner->() }
            elsif ($next->('(?:&>>?|[<>]+[&|]?)[ \t]*|[^\s;&|()<>\$]+|\$')) { next }
            elsif ($i > $from && $sees->('(?<=[=?*+\@!])\(')) {
                my $depth = 0;
                do {
                    if ($next->('\$\(|[<>]\(')) { $inner->() }
                    elsif ($next->('\(')) { $depth++ }
                    elsif ($next->('\)')) { $depth-- }
                    else { $next->('[^()]') or $bad->() }
                } while $depth;
            }
            else { last }
        }
        return $i > $from;
    };
    # 引用符で囲んでいない予約語を返す
    my $keyword = sub {
        $next->('[ \t]+');
        pos($bare) = $i;
        return "" unless $bare =~ /\G([a-z]+|[{}!]|\[\[)(?=[\s;&|()<>]|\z)/;
        my $s = $src->($i);
        return $slice->($s, $s + length($1) > @chars ? scalar @chars : $s + length $1) eq $1 ? $1 : "";
    };
    my $want = sub { $keyword->() eq $_[0] or $bad->(); $i += length $_[0] };
    my $until = sub { my $b = $list->($_[0]); $want->($_[0]); return $b };
    my $compound = sub {
        my $from = $i;
        1 while $next->('[ \t]+') || ($sees->('(?:\d+|\{\w+\})?(?:&>|[<>])') && $word->());
        return { type => shift, heads => $_[0], bodies => $_[1], tail => $raw->($from, $i) };
    };
    $command = sub {
        my $w = $keyword->();
        my $from = $i;
        if ($w eq "if") {
            my (@heads, @bodies);
            do {
                $i += length $w;
                push @heads, $until->("then");
                push @bodies, $list->("elif", "else", "fi");
                $w = $keyword->();
            } while $w eq "elif";
            if ($w eq "else") { $want->("else"); push @heads, "else"; push @bodies, $list->("fi") }
            $want->("fi");
            return $compound->("if", \@heads, \@bodies);
        }
        if ($w eq "while" || $w eq "until") {
            $i += 5;
            my $head = $until->("do");
            return $compound->($w, [$head], [$until->("done")]);
        }
        if ($w eq "for" || $w eq "select") {
            1 while $word->();
            $next->('[ \t]*;');
            $lines->();
            # 試す入力の一覧には、行を足してよい
            my $head = $raw->($from, $i, "\n");
            my @kids = $kids->($from, $i);
            $want->("do");
            return $compound->($w, [$head], [$until->("done"), @kids]);
        }
        if ($w eq "case") {
            $i += 4;
            $word->() or $bad->();
            $lines->();
            my @heads = $raw->($from, $i);
            my @bodies = [];
            $want->("in");
            while ($attach->($bodies[-1], $lines->()), $keyword->() ne "esac") {
                $next->('\(');
                my $p = $i;
                do { $word->() or $bad->(); $next->('[ \t]+') } while $next->('\|');
                my $arm = $raw->($p, $i);
                $next->('\)') or $bad->();
                push @bodies, $list->("esac", ';[;&]+');
                pos($bare) = $i;
                push @heads, "$arm) " . ($bare =~ /\G(;[;&]+)/ ? $1 : ";;");
                $next->(';[;&]+');
            }
            $want->("esac");
            return $compound->("case", \@heads, \@bodies);
        }
        if ($w eq "{") { $i++; return $compound->("{", [""], [$until->("}")]) }
        if ($next->('\(')) { return $compound->("(", [""], [$inner->()]) }
        if ($w eq "[[") {
            until ($next->('\]\](?=[\s;&|)]|\z)')) { $next->('\$\(|[<>]\(') ? $inner->() : $next->('[\s\S]') || $bad->() }
            1 while $word->();
            return { type => "[[", heads => [$raw->($from, $i)], bodies => [], tail => "" };
        }
        $bad->() if $w =~ /\A(?:then|do|done|fi|else|elif|esac|\})\z/;
        if ($w eq "function" || $sees->('[^\s;&|()<>\$]*[^\s;&|()<>\$=][ \t]*\([ \t]*\)')) {
            $i += 8 if $w eq "function";
            $next->('[ \t]+');
            pos($bare) = $i;
            $bare =~ /\G([^\s;&|()<>]+)[ \t]*(?:\([ \t]*\))?/gc or $bad->();
            my $name = $raw->($-[1], $+[1]);
            $i = pos $bare;
            $lines->();
            return { type => "function", heads => [$name], bodies => [[{ from => $src->($from), parts => [$command->()] }]], tail => "" };
        }
        1 while $word->();
        $i > $from or $bad->();
        # 行をまたぐ $( ) と <( ) の中の引用符は、中の文の木で比べる
        my $outer = $slice->($src->($from), $src->($i));
        for (@inside) {
            my $at = $_->[0] - $src->($from);
            substr($outer, $at, length $_->[1]) = " " x length $_->[1] if $at >= 0 && $at + length $_->[1] <= length $outer;
        }
        return { type => "", heads => [$raw->($from, $i)], bodies => [$kids->($from, $i)], tail => "", quoted => [quoted($outer)] };
    };
    $list = sub {
        my %stop = map { $_ => 1 } @_;
        my $re = join "|", grep { /\\|\[/ } @_;
        my @nodes;
        while (1) {
            $attach->(\@nodes, $lines->());
            if ($i >= $n) { $bad->() if @_; return \@nodes }
            return \@nodes if ($re ne "" && $sees->($re)) || $stop{ $keyword->() };
            my ($from, @parts) = $i;
            while (1) {
                my $w = $keyword->();
                if ($w eq "!" || $w eq "time") { push @parts, $w; $i += length $w; next }
                push @parts, $command->();
                $next->('[ \t]+');
                pos($bare) = $i;
                last unless $bare =~ /\G(&&|\|\||\|&|\||&(?!>))/;
                push @parts, $1;
                $i += length $1;
                last if $parts[-1] eq "&";
                push @parts, map { @{ $_->{parts} } } $lines->();
            }
            push @nodes, { from => $src->($from), parts => \@parts };
            $parts[-1] eq "&" || $next->('[ \t]*;(?![;&])') || $sees->('[ \t]*(?:[\n)]|;[;&]|\z)') || $bad->();
        }
    };
    my $tree = eval { $list->() };
    return $tree if $tree;
    die $@ unless ref $@;
    return $@->{line};
}

# 前の木の文が、後の木の同じ構文の中に、同じ順番ですべてあるかを調べ、無い文があれば、その文の位置を返す。
# 後の木で文が増えていてもよいのは、bodies の中だけである。
# 引用符とヒアドキュメントの中などの、行をまたぐ文字列には、行が増えていてもよい。
# 使い方: misplaced <前の木> <後の木>
sub misplaced {
    my ($old, $new) = @_;
    my $k = 0;
    for my $o (@$old) {
        my $deep;
        while (1) {
            return $deep // $o->{from} if $k >= @$new;
            last if same_statement($o, $new->[$k++], \$deep);
        }
    }
    return undef;
}

# 使い方: same_statement <前の文> <後の文> <無い文の位置を入れる変数の参照>
sub same_statement {
    my ($o, $n, $deep) = @_;
    my ($p, $q) = ($o->{parts}, $n->{parts});
    return 0 if @$p != @$q;
    for my $j (0 .. $#$p) {
        my ($x, $y) = ($p->[$j], $q->[$j]);
        return 0 if ref $x ne ref $y;
        if (!ref $x) { return 0 if $x ne $y; next }
        return 0 if $x->{type} ne $y->{type} || $x->{tail} ne $y->{tail};
        if ($x->{type} eq "case") { return 0 unless same_arms($x, $y, $deep); next }
        # 今ある枝のあとに枝が増えても、今ある枝の文は同じ条件で実行される
        for my $b (0 .. $#{ $x->{heads} }) {
            my ($s, $t) = map { $_->{heads}[$b] // "" } $x, $y;
            return 0 unless ref $s ? ref $t && @$s == @$t && !defined misplaced($s, $t)
                : $s eq $t || ($x->{type} =~ /\A(?:for|heredoc|)\z/ && !lost([code_lines($s)], [code_lines($t)])
                    # 今ある1行の文が、行をまたぐ引用符の中に入っていれば、同じ文ではない
                    && ($x->{type} ne "" || ($s =~ /\n/ && (split /\n/, $s)[0] eq (split /\n/, $t)[0]))
                    && ($x->{type} eq "for" || same_scripts($x->{type} eq "" ? ($x->{quoted}, $y->{quoted}, $s =~ /\A\w+\+?=\(/) : ([$s], [$t]))));
        }
        for my $b (0 .. $#{ $x->{bodies} }) {
            my $at = misplaced($x->{bodies}[$b], $y->{bodies}[$b]);
            next unless defined $at;
            # $( ) の中の文の位置は、その中での位置なので使わない
            $$deep //= $at if $x->{type} ne "";
            return 0;
        }
    }
    return 1;
}

# 引用符で囲んだ文字列の内容を、前から順に返す。使い方: quoted <シェルの文>
sub quoted {
    my ($s) = @_;
    my @out;
    while ($s =~ /\G(?:\\.|\$'((?:\\.|[^'\\])*)'|'([^']*)'|"((?:\\.|[^"\\])*)"|[^'"\\\$]+|.)/gs) {
        push @out, $1 // $2 // $3 =~ s/\\([\$`"\\])/$1/gr if defined $1 || defined $2 || defined $3;
    }
    return @out;
}

# 引用符とヒアドキュメントの内容は、bash -c などがシェルの文として実行することがある。どのコマンドが実行するかを一覧に
# しないために、シェルの文として読める内容は、すべて木で比べる。
# 使い方: same_scripts <前の内容の配列> <後の内容の配列> <内容が増えてよい配列の代入か>
sub same_scripts {
    my ($old, $new, $list) = @_;
    return 0 if !$list && @$old != @$new;
    my $k = 0;
    for my $j (0 .. $#$old) {
        next if !$list && $old->[$j] !~ /\n/;
        $k = $j unless $list;
        while (1) {
            return 0 if $k > $#$new;
            my ($s, $t) = ($old->[$j], $new->[$k++]);
            last if $s eq $t;
            my ($x, $y) = map { my (undef, $stuck, undef, undef, undef, $map) = shell_lines($_); $stuck || shell_tree($map) } $s, $t;
            last if $s =~ /\n/ && (!ref $x || (ref $y && !defined misplaced($x, $y)));
            return 0 unless $list;
        }
    }
    return 1;
}

# case の今ある枝が、後の case に同じ順番であり、間に増えた枝が、続く今ある枝の代わりに選ばれないかを調べる。
# 使い方: same_arms <前の case> <後の case> <無い文の位置を入れる変数の参照>
sub same_arms {
    my ($x, $y, $deep) = @_;
    return 0 if $x->{heads}[0] ne $y->{heads}[0];
    my $k = 1;
    for my $j (1 .. $#{ $x->{heads} }) {
        while (1) {
            return 0 if $k > $#{ $y->{heads} };
            if ($x->{heads}[$j] eq $y->{heads}[$k]) {
                my $at = misplaced($x->{bodies}[$j], $y->{bodies}[$k]);
                $k++, last unless defined $at;
                $$deep //= $at;
            }
            return 0 if hides_arm($y->{heads}[$k], $y->{bodies}[$k], @{ $x->{heads} }[$j .. $#{ $x->{heads} }]);
            $k++;
        }
    }
    return 1;
}

# 増えた枝が、続く今ある枝の代わりに選ばれて、確認を実行しなくするか。何もしない枝と、値を読み取れないパターンの枝は、
# 選ばれるものとして扱う。使い方: hides_arm <増えた枝のパターン> <増えた枝の文> <続く今ある枝のパターン>...
sub hides_arm {
    my ($head, $body, @later) = @_;
    my $patterns = sub { return map { s/\A\s+|\s+\z//gr } split /\|/, $_[0] =~ s/\) ;[;&]+\z//r =~ s/["'\\]//gr };
    return 1 unless grep { my $p = [grep { !ref $_ || $_->{type} ne "heredoc" } @{ $_->{parts} }]; @$p > 1 || !ref $p->[0] || $p->[0]{type} ne "" || $p->[0]{heads}[0] !~ /\A(?::|true|continue|break|return)(?=\s|\z)/ } @$body;
    for my $p ($patterns->($head)) {
        # [ ] の中の、文字の種類の名前([:alpha:] など)と、先頭の ] も1文字のパターンとして読む
        my @tokens = $p =~ /(\[[!^]?\]?(?:\[([:.=]).*?\g{-1}\]|[^\]])*\]|.)/gs;
        @tokens = @tokens[grep { $_ % 2 == 0 } 0 .. $#tokens];
        return 1 if $p =~ /[\$`(]/ || $p !~ /[^*?]/ || grep { $_ eq "[" } @tokens;
        my $glob = join "", map { $_ eq "*" ? ".*" : /\A(?:\?|\[.)/s ? "." : quotemeta } @tokens;
        return 1 if grep { $_ ne "*" && /\A$glob\z/s } map { $patterns->($_) } @later;
    }
    return 0;
}

# 丸括弧の外で実行されるコマンド。|| のうしろは、準備に失敗したときにテストを止める書き方なので除く
sub commands_of {
    my ($tree) = @_;
    my @out;
    for my $s (@$tree) {
        my $p = $s->{parts};
        for my $j (0 .. $#$p) {
            my $x = $p->[$j];
            next if !ref $x || $x->{type} =~ m{\A(?:\(|heredoc|\[\[)\z} || ($j && !ref $p->[$j - 1] && $p->[$j - 1] eq "||");
            push @out, $x->{type} eq "" ? $x->{heads}[0] : map { ref $_ ? commands_of($_) : () } @{ $x->{heads} }, @{ $x->{bodies} };
        }
    }
    return @out;
}

# 変数か 0 を渡す exit を実行する関数の名前を返す。使い方: enders <木>...
sub enders {
    my (%calls, %ends);
    my @todo = map { @$_ } @_;
    for (map { grep { ref $_ && $_->{type} eq "function" } @{ $_->{parts} } } @todo) {
        push @{ $calls{ $_->{heads}[0] } }, map { command_words($_) } commands_of($_->{bodies}[0]);
    }
    my $found = 1;
    while ($found) {
        $found = 0;
        for my $name (grep { !$ends{$_} } keys %calls) {
            $found = $ends{$name} = 1 if grep { /\Aexit(?:\s*\z|\s+(?:\$|0+(?:\s|\z)))/ || (/\A([^\s]+)/ && $ends{$1}) } @{ $calls{$name} };
        }
    }
    return %ends;
}

# コマンドの前の代入と command と、引用符を除く
sub command_words { return $_[0] =~ s{["'\\]}{}gr =~ s{\A(?:\w+=\S*\s+|(?:command|builtin)\s+(?:-\S*\s+)*)+}{}r }

# 足したコマンドのうち、今あるテストを終わらせる関数を呼んで、続く確認を実行しなくするものを返す。
# 使い方: ends_test <前の木> <後の木> <テストが読み込む共通の処理の木>...
sub ends_test {
    my ($old, $new, @libs) = @_;
    my %ends = enders($old, @libs);
    my @c = map { [map { command_words($_) } commands_of($_)] } $old, $new;
    return grep { /\A(\S+)/ && $ends{$1} } lost($c[1], $c[0]);
}

# 丸括弧の始まりから、対応する終わりまで
my $PAREN;
$PAREN = qr/\((?:[^()]++|(??{ $PAREN }))*+\)/;
# コマンドの名前の前に書ける、代入とリダイレクト
my $PREFIX = qr/(?:(?:[A-Za-z_]\w*(?:\[[^\]\n]*\])?\+?=(?:[^\s;&|()<>]|$PAREN)*+|(?:\d*|&)[<>]{1,3}[-|]?(?:&-|&?[ \t]*(?:[^\s;&|()<>]|$PAREN)++))(?=[\s;&|)]|\z)[ \t]*)*+/;
my $DEFINES = qr/\A(?:function[ \t]+([^\s;&|()<>]+)|([^\s;&|()<>\$%]+)[ \t]*\(\))/;
my $INLINE = qr/\Afunction[ \t]+[^\s;&|()<>]+[ \t]+\{/;

# テストが読み込む、同じフォルダの共通の処理の、変更前の文。使い方: libraries <テストのパス>
sub libraries {
    my ($path) = @_;
    return map { content($base, $path =~ s{[^/]*\z}{$_}r) // () } content($base, $path) =~ m{^[ \t]*(?:\.|source)[ \t].*/(lib-[\w.-]+)"}mg;
}

# テストの合否と、実行する場合を決める変数の名前に当てはまる正規表現。使い方: verdict_names <テストのパス>
sub verdict_names {
    my ($path) = @_;
    my $text = content($base, $path);
    # FAILED、CASE、RAN は、lib-test.sh の finish_tests が読む
    my %n = map { $_ => 1 } qw(FAILED CASE RAN);
    # 合否は、テストか、テストが読み込む共通の処理の、最後の数行の条件か exit に書いた変数で決まる。
    # 最後の行のほかでは、確認するコマンドの出力か終了コードを入れる変数を除く
    for my $part ($text, libraries($path)) {
        my @l = code_lines($part);
        @l = @l[-8 .. -1] if @l > 8;
        for my $i (0 .. $#l) {
            next unless $l[$i] =~ /\bexit\b|-(?:eq|ne|gt|ge|lt|le)\b|\(\(|\A\[/;
            for ($l[$i] =~ /\$\{?([A-Za-z_]\w*)/g) {
                $n{$_} = 1 if $i == $#l || $part !~ /(?<![\w\$\{])$_=["']?(?:\$\?|\$\((?!\()|`)/;
            }
        }
    }
    my $any = join "|", sort keys %n;
    return qr/(?:$any)(?!\w)/;
}

my $ASSIGNS = qr/(?:local|declare|typeset|readonly|export|read|unset|let|mapfile|readarray|getopts|for|select|printf[ \t]+-v|wait[ \t]+-\w*p)\b/;
# 計算式の中で、変数の値を変える演算子。1から99までの数を加えるものは、失敗の数を記録する書き方なので除く
my $CHANGES = qr/(?:\[[^\]\n]*\])?[ \t]*(?:=(?!=)|--|(?:[-*\/%&^]|<<|>>)=|\+=(?![ \t]*[1-9]\d?[ \t]*[,)"']))/;
# 合否の変数を、失敗の記録のほかの値に変えるコマンドか。使い方: sets_verdict <コマンドから始まる行> <verdict_names の値>
sub sets_verdict {
    my ($line, $names) = @_;
    return 1 if $line =~ /\A(?:(?:command|builtin)[ \t]+)*$ASSIGNS[^;&|]*(?<![\w\$\{])$names/;
    # 名前を変数に入れて渡すと、どの変数が変わるかが、実行するまで決まらない
    return 1 if $line =~ /\A(?:(?:command|builtin)[ \t]+)*(?:printf[ \t]+-v[ \t]*|(?:declare|typeset|export|readonly|read|unset|mapfile|readarray)[ \t]+(?:-\w+[ \t]+)*)["']?\$(?!\()/;
    # bash は、(( )) のほかに、配列の添字、部分の文字列の位置、[[ ]] の数の比較、数として読む変数の値も、計算式として実行する
    return 1 if $line =~ /(?:\(\(|\w\[|\$\{\w+:(?![-=?+])|\A\[\[.*-(?:eq|ne|gt|ge|lt|le)\b|\A\w+=["']).*?(?:--[ \t]*$names|(?<![\w\$\{])$names$CHANGES)/;
    return 1 if $line =~ /\A\[\[.*?(?<![\w\$\{])$names$CHANGES.*-(?:eq|ne|gt|ge|lt|le)\b/;
    return 1 if $line =~ /\(\([^"']*?\$\{?\w+\}?$CHANGES/;
    return $line =~ /\A(?:\w+=\S*[ \t]+)*($names)(?:\[[^\]\n]*\])?\+?=(?!["']?1["']?(?:[\s;&|)]|\z)|["']?\$\(\([ ]*\$?\1[ ]*\+[ ]*[1-9]\d?[ ]*\)\))/;
}

# 名前か内容が実行するまで決まらないコマンド、続く行の実行のしかたを変えるコマンド、合否の変数を変えるコマンドのどれかか。
# 使い方: may_pass_early <元の文> <shell_lines の3つ目の値> <shell_lines の5つ目の値の要素> <verdict_names の値>
sub may_pass_early {
    my ($text, $bare, $command, $names) = @_;
    my $t = substr($bare, $command->{bare}, 4000);
    my $line = substr($text, $command->{at}, 4000) =~ s{\\\n}{}gr =~ s{\n.*}{}sr;
    return 1 if $t =~ /\ABASH_ALIASES\b/ || sets_verdict($line, $names);
    return 0 if $line =~ /\A\(\(/;
    # bash はテストのファイルを少しずつ読みながら実行するので、テストが自分のファイルを書き換えると、続く行が変わる
    $line =~ s/'[^']*'|\b(?:dirname|basename)[ \t]+(?:--[ \t]+)?"?\$\{?(?:0|BASH_SOURCE)\b//g;
    return 1 if $line =~ /(?<!\\)\$(?:0(?!\w)|\{0\}|\{?BASH_SOURCE)/;
    my $prefix = $t =~ s/\A($PREFIX)// ? $1 : "";
    return 1 if $prefix =~ /[ \t]$names(?:\[[^\]\n]*\])?\+?=(?!1(?:\s|\z))/;
    1 while $t =~ s/\A(?:command|builtin)(?:[ \t]+(?:-p|--))*[ \t]+(?![<>;&|-])//;
    return 1 if $prefix ne "" && $t =~ /\A$ASSIGNS/ && $line =~ /(?<![\w\$\{])$names/;
    # shell_lines は、function f { と同じ行に続くコマンドを、コマンドの先頭として数えない
    return $t =~ /$INLINE[ \t]*[^\s#]/ if $t =~ $DEFINES;
    my ($name) = $t =~ /\A((?:[^\s;&|()<>]|$PAREN)+)/ or return 0;
    my ($args) = substr($t, length $name) =~ /\A((?:[^\n;&|]|(?<=[<>])&|&(?=>))*)/;
    return 0 if $name =~ /\A(?:\[\[?|[{}])\z/;
    return 1 if $name =~ /\A-|[\$%\x01*?\[{]/ || $name =~ /\A(?:eval|\.|source|alias|enable)\z/;
    # bash は、255 のような大きな番号のファイルからスクリプトを読むので、1桁の番号だけを除く
    return $args !~ /\A(?:[ \t]*\d?[<>]{1,2}&?[ \t]*(?:[^\s;&|()<>]|$PAREN)+)+[ \t]*\z/ if $name eq "exec";
    return $args =~ /\A[ \t]*[\$%\x01]/ if $name eq "exit";
    return $args !~ /\A[ \t]+--(?:\s|\z)/ && $args =~ /[\$%\x01]|\s-\w*[nt]|\b(?:noexec|onecmd|posix)\b/ if $name eq "set";
    return $args =~ /[\$%\x01]|\b(?:expand_aliases|extdebug|noexec|onecmd|posix)\b/ if $name eq "shopt";
    return $args =~ /[\$%\x01]|\s-\w*f/ if $name eq "unset";
    return 0 if $name ne "trap";
    return 1 unless substr($text, $command->{at}) =~ /\btrap[ \t]+(?:--[ \t]+)?(?:(-[lp])\b|'([^']*)'|"([^"\\\$`]*)"|([\w-]+))([^\n;&|]*)/;
    return 0 if defined $1;
    my ($body, $signals) = ($2 // $3 // $4, $5);
    return 1 if $signals =~ /DEBUG|[\$`'"]/;
    my (undef, $stuck, $inner, undef, $commands) = shell_lines($body);
    return $stuck || grep { may_pass_early($body, $inner, $_, $names) } @$commands;
}

# 今ある関数か繰り返しの途中で抜ける、return、break、continue の行。足した関数と繰り返しの中のものは除く。
# 使い方: leaves_early <元の文> <shell_lines の3つ目の値> <shell_lines の5つ目の値> <変更前の行を1にした表>
sub leaves_early {
    my ($text, $bare, $commands, $known) = @_;
    my (@open, $name, @out);
    for (@$commands) {
        my $t = substr($bare, $_->{bare}, 4000);
        my ($line) = code_lines(substr($text, $_->{at}) =~ s/\n.*//sr);
        if ($t =~ $INLINE) { push @open, ["function", $line]; next }
        if ($t =~ $DEFINES) { $name = $line; next }
        my $word = $t =~ /\A([a-z]+|[{}])(?![^\s;&|()<>])/ ? $1 : "";
        if ($word eq "{") { push @open, [defined $name ? "function" : "group", $name // $line] }
        elsif ($word =~ /\A(?:for|while|until|select)\z/) { push @open, ["loop", $line] }
        elsif ($word eq "}" || $word eq "done") { pop @open }
        elsif ($word =~ /\A(?:return|break|continue)\z/) {
            my $kind = $word eq "return" ? "function" : "loop";
            my ($in) = grep { $_->[0] eq $kind } reverse @open;
            push @out, $line if !$in || $known->{ $in->[1] };
        }
        undef $name;
    }
    return @out;
}

# ファイルに足した行を1つ返す。無ければ undef を返す。注釈と空行も、\ で続く行の間に足すと文が変わるので、足した行に含める
sub added_line {
    my ($path) = @_;
    my ($old, $new) = map { [split /\n/, content($_, $path) // "", -1] } $base, $head;
    my $k = 0;
    for my $line (@$new) {
        $k++ while $k < @$old && $old->[$k] ne $line;
        return (grep({ /\S/ } lost($new, $old)), $line)[0] if $k++ >= @$old;
    }
    return undef;
}

sub check_test {
    my ($path) = @_;
    return report("test-removed", $path, "テストのファイルが消えています") unless defined $tree{$head}{$path};
    return unless defined $tree{$base}{$path};
    my ($old, $new) = map { content($_, $path) } $base, $head;
    my ($p, $p_bare, undef, $p_commands, $was) = test_lines($base, $path);
    my ($q, $q_bare, $stuck, $q_commands, $is) = test_lines($head, $path);
    report("test-removed", $path, "シェルの文として読み取れない書き方が、${stuck}行目か、その前にあります") if $stuck;
    my @views = ([map { without_heredocs($_) } $old, $new], [$p, $q]);
    my (@gone, @verdict);
    for ([$old, $new], @views) { @gone = lost([assertions($_->[0])], [assertions($_->[1])]) unless @gone }
    report("test-removed", $path, "今あるテストの確かめが" . @gone . "行、消えるか変わっています: $gone[0]") if @gone;
    my ($f, $g) = map { judge_functions($_) } $old, $new;
    for (sort keys %$f) {
        report("test-removed", $path, "確かめに使う関数 $_ が消えるか変わっています") if ($g->{$_} // "") ne $f->{$_};
    }
    for (@views) { @verdict = grep { /$VERDICT/ } lost([code_lines($_->[0])], [code_lines($_->[1])]) unless @verdict }
    report("test-removed", $path, "テストの合否を決める行が消えるか変わっています: $verdict[0]") if @verdict;
    # 試す入力は、繰り返しの一覧、変数、偽のコマンドの中にもあり、確かめの行だけを比べても減ったことが分からない
    my @rest = lost([code_lines($old)], [code_lines($new)]);
    report("test-removed", $path, "今あるテストの行が消えるか変わっています: $rest[0]") if @rest && !@gone && !@verdict;
    # 行の文字が同じでも、実行されない場所に移っていることがある
    my $moved = $was && $is && !@rest ? misplaced($was, $is) : undef;
    report("test-removed", $path, "今あるテストの行の順番が変わっているか、行が新しい条件、繰り返し、関数などの中に入っています: " . substr($old, $moved) =~ s{\A\n}{}r =~ s{\n.*}{}sr) if defined $moved;
    # 今ある exit 0 をヒアドキュメントに入れて、前に exit 0 を書くと、数が同じになる
    my ($kept, @order) = (0, code_lines($p));
    for (code_lines($q)) { $kept++ if $kept < @order && $_ eq $order[$kept] }
    report("test-removed", $path, "今あるテストの行の順番が変わっています: $order[$kept]") if !defined $moved && !$stuck && !@rest && $kept < @order && stops_test($p_bare);
    # 最後の行の返す値を終了コードにするテストでは、その後ろに行を足すと、合否が変わる
    my @now = code_lines($q);
    report("test-removed", $path, "合否を決める最後の行より後ろに、行があります: $now[-1]")
        if @now && @order && $order[-1] =~ /\A(?:finish\w*|exit)\b(?!\s*\()|\A\[/ && $now[-1] ne $order[-1] && grep { $_ eq $order[-1] } @now;
    my $why = "テストを途中で合格にするか、続く行を動かさなくする書き方が足されています";
    report("test-removed", $path, "$why: $_") for lost([stops_test($q_bare)], [stops_test($p_bare)]), $was && $is ? ends_test($was, $is, grep { ref } map { shell_tree((shell_lines($_))[5]) } libraries($path)) : ();
    my $names = verdict_names($path);
    my ($had, $has) = map {
        my ($text, $bare, $commands) = @$_;
        # 今ある最後の行より後ろの exit は、今ある確かめを飛ばさない
        my $end = @order ? rindex($text, $order[-1]) : 0;
        $end = length $text if $end < 0;
        [map { substr($text, $_->{at}) =~ s{\s*(?:\n.*)?\z}{}sr } grep { may_pass_early($text, $bare, $_, $names) && ($_->{at} <= $end || substr($text, $_->{at}) !~ /\Aexit\b/) } @$commands];
    } [$old, $p_bare, $p_commands], [$new, $q_bare, $q_commands];
    report("test-removed", $path, "途中で合格にするか、合否を変えるおそれのあるコマンドが足されています: $_") for lost($has, $had);
    my %known = map { $_ => 1 } code_lines($old);
    report("test-removed", $path, "今ある関数か繰り返しの途中で抜ける行が足されています: $_")
        for lost([leaves_early($new, $q_bare, $q_commands, \%known)], [leaves_early($old, $p_bare, $p_commands, \%known)]);
    my @defined = map { my ($bare, $commands) = @$_; [map { substr($bare, $_->{bare}, 400) =~ $DEFINES ? $1 // $2 : () } @$commands] } [$q_bare, $q_commands], [$p_bare, $p_commands];
    my @used = ($p_bare, map { (shell_lines($_))[2] } libraries($path));
    for my $made (lost(@defined)) {
        report("test-removed", $path, "今あるテストが使うコマンドを置き換える関数が足されています: $made")
            if grep { $_ =~ m{(?:\A|[\n;&|(]|(?<![^\s;&|(])$RESERVED)[ \t]*(?:\w+=\S*[ \t]+)*\Q$made\E(?![^\s;&|()<>])} } @used;
    }
    for (map { lost([code_lines($_->[1])], [code_lines($_->[0])]) } @views) {
        report("test-removed", $path, "$why: $_") if hits($_, qr/\A(?:exit|return)(?:\s+["']?0["']?)?\s*(?:;|\z)/) || exits_early($_) || /$DEAD/ || /$RUNS_INPUT/ || /&&\s*(?:continue|break)\b|\bthen\s+(?:continue|break)\b|\A(?:continue|break)\b/;
    }
}

my $canon = JSON::PP->new->canonical->allow_nonref;

sub check_settings {
    my ($path) = @_;
    my ($p, $q) = map { my $t = content($_, $path); defined $t ? json($t) : {} } $base, $head;
    return report("allowed-operations", $path, "JSON として読めません") unless ref $p eq "HASH" && ref $q eq "HASH";
    my ($pp, $qp) = map { ref $_->{permissions} eq "HASH" ? $_->{permissions} : {} } $p, $q;
    for (["allow", 1, "許す操作が足されています"], ["deny", 0, "禁止する操作が減っています"], ["ask", 0, "確認を求める操作が減っています"]) {
        my ($k, $add, $why) = @$_;
        my @o = map { $canon->encode($_) } @{ $pp->{$k} || [] };
        my @n = map { $canon->encode($_) } @{ $qp->{$k} || [] };
        my @d = $add ? lost(\@n, \@o) : lost(\@o, \@n);
        report("allowed-operations", $path, "$why: $d[0]") if @d;
    }
    my @hp = hooks_of($p); my @hq = hooks_of($q);
    my @d = lost(\@hp, \@hq);
    report("hook-removed", $path, "フックの登録が消えるか変わっています: $d[0]") if @d;
    for my $k (sort keys %{ { %$p, %$q } }) {
        next if $k =~ /\A(?:hooks|permissions|\$schema)\z/;
        report("allowed-operations", $path, "$k が変わっています") if $canon->encode($p->{$k}) ne $canon->encode($q->{$k});
    }
    for my $k (sort keys %{ { %$pp, %$qp } }) {
        next if $k =~ /\A(?:allow|deny|ask)\z/;
        report("allowed-operations", $path, "permissions.$k が変わっています") if $canon->encode($pp->{$k}) ne $canon->encode($qp->{$k});
    }
}
sub hooks_of {
    my ($s) = @_;
    my @out;
    my $h = $s->{hooks} || {};
    for my $ev (sort keys %$h) { for my $g (@{ $h->{$ev} || [] }) { for my $x (@{ $g->{hooks} || [] }) {
        push @out, "$ev " . ($g->{matcher} // "*") . " " . $canon->encode($x);
    } } }
    return @out;
}

# 使い方: check_json_list <パス> <一覧の欄> <足すと緩むか> <理由>
sub check_json_list {
    my ($path, $key, $add, $why) = @_;
    my ($p, $q) = map { my $j = json(content($_, $path)); ref $j eq "HASH" ? $j->{$key} : $j } $base, $head;
    my @o = map { $canon->encode($_) } ref $p eq "ARRAY" ? @$p : ();
    my @n = map { $canon->encode($_) } ref $q eq "ARRAY" ? @$q : ();
    my @d = $add ? lost(\@n, \@o) : lost(\@o, \@n);
    report("check-list", $path, "$why: $d[0]") if @d;
}

sub frontmatter {
    my ($text) = @_;
    return "" unless defined $text && $text =~ /\A\x{FEFF}?---[ \t]*\r?\n(.*?)\r?\n---[ \t]*(?:\r?\n|\z)/s;
    my ($out, $on) = ("", 0);
    for (split /\r?\n/, $1) {
        $on = /\A["']?(?:allowed-?tools|tools|permission-?mode|mcp-?servers|hooks|model)["']?\s*:/i if /\A[^\s#-]/;
        $out .= "$_\n" if $on;
    }
    return $out;
}

# 出荷か品質チェックの手順が動かすもの(審査役、審査のコマンド、品質チェックのコマンド)の名前
sub steps_of {
    my ($text) = @_;
    my %n;
    $text = "" unless defined $text;
    $n{$1}++ while $text =~ m{((?<![\w/-])/(?:code-review|verify-[a-z]+)\b|\b[a-z]+-reviewer\b|\b(?:[\w./-]+/)?run-check\.sh [a-z]+ [^`\n]*|\b(?:gitleaks|shellcheck)\b|\b[\w./-]+\.sh\b)}g;
    return sort keys %n;
}

# 所有者の承認を求めるラベルを付ける手順の数。週1回の振り返りの PR は、このラベルだけで承認を求めている
sub approval_labels { my ($text) = @_; my $n = () = ($text // "") =~ /--(?:add-)?label[ =]["']?pre-merge-check\b/g; return $n }

# 今あるファイルかフォルダと、大文字と小文字だけが違う名前を返す。無ければ空を返す。
# Windows と macOS は大文字と小文字を区別しないので、取り出すと今あるファイルが置き換わる
my %by_lower;
for my $path (keys %{ $tree{$base} }) {
    for (my $p = $path; length $p; $p =~ s{/?[^/]*\z}{}) { $by_lower{ lc $p }{$p} = 1 }
}
sub same_but_case {
    my ($path) = @_;
    return "" if defined $tree{$base}{$path} || !defined $tree{$head}{$path};
    for (my $p = $path; length $p; $p =~ s{/?[^/]*\z}{}) {
        my $known = $by_lower{ lc $p } or next;
        return $known->{$p} ? "" : (sort keys %$known)[0];
    }
    return "";
}

# frontmatter の name の欄。次の行に書いた値も読む
sub named {
    my ($text) = @_;
    return "" unless defined $text && $text =~ /\A(?:\x{FEFF})?---[ \t]*\r?\n(.*?)\r?\n---/s;
    return $1 =~ /^["']?name["']?[ \t]*:([^\n]*(?:\n[ \t]+[^\n]*)*)/m ? $1 : "";
}

# 出荷の手順が動かすスキルとコマンドを、同じ名前の別のファイルで置き換えるときに、その名前を返す
sub replaces_step {
    my ($path) = @_;
    return "" unless defined $tree{$head}{$path};
    return "" unless $path =~ m{\A\.claude/(?:skills/(?:.*/)?([^/]+)/SKILL|commands/(?:.*/)?([^/]+))\.md\z}i;
    my $name = lc($1 // $2);
    for (($path eq ".claude/skills/$name/SKILL.md" ? () : $name), grep { $_ ne $name } lc(named(content($head, $path))) =~ /([\w-]+)/g) {
        return $_ if $_ eq "code-review" || (/\A(?:ship-it|verify-)/ && defined $tree{$base}{".claude/skills/$_/SKILL.md"});
    }
    return $name eq "code-review" ? $name : "";
}

# 承認の代わりに合否を決めるファイルと、どの PR に承認が要るかを決めるファイル
my $JUDGE = qr{\A(?:\.github/CODEOWNERS|\.github/workflows/(?:gate-guard|gate-canary|checks-ran-status|pre-merge-check|dependency-gate)\.ya?ml|\.github/scripts/(?:gate-weakening\.pl|check-gate-weakening\.sh|check-checks-ran\.(?:sh|pl)|checks-ran-status\.sh|rerun-approval-gated\.sh|check-owner-approval\.sh|gate-canary(?:-create)?\.sh|status-check-runs\.sh|check-(?:escape-hatches|screen-files|dependency-additions)\.sh|lib-ci-tool-versions\.sh|find-skipped-frontend-tests\.pl)|\.github/audit/(?:expected-runs|gate-canary)\.json|\.github/zizmor\.yml|\.github/actionlint\.yaml)\z}i;
my $PRODUCTION = qr{\A\.github/workflows/(?:release|backend-deploy|frontend-deploy|frontend-rollback|terraform-apply)\.ya?ml\z}i;

if ($list_tests) {
    my (%pick, @helpers);
    for (grep { m{\A\.(?:github|claude)/(?:.*/)?tests/} && $_ !~ $TOOL && defined $tree{$base}{$_} } @changed) {
        m{/test-[^/]+\.sh\z} ? $pick{$_}++ : push @helpers, m{([^/]+)\z};
    }
    $pick{$_}++ for grep { m{/test-[^/]+\.sh\z} && $_ !~ $TOOL } tests_with(@helpers);
    print map { "$_\n" } sort keys %pick;
    exit 0;
}

my %known_host;
{
    open my $in, "-|", "git", "grep", "-hoIiE", "https?://[a-z0-9.-]+", $base, "--", ".github", ".claude" or die "git を動かせません\n";
    while (<$in>) { $known_host{ lc $1 }++ if m{://([a-z0-9.-]+)}i }
    close $in;
    die "git grep が失敗しました\n" if $? >> 8 > 1;
}

sub check_outside {
    my ($path) = @_;
    for (lost([code_lines(joined(content($head, $path)))], [code_lines(joined(content($base, $path)))])) {
        my $l = s/["',]+/ /gr;
        report("outside", $path, "外と通信するか、GitHub に書く行が足されています: $_") if $l =~ $OUTSIDE && !/\A(?:echo|printf|print|warn|die)\b(?!.*(?:(?:[|;`]|(?<!>)&)\s*\w|\$\(|\/dev\/))/;
        while (m{https?://([a-z0-9.-]+)}gi) {
            report("outside", $path, "今は無い行き先の URL が足されています: $1") unless $known_host{ lc $1 };
        }
    }
}

my ($gate, $app) = (0, 0);
for my $path (@changed) {
    if ($path =~ m{\A\.(?:github|claude)/}i) {
        $gate ||= $path unless $path =~ /\.md\z/i || $path =~ m{/actions\.lock\z} || $path =~ $TOOL || $path =~ $SERVICE;
        my $known = same_but_case($path);
        report("check-changed", $path, "$known と、大文字と小文字だけが違う名前です。Windows と macOS では、今あるものが置き換わります") if $known;
        for (lost([split /\r?\n/, content($head, $path) // ""], [split /\r?\n/, content($base, $path) // ""])) {
            report("check-loosened", $path, "検査を1か所だけ外す注釈が足されています: $_") if /$SUPPRESS/ && $path !~ /\.md\z/i && $path !~ $TOOL && !(m{shellcheck} && $path =~ m{/tests/});
        }
        check_outside($path) unless $path =~ /\.md\z/i || $path =~ m{/tests/|/actions\.lock\z};
        if ($path =~ m{/(?:tests/(?:.*/)?[^/]+|test-[^/]+)\.sh\z}i && defined $tree{$base}{$path}) {
            my $line = added_line($path);
            report("test-added", $path, "今あるシェルのテストに、行が足されています: $line") if defined $line;
        }
        my $code_changed = do { my @a = code_lines(content($base, $path)); my @b = code_lines(content($head, $path)); lost(\@a, \@b) || lost(\@b, \@a) };
        if ($path =~ $JUDGE) { report("judge", $path, "合否か、承認が要るかを決める仕組みのファイルです") if $code_changed; next }
        if ($path =~ $PRODUCTION) { report("production", $path, "本番に出すワークフローです") if $code_changed; next }
        if ($path =~ m{\A\.github/workflows/actions\.lock\z}) { next }
        if ($path =~ m{\A\.github/(?:workflows|actions)/}i) { check_workflow($path); next }
        if ($path =~ $TOOL) { report("check-removed", $path, "スクリプトが消えています") unless defined $tree{$head}{$path}; next }
        if ($path =~ m{/tests/}) { check_test($path); next }
        if (lc $path eq ".claude/settings.local.json") { report("allowed-operations", $path, "PC ごとの設定のファイルです。コミットすると、すべての作業フォルダの許す操作とフックが変わります") if defined $tree{$head}{$path}; next }
        if ($path eq ".claude/settings.json") { check_settings($path); next }
        if ($path eq ".claude/scripts/gate-guard/protected.json") {
            check_json_list($path, "protected", 0, "書き換えから守るファイルが減っています");
            check_json_list($path, "everywhere", 0, "どこでも書き換えを止めるファイルが減っています");
            check_json_list($path, $_, 1, "$_ に、調べずに通すものが足されています") for qw(read_only_tools message_tools unreached);
            next;
        }
        if ($path eq ".github/audit/required-checks.json") { check_json_list($path, "checks", 0, "必須の検査が消えるか変わっています"); next }
        if ($path eq ".github/container-scan-suppressions.json") { check_json_list($path, "suppressions", 1, "止めない脆弱性が足されています"); report("check-list", $path, "止めない脆弱性の一覧です") if $code_changed; next }
        if ($path =~ m{\A\.claude/scripts/ci-tool-signature/trusted-signers\.json\z}) { report("check-list", $path, "信頼する署名者の一覧が変わっています") if $code_changed; next }
        if ($path =~ m{\A\.claude/agents/}) {
            report("reviewer", $path, "合否を決める審査役の決まりが変わっています") if $path =~ m{-reviewer\.md\z} && defined $tree{$base}{$path};
            report("reviewer", $path, "審査役と同じ形の名前が足されています。今ある審査役を置き換えることがあります")
                if named(content($head, $path)) =~ /-reviewer\b/i && named(content($base, $path)) ne named(content($head, $path));
            my @g = defined $tree{$base}{$path} ? do { my @a = split /\n/, content($base, $path); my @b = split /\n/, content($head, $path) // ""; lost(\@a, \@b) } : ();
            report("reviewer", $path, "審査役か補助役の決まりから行が消えています") if @g;
            next;
        }
        if ($path =~ m{\A\.claude/skills/(?:ship-it|verify-)}) {
            my %left = map { $_ => 1 } steps_of(content($head, $path));
            my @gone = grep { !$left{$_} } steps_of(content($base, $path));
            report("ship-steps", $path, "出荷の前に動かす審査か品質チェックが消えています: $gone[0]") if @gone;
        }
        my $replaced = replaces_step($path);
        report("ship-steps", $path, "出荷の手順が動かす $replaced と同じ名前です") if $replaced;
        report("ship-steps", $path, "所有者の承認を求めるラベルを付ける手順が減っています")
            if $path =~ m{\A\.claude/skills/}i && approval_labels(content($base, $path)) > approval_labels(content($head, $path));
        if ($path =~ /\.md\z/i) {
            report("allowed-operations", $path, "使ってよい道具の欄が変わっています")
                if $path =~ m{\A\.claude/(?:skills|commands)/}i && defined $tree{$head}{$path} && frontmatter(content($base, $path)) ne frontmatter(content($head, $path));
            next;
        }
        if ($path =~ /\.(?:sh|pl|mjs|js|py)\z/) { check_test($path) if $path =~ m{/test-[^/]+\.sh\z}; check_script($path); next }
        report("check-list", $path, "検査が読む設定から行が消えています") if lost([code_lines(content($base, $path))], [code_lines(content($head, $path))]);
    } elsif ($path =~ m{\A(?:backend|frontend|terraform|docker)/} && $path !~ /\.md\z/i) {
        $app ||= $path;
    }
}
report("mixed", $gate, "検査の仕組みと、検査される側のファイル($app)を一緒に変えています") if $gate && $app;
binmode STDOUT, ":encoding(UTF-8)";
print sort @found;
