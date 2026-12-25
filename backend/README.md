# プロジェクト構造ガイド

backend は Go で書き、機能のまとまりごとのパッケージに分けている。パッケージの決まりと依存の向きは `CLAUDE.md` に書いた。

## ディレクトリ構造

```
backend
|
+-- cmd/keirekipro           # 起動処理
|
+-- internal
|   +-- httpapi              # ルートの登録、エンドポイントの処理、ヘルスチェック(/healthz)
|   |   +-- gen              #   api/openapi.yaml から生成したコード
|   |   +-- middleware       #   共通のエンドポイントの処理(CORS、CSRF、セキュリティヘッダー、リクエストのログ)
|   +-- auth                 # 認証(ログイン、2段階認証、OIDC連携、メールの確認、パスワードの再設定)
|   +-- resume               # 職務経歴書(編集、PDF/Markdownの書き出し、バックアップ・リストア)
|   |   +-- templates        #   書き出しのひな形(html/template と text/template)
|   +-- users                # ユーザー(ユーザーの情報、プロフィール画像、パスワード、退会)
|   +-- platform             # 機能によらないパッケージ
|       +-- authctx          #   ログイン中のユーザーの受け渡し
|       +-- awsclient        #   S3・SES・Secrets Manager
|       +-- config           #   設定とシークレットの読み込み
|       +-- database         #   データベースへの接続
|       |   +-- sqlcgen      #     db/queries の SQL から生成したコード
|       +-- logging          #   ログの形
|       +-- migrate          #   マイグレーションの確認と適用、アプリ用のユーザーの権限
|       +-- pdf              #   PDFの生成(chromedp)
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

## テストの実行

worktree の最上位から、`run-check.sh` の領域 `backend` で動かす。

```
bash .claude/scripts/parallel/run-check.sh backend go test -race -count=1 ./internal/resume/...
bash .claude/scripts/parallel/run-check.sh backend make check
```
