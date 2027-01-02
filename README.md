# KeirekiPro

エンジニア向け職務経歴書作成Webアプリケーション

## 概要

エンジニアが職務経歴書を効率的に作成・管理するためのWebアプリケーションです。
プロジェクトごとの技術スタックや実績を詳細に記録し、職務経歴書のプレビュー確認、PDF／Markdown形式での出力、バックアップ／リストアができます。

**URL**: https://app.keirekipro.click

## アーキテクチャ

### 本番環境構成

```mermaid
flowchart TB
    user[ユーザーのブラウザ]
    r53[Route 53<br>ドメインの名前解決]
    cf[CloudFront<br>WAF と ACM の証明書を付ける]
    front[S3<br>frontend のファイル]
    storage[S3<br>プロフィール画像と問い合わせのメール]

    subgraph vpc[VPC 東京リージョン]
        alb[ALB 内部向け<br>プライベートサブネット]
        ecs[ECS Fargate<br>backend のコンテナ<br>パブリックサブネット]
        rds[(RDS PostgreSQL<br>プライベートサブネット)]
        valkey[(ElastiCache Serverless Valkey<br>プライベートサブネット)]
    end

    sch[EventBridge Scheduler<br>平日の起動と停止]
    ext[Google と GitHub<br>外部アカウントのログイン]
    ses[SES<br>メールの送信と受け取り]
    aws[Secrets Manager<br>ECR]
    eb[EventBridge<br>SES の結果を受ける規則]
    sqs[SQS<br>SES の結果のキュー]
    mailq[SQS<br>問い合わせのメールのキュー]
    sender[問い合わせをする人]
    cw[CloudWatch<br>ログと警報]
    sns[SNS<br>警報のメール]
    ct[CloudTrail<br>ファイルの読み書きの記録]
    logs[S3<br>通信と読み書きの記録]

    user --> r53
    user -->|HTTPS| cf
    cf -->|画面| front
    cf -->|/api/*| alb
    alb -->|8080| ecs
    ecs --> rds & valkey & storage & ses & aws & cw & ext
    ses -->|メールの結果| eb
    eb --> sqs
    ecs -->|結果を読む| sqs
    sender -->|メール| ses
    ses -->|届いたメールを保存| storage
    storage -->|保存の知らせ| mailq
    ecs -->|知らせを読む| mailq
    cw --> sns
    sch -.-> ecs & rds
    storage --> ct
    cf & vpc & ct -->|記録| logs
```

| レイヤー | サービス | 用途 |
|---------|---------|------|
| CDN/WAF | CloudFront, WAF | コンテンツ配信、DDoS対策、SQLインジェクション対策 |
| フロントエンド | S3 | React SPAホスティング |
| ロードバランサー | ALB | HTTPS終端、リクエスト振り分け |
| コンピューティング | ECS Fargate | バックエンドAPIコンテナ実行 |
| コンテナイメージ | ECR | バックエンドAPIのイメージの保管 |
| データベース | RDS PostgreSQL | データ永続化 |
| キャッシュ | ElastiCache for Valkey | 2FAコード・パスワードリセットトークン・パスキーのやり取り・OIDCセッション等の一時保存 |
| ストレージ | S3 | プロフィール画像、受け取った問い合わせのメール等の保存 |
| メール | SES | メール認証、パスワードリセット、パスキーの再登録、各種通知、管理者からのお知らせのメール |
| メールの結果 | EventBridge, SQS | SES が送ったメールが届いたかどうかの結果を、キューに入れてアプリに渡す |
| 問い合わせのメール | SES, S3, SQS | 問い合わせ先に届いたメールを受け取って保存し、アプリが所有者に転送する |
| DNS/証明書 | Route 53, ACM | ドメイン管理、SSL/TLS証明書 |
| シークレット管理 | Secrets Manager | 認証情報の安全な管理 |
| 監視 | CloudWatch, SNS | ログ収集、メトリクス監視、警報のメール通知 |
| 通信の記録 | S3, CloudTrail | WAF・CloudFront・VPCの通信の記録と、S3のファイルの読み書きの記録の保存(90日以内に消す) |
| 起動と停止 | EventBridge Scheduler | 平日の定時にECSとRDSを起動し、停止する |

### 開発環境構成

Docker Composeで8コンテナを起動します。

| コンテナ | 用途 |
|---------|------|
| backend (Go) | バックエンドAPI開発 |
| api-docs (Swagger UI) | 開発環境のAPIの説明画面 |
| frontend (React) | フロントエンド開発 |
| terraform | IaC開発 |
| db (PostgreSQL) | データベース |
| redis (Valkey) | キャッシュ |
| localstack | AWS サービスエミュレーション（S3, Secrets Manager, SES） |
| dind | testcontainers-go用Docker-in-Docker |

### CI/CDパイプライン

プルリクエストは3つの系統で並列に検査され、すべて成功すると自動でマージされます。本番環境には、人間が手動で実行したときだけ反映されます。

```mermaid
flowchart LR
    PR[プルリクエスト]
    Q[系統1: 品質の検査<br>テスト、静的解析、<br>ビルド、脆弱性の検査]
    Z[系統2: ずるの検査<br>テストを飛ばす変更や<br>検査を外す変更の検知]
    H[系統3: 人間の承認<br>影響の大きい変更だけ<br>所有者の承認を待つ]
    M[3系統がすべて成功したら<br>mainブランチへ自動マージ]
    D[本番環境<br>人間が手動で実行したときだけ反映]

    PR --> Q & Z & H --> M --> D
```

| 特徴 | 説明 |
|------|------|
| OIDC認証 | GitHub ActionsからAWSへのアクセスキーレス認証 |
| 変更検知 | paths-filterによる変更ファイルに応じた条件付き実行 |
| 検証済みリリース | 本番デプロイの対象は、CIがすべて成功したmainブランチの成果物に限定される |
| Build once / Deploy same artifact | Frontendのproduction buildをCIで行い、検証済みartifactを配布・rollbackに再利用 |
| ローリングアップデート | ECSサービスの無停止デプロイと回路ブレーカーによるbackend自動rollback |
| キャッシュ無効化 | フロントエンド配布・rollback時のCloudFrontキャッシュ自動無効化 |
| State管理 | Terraform StateのS3保存と、同じS3に置くロック用のファイルによるロック制御 |

### セキュリティ対策

- CloudFront → ALB間のオリジン検証（カスタムヘッダー）
- WAFによるAWSマネージドルール適用（SQLi、XSS、悪意あるBot対策）
- プライベートサブネットへのバックエンド配置
- Secrets Managerによる認証情報の一元管理
- HTTPS強制、HttpOnly/Secure Cookie設定
- CSRF対策（トークンベース）
- 認証トークンのサーバー側失効制御

## 技術スタック

### フロントエンド

| カテゴリ | 技術 |
|---------|------|
| 言語 | TypeScript |
| フレームワーク | React 19 |
| ビルドツール | Vite |
| パッケージマネージャー | pnpm |
| 状態管理 | TanStack Query, 自前の状態の保存先(`src/lib/store.ts`) |
| UIライブラリ | MUI (Material-UI) |
| ルーティング | React Router v8 |
| テスト | Vitest, Testing Library |
| カバレッジ | Vitest Coverage V8 |
| リンター | oxlint |
| フォーマッター | oxfmt |
| アナリティクス | Google Analytics 4 |

### バックエンド

| カテゴリ | 技術 |
|---------|------|
| 言語 | Go 1.27 |
| HTTP | net/http, oapi-codegen (OpenAPIの仕様書からエンドポイントのコードを生成) |
| データアクセス | pgx, sqlc (SQLから問い合わせのコードを生成) |
| マイグレーション | アプリの起動の前に埋め込んだSQLを適用する自前のパッケージ (履歴の表 flyway_schema_history の形を引き継ぐ) |
| 認証 | JWT (golang-jwt), パスキー (go-webauthn), bcrypt (golang.org/x/crypto), OIDC |
| PDF生成 | chromedp (Headless Chromium) |
| テンプレートエンジン | html/template, text/template |
| AWS連携 | AWS SDK for Go v2 (S3, SES, SQS, Secrets Manager) |
| Redis | go-redis |
| API仕様 | OpenAPI 3 (開発環境のSwagger UIで表示) |
| ログ | log/slog (JSON) |
| テスト | go test, testcontainers-go |
| アーキテクチャテスト | depguard (golangci-lint) |
| カバレッジ | go-test-coverage |
| ミューテーションテスト | Gremlins |
| ビルドツール | make, go build |
| 静的解析 | golangci-lint, govulncheck |
| フォーマッター | gofumpt, goimports |

### インフラ/DevOps

| カテゴリ | 技術 |
|---------|------|
| クラウド | AWS |
| IaC | Terraform |
| CI/CD | GitHub Actions |
| コンテナ | Docker, ECR, ECS Fargate |
| 監視 | CloudWatch Logs |
| 静的解析 | tflint, Checkov |

## 設計

### バックエンド

Goで標準的な、機能のまとまりごとのパッケージに分けています。依存の向きは、起動処理からHTTPのエンドポイント、機能のパッケージ、機能によらないパッケージへの一方向とし、golangci-lintのdepguardが機械的に検査します。HTTPのエンドポイントの型はOpenAPIの仕様書から、データベースへの問い合わせのコードはSQLから生成します。

### フロントエンド

[Bulletproof React](https://github.com/alan2207/bulletproof-react)の構成にならい、認証や職務経歴書などの機能ごとに、API通信、画面のコンポーネント、状態の管理をまとめています。複数の機能で使うコンポーネントは共通のディレクトリに置き、ページは機能のコンポーネントを組み合わせて作ります。

## 規模

| 項目 | 数量 |
|------|------|
| APIエンドポイント | 73 |
| データベーステーブル | 23 |

## ディレクトリ構成

```
keirekipro/
├── frontend/                 # フロントエンド (React/TypeScript)
├── backend/                  # バックエンド (Go)
│   ├── Makefile              #   品質チェックを動かすスクリプト(CODEOWNERS保護)
│   └── .golangci.yml         #   静的解析と依存の向きの検査の設定(CODEOWNERS保護)
├── terraform/                # インフラ定義
├── .github/                  # CI/CDと品質検査のワークフロー(CODEOWNERSが一部を保護)
│   ├── workflows/            #   CI・品質検査・リリース・定期実行の各定義
│   ├── scripts/              #   ワークフローから呼び出す検査スクリプト
│   └── CODEOWNERS            #   保護対象ファイルの定義
├── .claude/                  # Claude Codeの設定(スキル・フック)
├── .agents/                  # ほかの AI に .claude/skills/ の手順を案内するファイル(自動で作る)
├── .kiro/                    # プロジェクト知識と文書の書き方の決まり
├── docker/                   # Docker設定
├── doc/                      # 設計図・手順書
├── AGENTS.md                 # AIエージェント向けプロジェクトガイド
├── CLAUDE.md                 # Claude Code に AGENTS.md を読み込ませるファイル
├── REVIEW.md                 # /code-review のカスタマイズ
└── compose.yaml
```

## 開発スタイル(AI駆動開発)

本プロジェクトでは、AIコーディングエージェントのClaude Codeが実装からマージまでを担う、自動化された開発パイプラインを採用しています。人間はコードそのものをレビューせず、作るものの判断とリリースの判断に専念します。コードの品質は、テスト・静的解析・カバレッジ基準といった自動チェックの積み重ねで担保します。

開発の流れは次のとおりです。人間が手を動かすのは青の5箇所だけで、それ以外はAIと自動チェックが進めます。

```mermaid
flowchart LR
    H1["👤 人間<br/>/request で壁打ちして<br/>作るものを決める"]
    A0["🤖 AI<br/>要望をIssueに起票"]
    H5["👤 人間<br/>/start を実行して<br/>着手させる"]
    A3["🤖 AI<br/>コードを調べ<br/>問いか方針の確認が<br/>要るかを決める"]
    H6["👤 人間<br/>問いか方針の案に<br/>答える"]
    A2["🤖 AI<br/>実装・テスト"]
    A1["🤖 別のAI<br/>合格の条件とコメントを<br/>1つずつ判定"]
    A4["🤖 AI<br/>PR作成"]
    C1["⚙️ 自動チェック<br/>品質・検査回避・脆弱性"]
    H4["👤 人間<br/>承認"]
    M["✅ 自動マージ"]
    H3["👤 人間<br/>動作確認して<br/>リリース実行"]

    H1 --> A0 --> H5 --> A3
    A3 -->|要る| H6 --> A2
    A3 -->|要らない| A2
    A2 --> A1 --> A4 --> C1 --> M --> H3
    C1 -->|影響の大きい変更のみ| H4 --> M

    classDef human fill:#dbeafe,stroke:#1d4ed8
    classDef ai fill:#f3e8ff,stroke:#7c3aed
    classDef auto fill:#dcfce7,stroke:#15803d
    class H1,H3,H4,H5,H6 human
    class A0,A1,A2,A3,A4 ai
    class C1,M auto
```

青 = 人間、紫 = AI、緑 = 自動です。

### 人間とAIの分担

人間が行うのは次の5つです。

| 人間の作業 | 内容 |
|---|---|
| 作るものを決める | `/request` で壁打ちを始め、何を作るか・何を直すかを決める。AIが最後に示す、決まったことの一覧を確認する |
| 着手させて、問いに答える | `/start` でIssueに着手させる。Issueの本文だけでは決まらないことがあるときはAIが問いを出し、仕組みの追加のような大きな変更のときはAIがどう作るかの方針を1枚の HTML で示すので、読んで答える。どちらも無ければ、AIはそのまま実装する |
| 仕組みを監査する | 自動チェックが正しく機能し続けているかを、監査の通知Issueと定期の点検で確かめる。人間は Claude Code に `/audit` と送り、Claude が調べて、すり抜けた問題をチェックの追加・強化につなげる([監査手順](doc/開発フロー/監査手順.md)) |
| 影響の大きい変更を承認する | DBマイグレーション・ビルド設定・ライブラリの入手先・チェック設定の変更を含むプルリクエストと、画面を変えたプルリクエストに限り、承認ボタンを押す |
| リリースを判断する | 本番デプロイの前にローカル環境で動作を確かめ、問題がなければデプロイを手動で実行する |

それ以外の作業(実装・テスト・コミット・プルリクエストの作成・レビュー指摘への対応)はClaude Codeが行います。

## 詳しい文書

| 文書 | 内容 |
|---|---|
| [ER図](doc/設計図/ER図.md) | データベースの表と、表どうしの関係 |
| [パッケージ図](doc/設計図/パッケージ図.md) | backendのパッケージと、読み込みの向き |
| [手動作業手順](doc/インフラ設計/手順書/手動作業手順.md) | 本番の基盤を1から作るときに、AWSなどで手で行う作業 |
| [基盤構築手順](doc/開発フロー/基盤構築手順.md) | GitHubとClaude Codeの設定を含む、基盤を1から作る手順 |
| [参加者セットアップ手順](doc/開発フロー/参加者セットアップ手順.md) | 初めて開発に参加する人の準備 |
| [並行作業の手順](doc/開発フロー/並行作業の手順.md) | 複数の作業を同時に進める方法 |
| [監査手順](doc/開発フロー/監査手順.md) | 検査の仕組みの点検、知らせを受けたときの対応、API キーや秘密鍵の取り替えなど、基盤を作り終えたあとの作業を Claude に任せるときに送る文 |
