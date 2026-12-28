#!/usr/bin/env bash
# =====================================================================
# アクション参照のSHA固定チェック(guardrails CI から実行)
#
# 判定: タグ参照などSHA以外の参照が1件でもあれば exit 1(赤)。無ければ exit 0(緑)。
#   ファイルの一覧を取得できないとき、検査対象が1つも無いとき、ファイルを読めないときも exit 1
#
# 検査対象: .github/workflows/ 配下のワークフローと .github/actions/ 配下の
#   composite action の、`uses` をキーに書いた行。
#
# 許可する形式:
#   - uses: owner/repo@<40桁のSHA> # <バージョン>
#   - uses: owner/repo/path@<40桁のSHA> # <バージョン>
#   - uses: $/.github/actions/<名前> (共通の手順。GitHub がワークフローと同じコミットから読む)
#   - uses: $/.github/workflows/<ファイル> (同じリポジトリのワークフローの呼び出し。GitHub がワークフローと同じコミットから読む)
#
# なぜ上の形式のほかをすべて失敗にするのか:
#   YAML では、引用符で囲む、波括弧の中に書く、値を次の行に書くなど、同じキーを何通りにも
#   書ける。書き方を1つに決めておけば、行を読むだけで、すべての参照を確認できる。
#
# なぜ共通の手順を `./` で呼ばせないのか:
#   `./` の手順は、ジョブの作業フォルダにあるファイルを動かす。作業フォルダは前の手順が
#   書き換えられるうえ、中で使うアクションを lockfile(.github/workflows/actions.lock)に
#   記録できない。
#
# なぜタグ参照を許さないのか:
#   タグは上流で差し替えが可能なため、こちらのコミットを一切変更しなくても実行される
#   内容が変わり得る。2025-03の tj-actions/changed-files はタグ上書きで全利用者が
#   影響を受けた事例で、CIが実行するコードの供給源としてnpm依存と同じ危険がある。
#
# なぜバージョンのコメントを必須にするのか:
#   SHAだけでは、どの版を使っているのか人間が読めない。またDependabotはこの形式を
#   認識して更新時にSHAとコメントの両方を書き換えるため、コメントが無いと
#   更新後にどの版へ上がったのかが追えなくなる。
#
# なぜ差分ではなく現在の状態を見るのか:
#   差分だけを見ると、このチェックが入る前から残っているタグ参照を見逃す。
#   ワークフローの本数は少なく全件走査の費用も小さいため、常に全体を検証する。
#
# テスト: .github/scripts/tests/test-check-action-pinning.sh
# 使い方: check-action-pinning.sh
# =====================================================================
set -euo pipefail

# 標準入力の NUL 区切りのファイルを調べ、許可する形式ではない箇所を「<ファイル>:<行番号>: <行>」で出す。
# 調べられないファイルがあれば、0 のほかの終了コードで終わる
# shellcheck disable=SC2016 # Perl のプログラムなので、シェルに展開させない
FIND_VIOLATIONS_PERL='
use strict;
use warnings;
use Encode ();

my $ALLOWED = qr{
    \A[ \t]*(?:-[ \t]+)?uses:[ \t]+
    (?:
        \$/\.github/(?:actions|workflows)/(?!\S*\.\.)[\w./-]+(?:[ \t]+\#.*)?[ \t]*
      | [A-Za-z0-9][\w.-]*/[\w./-]+\@[0-9a-fA-F]{40}[ \t]+\#(?u:\s*\S).*
    )\z
}xa;
# キーとして書いた uses。引用符で囲む形、コロンの前に空白を置く形、コロンを次の行に書く形も当てる。
# 直後の , ] } は、uses にアンカーで名前を付け、別の行でエイリアスをキーにする形に当てる
my $KEY = qr{(?<![\w./-])uses["\x27]?\s*(?:[:\#,\]\}]|\z)}i;
# 引用符で囲んだ文字列が次の行に続くとき、その中の # は注釈にならず、文字列を閉じたあとにキーを書ける
my $KEY_AFTER_QUOTE = qr{\#.*["\x27].*$KEY};

my @files = split /\0/, do { local $/; <STDIN> } // "";
die "検査対象のワークフローがありません\n" unless @files;
for my $file (@files) {
    open my $in, "<:raw", $file or die "$file を読めません: $!\n";
    my $raw = do { local $/; <$in> } // "";
    my $text = eval { Encode::decode("UTF-8", $raw, Encode::FB_CROAK) };
    die "$file を UTF-8 として読めません\n" unless defined $text;
    my @lines = split /\r?\n/, $text;
    for my $i (0 .. $#lines) {
        # YAML を読むプログラムによって、改行として扱うかどうかが違う文字
        if ($lines[$i] =~ /[\r\x{85}\x{2028}\x{2029}]/) {
            print "$file:", $i + 1, ": LF と CRLF のほかの改行の文字があります\n";
            next;
        }
        my $pattern = $lines[$i] =~ /\A[ \t]*#/ || $lines[$i] =~ $ALLOWED ? $KEY_AFTER_QUOTE : $KEY;
        # 二重引用符の中では、行末の \ で次の行に続けることと、文字を番号で書くことができる
        my ($joined, $next) = ($lines[$i], $i + 1);
        while ($next < @lines && $joined =~ s/\\\z//) { $joined .= $lines[$next++] =~ s/\A\s+//r }
        $joined =~ s{\\(?:x([0-9a-fA-F]{2})|u([0-9a-fA-F]{4})|U([0-9a-fA-F]{8}))}{chr hex($1 // $2 // $3)}ge;
        next unless $lines[$i] =~ $pattern || $joined =~ $pattern;
        print "$file:", $i + 1, ": ", Encode::encode("UTF-8", $lines[$i] =~ s/\A\s+//r), "\n";
    }
}
'

if ! violations=$(git ls-files -z \
    '.github/workflows/*.yml' '.github/workflows/*.yaml' \
    '.github/actions/action.yml' '.github/actions/action.yaml' \
    '.github/actions/**/action.yml' '.github/actions/**/action.yaml' |
    perl -e "$FIND_VIOLATIONS_PERL"); then
    echo "::error::[アクション参照のSHA固定チェック] ワークフローを調べられませんでした。"
    exit 1
fi

if [ -z "$violations" ]; then
    echo "アクション参照のSHA固定チェック: 違反なし"
    exit 0
fi

{
    echo "### :pushpin: SHAで固定されていないアクション参照"
    echo ""
    echo '```'
    echo "$violations"
    echo '```'
    echo "\`uses: owner/repo@<40桁のSHA> # vX.Y.Z\` の形式で、1行に書いてください。引用符と波括弧は使えません。"
    echo "SHAの取得: \`gh api repos/<owner>/<repo>/commits/<tag> --jq .sha\`"
    echo "共通の手順は \`uses: \$/.github/actions/<名前>\`、同じリポジトリのワークフローは \`uses: \$/.github/workflows/<ファイル>\` の形で呼んでください。"
} >>"${GITHUB_STEP_SUMMARY:-/dev/null}"

echo "::error::[SHAで固定されていないアクション参照] タグ参照は上流での差し替えにより実行内容が変わり得るため使えません。uses: owner/repo@<40桁のSHA> # vX.Y.Z の形式にしてください。共通の手順は uses: \$/.github/actions/<名前>、同じリポジトリのワークフローは uses: \$/.github/workflows/<ファイル> の形で呼びます。"
echo "$violations"
exit 1
