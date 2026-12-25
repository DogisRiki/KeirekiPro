# 最終確認

人にしかできない設定が完了したあとに、Claude が行う。途中で失敗したら、原因を調査して修正し、修正できないものだけを1つずつ依頼する。

## 1. 設定が適用されているかを確認する

1. Claude は、`.claude/settings.json` の最後に空の行を1つ追加する Edit を1回だけ実行する。フックがブロックすれば正常である。ブロックされなかったら、`git restore .claude/settings.json` で元に戻し、`steps.md` の「Claude の設定を守るプログラムをインストールする」を依頼する。ブロックされたときも、`git status --short .claude/settings.json` に何も表示されないことを確認する
2. Claude は、`gh api user --jq .login` を実行し、`DogisRiki-bot` が返ることを確認する。返らなければ、アプリを再起動して `/setup` と入力するよう依頼する

## 2. 開発環境を起動する

1. Claude は、元のリポジトリのフォルダにある `start-dev.sh` を `bash <フォルダのパス>/start-dev.sh` で実行する。初めての起動はコンテナのビルドで数分かかるので、バックグラウンドで実行する
2. 出力を読む。`[frontend] ready` か `[frontend] already running` が表示されれば起動できている
   - `[oidc] 誤り` の下に書かれた場所が、クライアントIDかクライアントシークレットなら、`setup.sh` の `google` か `github-login` を、リダイレクトURIなら、`docker/README.md` の「リダイレクトURI」の登録を再実行するよう依頼する
   - `[oidc] 確かめられなかった` のときは、書かれた理由を確認して、再実行する
   - LocalStack が起動しないときは、`docker compose logs --tail 50 localstack` を読む。認証トークンの間違いなら、`setup.sh` の `localstack` を再実行するよう依頼する
3. 値が再入力されたら、元のリポジトリのフォルダの `compose.yaml` を指定して、値を読み込ませる

   ```bash
   docker compose -f <フォルダのパス>/compose.yaml up -d --force-recreate localstack && docker compose -f <フォルダのパス>/compose.yaml restart backend
   ```

4. Claude は、同じ `compose.yaml` を指定した `docker compose ps localstack` が `Up` であること、`http://localhost:8080/healthz` が `{"status":"UP"}` を返すこと、`http://localhost:5173` と `http://localhost:8082` が 200 を返すことを確認する。返らなければ、`docker compose logs --tail 50 backend` の `[dev-server]` の行とその上の行で理由を読む

## 3. 週1回の振り返りを登録する

Claude は、`weekly-retro` のスキルの「登録」に従う。登録済みなら何もしない。「権限を自動に変更する」操作が必要なときだけ、次の節の操作を依頼する。

### 権限を自動に変更する

1. アプリの左の一覧で「スケジュール済みタスク」を押す。「ライブラリ」の画面の「スケジュール済み」のタブが開く
2. 「KeirekiPro Weekly Retro」の名前の右にある「…」を押し、「編集」を選ぶ。「スケジュール済みタスクを編集」の画面が開く
3. 「指示」の入力項目の下で、「ワークツリー」の右にある、盾の絵の付いた「手動」を押す。「権限」の一覧が開く
4. 「自動」を選ぶ。「自動」が無いときは、一覧に表示された項目を Claude に送る
5. 「ワークツリー」のチェックは付けないままにする。チェックを付けると、定期タスクが開始されないおそれがある
6. 「保存」を押す
7. もう一度「編集」を開き、手順3で押した場所に「自動」と表示されることを確認する。「手動」のままなら、手順3から再実行する

## 4. 完了したことを書く

Claude は、次のことだけを書く。

- 「セットアップが完了しました」の1文
- 画面 <http://localhost:5173> と、API の説明画面 <http://localhost:8082>
- `start-dev.sh` の `[admin]` の行にある、管理者のメールアドレスと初期パスワード
- 次回からの起動のコマンド。どの OS でも、リポジトリのフォルダで `bash start-dev.sh`(Windows では PowerShell 7 で実行する)
- PR の承認は、自分のアカウントでログインしたブラウザで行うこと
