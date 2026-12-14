# プロジェクト構造ガイド

backend は Go で書き、機能のまとまりごとのパッケージに分けている。パッケージの決まりと依存の向きは `CLAUDE.md` に書いた。

## ディレクトリ構造

```
backend
|
+-- cmd/keirekipro           # 起動の入口
|
+-- internal
|   +-- httpapi              # 経路の登録、受け口の処理、生きているかの確認(/healthz)
|   |   +-- gen              #   api/openapi.yaml から生成したコード
|   |   +-- middleware       #   共通の受け口の処理(CORS、CSRF、セキュリティヘッダー、要求のログ)
|   +-- auth                 # 認証(ログイン、2段階認証、OIDC連携、メールの確認、パスワードの再設定)
|   +-- resume               # 職務経歴書(編集、PDF/Markdownの書き出し、バックアップ・リストア)
|   |   +-- templates        #   書き出しのひな形(html/template と text/template)
|   +-- users                # ユーザー(利用者の情報、プロフィール画像、パスワード、退会)
|   +-- platform             # 機能によらない部品
|       +-- authctx          #   ログイン中の利用者の受け渡し
|       +-- awsclient        #   S3・SES・Secrets Manager
|       +-- config           #   設定と秘密の値の読み込み
|       +-- database         #   データベースへの接続
|       |   +-- sqlcgen      #     db/queries の SQL から生成したコード
|       +-- logging          #   ログの形
|       +-- migrate          #   表の形の履歴の確かめと適用、アプリ用の利用者の権限
|       +-- pdf              #   PDFの組み立て(chromedp)
|       +-- redisstore       #   Redisへの接続
|
+-- api/openapi.yaml         # APIの仕様書
|
+-- db
|   +-- migrations           # マイグレーションのSQL(アプリの起動の前に適用する)
|   +-- queries              # 問い合わせのSQL(sqlc の入力)
|
+-- assets
|   +-- fonts                # PDF出力用フォント
|   +-- mail                 # メールのひな形
|
+-- testdata/fixtures        # テストで使い回すデータ
```

## アプリケーションの起動方法

1. 作業フォルダの最上位で `start-dev.sh` を動かす
   - compose の `backend` のサービスが、`go run ./cmd/keirekipro migrate` でマイグレーションを適用してから、`go run ./cmd/keirekipro` で起動する
   - 設定は `KEIREKIPRO_ENV=dev` で読む

2. 起動後、以下のURLでAPIにアクセス可能：
   - API: `http://localhost:8080/api/`
   - 生きているかの確認: `http://localhost:8080/healthz`
   - APIの説明画面(Swagger UI): `http://localhost:8082/`

### テストの実行

作業フォルダの最上位から、`run-check.sh` の領域 `backend` で動かす。

```
bash .claude/scripts/parallel/run-check.sh backend go test -race -count=1 ./internal/resume/...
bash .claude/scripts/parallel/run-check.sh backend make check
```
