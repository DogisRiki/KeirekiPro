#!/usr/bin/env bash
# =====================================================================
# Go のビルドキャッシュから、ミュータントのコンパイル結果だけを削除する
# (mutation-report.yaml の backend-go-mutation から実行)
#
# 使い方:
#   trim-go-build-cache.sh snapshot <キャッシュのフォルダ> <一覧のファイル>
#       その時点でキャッシュにあるファイルの名前を、一覧のファイルに書く。
#       ミュータントの無いコードをコンパイルした直後に1回呼ぶ。
#   trim-go-build-cache.sh trim <キャッシュのフォルダ> <一覧のファイル>
#       一覧に名前の無いファイルのうち、最後に更新されてから KEEP_MINUTES 分を
#       超えたものを削除し、削除した数を標準出力に書く。測定の間、繰り返し呼ぶ。
#
# 終了コード: 0 = 完了した / 2 = 引数の間違い、フォルダか一覧を読めない
#
# なぜ更新時刻ではなく名前で見分けるのか:
#   go は、キャッシュのファイルを使うたびに、更新時刻が1時間より古ければ現在の時刻に
#   書き換える(cmd/go/internal/cache の mtimeInterval)。更新時刻が snapshot より
#   新しいファイルを削除すると、測定の開始から1時間が過ぎたあとに、ミュータントの無い
#   コードのコンパイル結果も削除される。削除と再コンパイルが測定の最後まで繰り返され、
#   ビルドの途中でファイルが無くなったミュータントは、ビルドの失敗(NOT VIABLE)になる。
#   キャッシュのファイルの名前は、コンパイルの入力か出力のハッシュなので、ミュータントの
#   コンパイル結果が、一覧にある名前で書かれることは無い。
#
# テスト: .github/scripts/tests/test-trim-go-build-cache.sh
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

# ミュータント1つのビルドは、この時間より短い。ビルドの途中のファイルを削除しない長さにする
KEEP_MINUTES=3

if [ "$#" -ne 3 ]; then
    echo "::error::引数は3個必要です: <snapshot|trim> <キャッシュのフォルダ> <一覧のファイル>" >&2
    exit 2
fi
mode="$1"
cache="$2"
list="$3"
if [ ! -d "$cache" ]; then
    echo "::error::キャッシュのフォルダがありません: ${cache}" >&2
    exit 2
fi

# comm は、2つの入力が同じ並び順であることを前提にする。ロケールで並び順が変わらないようにする
export LC_ALL=C

case "$mode" in
snapshot)
    (cd "$cache" && find . -type f) | sort >"$list"
    ;;
trim)
    if [ ! -r "$list" ]; then
        echo "::error::一覧のファイルを読めません: ${list}" >&2
        exit 2
    fi
    # go が同時にファイルを削除することがあるので、find と rm の「ファイルが無い」は失敗にしない
    stale=$( (cd "$cache" && find . -type f -mmin "+${KEEP_MINUTES}" 2>/dev/null || true) | sort | comm -23 - "$list")
    if [ -z "$stale" ]; then
        echo 0
        exit 0
    fi
    (cd "$cache" && tr '\n' '\0' <<<"$stale" | xargs -0 rm -f --)
    wc -l <<<"$stale" | tr -d ' '
    ;;
*)
    echo "::error::1個目の引数は snapshot か trim で指定してください: ${mode}" >&2
    exit 2
    ;;
esac
