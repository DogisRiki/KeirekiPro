# 一時ファイルと Docker のデータを削除したあとの案内

`/start` の Step 1.6 でバックグラウンドで起動した `cleanup.sh` が終了したときに、Claude が読んで行う。

Claude は、Docker を停止も再起動もしない。C ドライブの空きを増やすコマンドは、開発者が実行する。Docker を停止すると、ほかのセッションが実行しているテストと開発サーバも停止するためである。

## 出力の読み方

`cleanup.sh` は、`[cleanup]` で始まる行を出力する。Claude は、最後の `[cleanup] 案内:` の行に従う。

| 行 | Claude が行うこと |
|---|---|
| `案内: 送らない` | 開発者に何も書かずに作業を続ける |
| `案内: 量だけ送る` | 削除した量だけを書く |
| `案内: コマンドも送る` | 「案内の送り方」の節のとおりに書く |

- `削除に失敗` の行があるときは、Claude は、どの場合も、削除できなかったものと理由を書く。次の削除でもう一度対象になるので、開発者に対処を依頼しない。同じものの削除に3回続けて失敗していると分かったときだけ、Claude は原因を調査する
- `案内:` の行が無いまま終了したときは、Claude は、出力されたエラーの文を書いて作業を続ける。Claude は、自分で削除のコマンドを実行しない

## 案内の送り方

1. Claude は、`mcp__ccd_session_mgmt__list_sessions` を `limit` を 200 にして呼び、`state` が `working` のセッションを集める。スキーマが読み込まれていないときは、先に ToolSearch で読み込む。このセッションも作業中なので、一覧に含める。ツールが無いか失敗したときは、一覧の代わりに、作業中のセッションを確認できなかったことを書く
2. Claude は、次の書式で書く。返事の途中で書くときは、作業を停止せずに続ける。返答を終了するときに、Docker を使う作業が残っていれば、最後の返事にもう一度同じ案内を書かない

````markdown
## Docker の不要なデータを削除しました

Docker の使用量は、約<前>から約<後>に減りました。

C ドライブの空きを増やしたいときだけ、次のコマンドを実行してください。実行しなくても支障はありません。空いた分は、Docker が次のデータの保存に使うためです。

- **実行する時期**: 作業中のセッションが無いときに実行してください。実行すると Docker と WSL が一度停止し、作業中のセッションのテストと開発サーバも停止します。
- **作業中のセッション**: [<タイトル>](#<sessionId>)、このセッション

```powershell
docker desktop stop; wsl --shutdown; $d = "$env:TEMP\kp-docker-compact"; New-Item -ItemType Directory -Force $d | Out-Null; $v = "$env:LOCALAPPDATA\Docker\wsl\disk\docker_data.vhdx"; "select vdisk file=`"$v`"`nattach vdisk readonly`ncompact vdisk`ndetach vdisk" | Set-Content "$d\1.txt"; "select vdisk file=`"$v`"`ndetach vdisk" | Set-Content "$d\2.txt"; Start-Process cmd -Verb RunAs -Wait -ArgumentList "/c diskpart /s $d\1.txt > $d\log.txt & diskpart /s $d\2.txt"; docker desktop start; '{0:N0} GB' -f ((Get-Item $v).Length/1GB)
```

1. Windows の許可を求める画面が表示されたら、「はい」を押してください。
2. 黒い画面は自動で閉じるので、閉じずにお待ちください。「フォーマットしますか」と表示されたら、「キャンセル」を押してください。
3. 最後に表示される数字が、Docker のデータのファイルの大きさです。現在の約<現在の大きさ>GB より小さくなっていれば成功です。小さくなっていないときは、もう一度実行せずに、表示された内容をここに書いてください。
````

- 「約<前>から約<後>」は、`Docker の使用量:` の行から書く。その行が無いときは、削除したものの行から、削除した量を書く
- 「現在の約<現在の大きさ>GB」は、`docker_data.vhdx` の大きさを `ls -l "$LOCALAPPDATA/Docker/wsl/disk/docker_data.vhdx"` で読み、1024 の3乗で割って書く。ファイルが別の場所にあって読めないときは、Claude は、コマンドを送らずに、削除した量だけを書く
- 開発者への質問の回答を待っているときは、Claude は、案内のあとに、何についての質問の回答を待っているかを1行で書く
- 開発者が、数字が小さくならなかったことかエラーを書いたときは、Claude は、`$env:TEMP\kp-docker-compact\log.txt` を読んで原因を調査する
