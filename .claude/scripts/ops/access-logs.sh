#!/bin/bash
# =====================================================================
# 本番に届いた通信と、ファイルの読み書きの記録を、S3 から探す
#
# 使い方:
#   bash .claude/scripts/ops/access-logs.sh <日付> <時刻> <探す文字列> [前後の分]
#   例: bash .claude/scripts/ops/access-logs.sh 2026-12-14 10:30 203.0.113.10
#   日付と時刻は日本時間で入れる。探す文字列は、IPアドレス、ファイルの名前、ロールの名前など。
#   前後の分は、入れた時刻の前後何分の記録を出すか。省くと60。
#
# 見つかった記録を、日本時間、記録の種類、記録の中身の順に、タブで区切って1行ずつ古い順に出す。
# 記録は90日以内に消える。取ってきたファイルは、終わるときに消す。
#
# 終了コード: 0 は見つかった、1 は見つからなかった、2 は記録を取れなかったか読めなかった、64 は呼び方の誤り
#
# テスト: .claude/scripts/ops/tests/test-access-logs.sh
# 前提: bash と perl と gzip と aws(参照の権限でログインしてあること)。
# =====================================================================
set -u
export MSYS2_ARG_CONV_EXCL='*' MSYS_NO_PATHCONV=1

usage() {
    echo "使い方: bash .claude/scripts/ops/access-logs.sh <日付 2026-12-14> <時刻 10:30> <探す文字列> [前後の分]" >&2
    exit 64
}

[ $# -eq 3 ] || [ $# -eq 4 ] || usage
[[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || usage
[[ "$2" =~ ^[0-9]{2}:[0-9]{2}$ ]] || usage
[ -n "$3" ] || usage
minutes="${4:-60}"
[[ "$minutes" =~ ^[0-9]{1,4}$ ]] || usage

# 1行目に秒数、2行目から、探す範囲にかかる世界標準時の日のフォルダを1つずつ出す。
# 遅れて届いた記録は次の日のフォルダに入ることがあるので、範囲の終わりの次の日まで出す
times=$(perl -MTime::Local -MPOSIX=strftime -e '
    my ($y, $m, $d) = split /-/, $ARGV[0]; my ($h, $min) = split /:/, $ARGV[1];
    my $t = eval { timegm(0, $min, $h, $d, $m - 1, $y) } or exit 1;
    $t -= 9 * 3600;
    print "$t\n";
    my $range = $ARGV[2] * 60;
    for my $day (int(($t - $range) / 86400) .. int(($t + $range) / 86400) + 1) {
        print strftime("%Y/%m/%d", gmtime($day * 86400)), "\n";
    }
' "$1" "$2" "$minutes") || usage
includes=()
{
    read -r at
    while read -r day; do includes+=(--include "*/${day}/*"); done
} <<<"$times"

work=$(mktemp -d) || exit 2
trap 'rm -r "${work:?}"' EXIT
target="$work"
# Windows の aws は /tmp/… の形のパスを読めない
if command -v cygpath >/dev/null 2>&1; then target=$(cygpath -m "$work"); fi

if ! aws s3 cp s3://aws-waf-logs-keirekipro-access-logs/AWSLogs/ "$target" --recursive --only-show-errors \
    --exclude "*" "${includes[@]}" --exclude "*CloudTrail-Digest*" >&2; then
    echo "記録を取れませんでした。aws login でログインしてあるかを確かめてください。" >&2
    exit 2
fi

perl -MFile::Find -MTime::Local -MPOSIX=strftime -e '
    my ($dir, $at, $range, $word) = @ARGV;
    my (@files, @found);
    find({ no_chdir => 1, wanted => sub { push @files, $_ if /\.gz$/ && -f $_ } }, $dir);
    for my $file (@files) {
        open my $in, "-|", "gzip", "-dc", $file or exit 2;
        my $text = do { local $/; <$in> };
        close $in or exit 2;
        next unless defined $text && index($text, $word) >= 0;
        # ファイルの読み書きの記録は、1つのファイルの1行に、いくつもつながって入っている
        $text =~ s/(\{"eventVersion")/\n$1/g;
        $text =~ s/\]\}\{/]}\n{/g;
        for my $line (split /\r?\n/, $text) {
            next unless $line =~ /(?<!\w)\Q$word\E(?!\w)/;
            my ($kind, $t) = ("種類の分からない記録");
            if ($line =~ /"webaclId"/) {
                $kind = "WAF";
                $t = $1 / 1000 if $line =~ /"timestamp"\s*:\s*"?(\d{13})/;
            } elsif ($line =~ /"x-edge-request-id"/) {
                $kind = "CloudFront";
                my ($date) = $line =~ /"date"\s*:\s*"([\d-]+)"/;
                my ($time) = $line =~ /"time"\s*:\s*"([\d:]+)"/;
                $t = timegm($6, $5, $4, $3, $2 - 1, $1)
                    if join(" ", $date // "", $time // "") =~ /^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)$/;
            } elsif ($line =~ /"eventVersion"/) {
                $kind = "ファイルの読み書き";
                $t = timegm($6, $5, $4, $3, $2 - 1, $1)
                    if $line =~ /"eventTime"\s*:\s*"(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)Z"/;
            } elsif ($line =~ /\beni-/) {
                $kind = "VPC の中の通信";
                $t = $1 if $line =~ /\s(\d{10})\s\d{10}\s\S+\s\S+\s*$/;
            }
            # 時刻を読めない記録は、見落とさないように必ず出す
            next if defined $t && abs($t - $at) > $range * 60;
            push @found, [$t, $kind, $line];
        }
    }
    for my $r (sort { ($a->[0] // 0) <=> ($b->[0] // 0) } @found) {
        print join("\t", defined $r->[0] ? strftime("%Y-%m-%d %H:%M:%S", gmtime($r->[0] + 9 * 3600)) : "時刻を読めない", $r->[1], $r->[2]), "\n";
    }
    exit(@found ? 0 : 1);
' "$work" "$at" "$minutes" "$3"
code=$?
case "$code" in
    0) ;;
    1) echo "当てはまる記録はありませんでした。" >&2 ;;
    *)
        echo "記録を読めませんでした。" >&2
        code=2
        ;;
esac
exit "$code"
