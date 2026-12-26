#!/bin/sh
# =====================================================================
# backend のキャッシュのボリュームを、上限まで小さくする。cleanup.sh が、backend のイメージのコンテナの中で実行する。
#
# 使い方: sh trim-go-cache.sh <キャッシュのフォルダ> <上限のバイト数>
#   Go のビルドのキャッシュ(<キャッシュのフォルダ>/build)から、最後に使われた日が古い順に削除する。
#   直近の1日に使われたファイルは、上限を超えていても削除しない。
#   Go のモジュールのキャッシュ(mod)は削除しない。モジュールの一部のファイルだけが無くなると、ビルドが失敗するためである。
# 標準出力: 減ったバイト数を1行
# 終了コード: 0(成功。上限を超えていないときも0)、1(大きさを読めない、削除に失敗した)
# 前提: GNU の find と du と xargs
# =====================================================================
set -u

dir=$1
limit=$2

size() { du -s -B1 "$dir" | cut -f1; }

before=$(size)
[ -n "$before" ] || exit 1
over=$((before - limit))
if [ "$over" -le 0 ]; then
    echo 0
    exit 0
fi
[ -d "$dir/build" ] || {
    echo 0
    exit 0
}

# Go は、キャッシュを使うとファイルの更新日時を書き直すので、更新日時で最後に使われた日が決まる。
# 一覧を作ってから削除するまでに使われたファイルを残すため、削除の直前に更新日時をもう一度確認する
find "$dir/build" -mindepth 2 -maxdepth 2 -type f -mmin +1440 \
    -path "$dir/build/[0-9a-f][0-9a-f]/*" -printf '%T@ %b %p\n' \
    | sort -n \
    | awk -v over="$over" 'sum < over { sum += $2 * 512; sub(/^[^ ]+ [^ ]+ /, ""); print }' \
    | xargs -r -d '\n' sh -c 'find "$@" -maxdepth 0 -type f -mmin +1440 -delete' _ || exit 1

after=$(size)
[ -n "$after" ] || exit 1
# 削除の間にほかのビルドが書き込むと、減った量が負になることがある
if [ "$after" -lt "$before" ]; then echo $((before - after)); else echo 0; fi
