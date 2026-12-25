# OIDCログイン設定手順（Google / GitHub）

本アプリケーションでは、Google および GitHub を使ったOIDCログイン機能が存在する。
利用には、各プロバイダーで発行したクライアントID・クライアントシークレットが必要。

---

## 1. クライアントID / クライアントシークレットの取得

Google および GitHub で、開発用の OAuth アプリケーションを、本番とは別に登録する。本番のクライアントIDとクライアントシークレットを、開発環境に使わない。

### Google の開発用の登録

1. [Google Cloud Console](https://console.cloud.google.com/projectcreate) を開き、プロジェクト名に `KeirekiPro Dev` と入れて「作成」を押す。本番のプロジェクト `KeirekiPro` の中には作らない
2. 画面上部のプロジェクトの選択で `KeirekiPro Dev` を選ぶ
3. [Google Auth Platform](https://console.cloud.google.com/auth/overview) を開いて「開始」を押し、次のとおりに入れて作成する
   - アプリ名: `KeirekiPro Dev`
   - ユーザーサポートメールと連絡先情報: 自分のメールアドレス
   - 対象: 「外部」
4. 左の「対象」を開き、「テストユーザー」の「Add users」で、開発環境のログインに使う Google アカウントのメールアドレスを足す
5. 左の「クライアント」を開いて「クライアントを作成」を押し、次のとおりに入れて「作成」を押す
   - アプリケーションの種類: 「ウェブ アプリケーション」
   - 名前: `KeirekiPro Dev`
   - 承認済みのリダイレクト URI: 下の「リダイレクトURI」の開発用のURIをすべて
6. 表示されたクライアントIDとクライアントシークレットを記録する。クライアントシークレットは、このときにしか表示されない

### GitHub の開発用の登録

1. [GitHub の OAuth Apps](https://github.com/settings/developers) を開き、「New OAuth App」を押す
2. 次のとおりに入れて「Register application」を押す
   - Application name: `KeirekiPro Dev`
   - Homepage URL: `http://localhost:5173`
   - リダイレクトURI: 下の「リダイレクトURI」の開発用のURIをすべて
3. Client ID を記録する。「Generate a new client secret」を押し、表示されたクライアントシークレットも記録する。クライアントシークレットは、このときにしか表示されない

### リダイレクトURI

- リダイレクトURIの設定には以下を使用する：
  - 開発用: `http://localhost:8080/api/auth/oidc/callback`
  - Claude が画面確認で起動する開発サーバ用: `http://localhost:<18080+番号>/api/auth/oidc/callback`
    - <番号> は、同時に動く backend ごとに変わり、1から、同時に実行する数の設定 `git config keirekipro.parallelSlots`(初期値1)までである。設定が1なら `http://localhost:18081/api/auth/oidc/callback` だけを足す。設定の数を増やしたときは、増えた番号の分も足す
- Google は、登録したリダイレクト先とポートまで同じでないとログインを断る。GitHub も断ることがある。そのため、上のリダイレクトURIを、すべて1つずつ登録する
  - Google: Google Cloud Console の OAuth クライアントの「承認済みのリダイレクト URI」に、「URI を追加」を押して1つずつ足す。足していないリダイレクト先では、Google が `エラー 400: redirect_uri_mismatch` の画面を出す
  - GitHub: OAuth App の設定の「Redirect URIs」の節で、「Add redirect URI」を押して増えた「Redirect URI」の項目に1つずつ足し、「Update application」を押す。OAuth App はリダイレクト先を10個まで登録できる([GitHub の説明](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/creating-an-oauth-app))。足していないリダイレクト先では、GitHub がログインを断って `error=redirect_uri_mismatch` を付けて戻す

---

## 2. `.env.local` ファイルの作成

`docker/localstack/.env.local` ファイルを作成し、接続情報を設定する。
```bash
cp docker/localstack/.env.local.example docker/localstack/.env.local
```

`.env.local`を編集し、実際の値を設定する。
```dotenv
GOOGLE_CLIENT_ID=<GoogleクライアントID>
GOOGLE_CLIENT_SECRET=<Googleクライアントシークレット>
GITHUB_CLIENT_ID=<GithubクライアントID>
GITHUB_CLIENT_SECRET=<Githubクライアントシークレット>
```

---

## 3. Secrets Managerの操作方法

※AWS CLI V2がローカルマシンにインストールされていることが前提

- シークレットの確認

    ```bash
    aws --endpoint-url=http://localhost:4566 --region ap-northeast-1 secretsmanager list-secrets
    ```

- シークレットの個別確認

    ```bash
    aws --endpoint-url=http://localhost:4566 --region ap-northeast-1 secretsmanager get-secret-value \
      --secret-id keirekipro/oidc
    ```

---

## 4. S3の操作方法

- バケット一覧を確認

    ```bash
    aws --endpoint-url=http://localhost:4566 --region ap-northeast-1 s3 ls
    ```

- オブジェクトの一覧を確認

    ```bash
    aws --endpoint-url=http://localhost:4566 --region ap-northeast-1 s3 ls s3://keirekipro-storage/
    ```

- ファイルをアップロード（例: dog.jpg を `profile/image/` にアップロード）

    ```bash
    aws --endpoint-url=http://localhost:4566 s3 cp ./dog.jpg s3://keirekipro-storage/profile/image/dog.jpg
    ```

- アップロードしたオブジェクトの一覧確認

    ```bash
    aws --endpoint-url=http://localhost:4566 s3 ls s3://keirekipro-storage/profile/image/
    ```

- オブジェクトをダウンロード（例: `profile/image/dog.jpg` をカレントディレクトリへ）

    ```bash
    aws --endpoint-url=http://localhost:4566 s3 cp s3://keirekipro-storage/profile/image/dog.jpg ./downloaded-dog.jpg
    ```

- オブジェクトを削除（例: `profile/image/dog.jpg`）

    ```bash
    aws --endpoint-url=http://localhost:4566 s3 rm s3://keirekipro-storage/profile/image/dog.jpg
    ```

- フォルダ全体を削除（例: `profile/image/` 配下すべて）

    ```bash
    aws --endpoint-url=http://localhost:4566 s3 rm s3://keirekipro-storage/profile/image/ --recursive
    ```

- バケットの中身をすべて一覧表示（再帰的）

    ```bash
    aws --endpoint-url=http://localhost:4566 s3 ls s3://keirekipro-storage/ --recursive
    ```

- バケット内のファイルサイズ込みで表示（サマリ情報）

    ```bash
    aws --endpoint-url=http://localhost:4566 s3 ls s3://keirekipro-storage/ --summarize --human-readable --recursive
    ```


---

## 5. SESの操作方法

- 送信元メールアドレスの確認

    ```bash
    aws --endpoint-url=http://localhost:4566 --region ap-northeast-1 ses list-identities
    ```

- テストメールの送信

    ```bash
    aws --endpoint-url=http://localhost:4566 --region ap-northeast-1 ses send-email \
      --from no-reply@keirekipro.click \
      --destination "ToAddresses=no-reply@keirekipro.click" \
      --message "Subject={Data=Test Email},Body={Text={Data=This is a test email.}}"
    ```

- メール内容の確認手順(コンテナ内で行う)

    1. 最新の送信メールファイル名を確認

        ```bash
        ls -lt /tmp/localstack/state/ses/
        ```

    2. ファイル内容を確認（例）

        ```bash
        python3 - <<'PY'
        import json, sys
        path = "/tmp/localstack/state/ses/1で取得したパス"
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        json.dump(data, sys.stdout, ensure_ascii=False, indent=2)
        print()
        PY
        ```
