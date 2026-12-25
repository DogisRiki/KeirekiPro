# セットアップの完了後に依頼されること

## AWS にログインできるようにする

1. Claude は、AWS の管理者に、IAM ユーザーを作成し、スマートフォンのパスキーと認証アプリを登録してもらったかを質問する。まだなら、先に AWS の管理者に依頼するよう書いて、返事を待つ
2. Claude は、`doc/インフラ設計/手順書/手動作業手順.md` の 1.1、1.2.2、1.2.3 を読み、その PC の OS のコマンドだけを、1つずつ依頼する
3. Claude は、`aws sts get-caller-identity` が自分の IAM ユーザーを返すことを確認する

## 管理者に本物のパスキーを登録する

開発環境の `admin@example.com` には、公開鍵の内容が無い仮のパスキーが付いている。ほかのユーザーを管理者にするか、管理者の権限を解除するときと、このユーザーの設定で本人確認の必要な変更をするときに、本物のパスキーが必要になる。

1. Claude は、`http://localhost:5173` が 200 を返すことを確認する。返らなければ、`finish.md` の「2. 開発環境を起動する」を行う
2. Claude は、次のコマンドの `<フォルダのパス>` に元のリポジトリのフォルダを書いて実行し、仮のパスキーを削除して2段階認証を有効にする。`UPDATE 1` と表示されればよい

   ```bash
   docker compose -f <フォルダのパス>/compose.yaml exec -T db psql -U postgres -d keireki_pro -c "WITH removed AS (DELETE FROM user_passkeys USING users WHERE user_id = users.id AND email = 'admin@example.com' AND public_key = '') UPDATE users SET two_factor_auth_enabled = TRUE WHERE email = 'admin@example.com'"
   ```

3. Claude は、次の操作を1回の返事にまとめて依頼する。最後に「完了したら『完了しました』と入力してください」と書く
   1. <http://localhost:5173> を開き、`admin@example.com` と初期パスワード(`start-dev.sh` の `[admin]` の行にある)でログインする
   2. <http://localhost:4566/_aws/ses> を開き、宛先が `admin@example.com` の最も新しいメールの6桁のコードを、画面に入力する
   3. パスキーの登録の画面で、自分の端末にパスキーを登録する
4. Claude は、登録するとパスワードが削除され、次からはパスキーでログインすることを書く。`[admin]` の行には、そのあとも初期パスワードが表示される

## API の説明画面から書き込む

1. Claude は、`http://localhost:8082` が 200 を返すことを確認する。返らなければ、`finish.md` の「2. 開発環境を起動する」を行う
2. Claude は、次の操作を1回の返事にまとめて依頼する。最後に「完了したら『完了しました』と入力してください」と書く
   1. <http://localhost:8082> を開き、`POST /api/auth/login` の「Try it out」を押し、メールアドレスとパスワードを入力して「Execute」を押す。200 が表示されればログインできている。`admin@example.com` と初期パスワードを使える。`admin@example.com` に本物のパスキーを登録したあとは、パスワードでログインできるほかのユーザーを使う
   2. ブラウザの開発者ツールを開き、Cookie `XSRF-TOKEN` の値をコピーする。Chrome では、「Application」のタブの「Cookies」の `http://localhost:8082` に表示される
   3. 使いたい `POST` `PUT` `PATCH` `DELETE` の「Try it out」を押し、ヘッダ `X-XSRF-TOKEN` の項目にコピーした値を入力して、「Execute」を押す
