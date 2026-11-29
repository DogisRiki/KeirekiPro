# ECS・ECR設計書

## 1. ECRリポジトリ設計

### 1.1 リポジトリ基本設定

| 項目 | 設定値 |
|------|--------|
| リポジトリ名 | keirekipro-backend |
| イメージタグのミュータビリティ | IMMUTABLE |
| 暗号化 | AES-256（AWS管理キー） |
| スキャン設定 | プッシュ時スキャン有効 |

### 1.2 ライフサイクルポリシー

```json
{
  "rules": [
    {
      "rulePriority": 1,
      "description": "最新5世代のイメージを保持",
      "selection": {
        "tagStatus": "any",
        "countType": "imageCountMoreThan",
        "countNumber": 5
      },
      "action": {
        "type": "expire"
      }
    }
  ]
}
```

## 2. ECSクラスター設計

### 2.1 クラスター基本設定

| 項目 | 設定値 |
|------|--------|
| クラスター名 | keirekipro-cluster |
| キャパシティプロバイダー | FARGATE, FARGATE_SPOT |
| デフォルトキャパシティプロバイダー戦略 | FARGATE: weight=1 |
| Container Insights | 無効 |

## 3. タスク定義設計

### 3.1 タスク定義基本設定

| 項目 | 設定値 |
|------|--------|
| タスク定義ファミリー名 | keirekipro-backend-task |
| 起動タイプ互換性 | FARGATE |
| ネットワークモード | awsvpc |
| CPU | 256（0.25 vCPU） |
| メモリ | 2048 MiB（2 GiB） |
| タスク実行ロール | keirekipro-ecs-task-execution-role |
| タスクロール | keirekipro-ecs-task-role |
| オペレーティングシステムファミリー | LINUX |
| CPUアーキテクチャ | ARM64 |

### 3.2 コンテナ定義

| 項目 | 設定値 |
|------|--------|
| コンテナ名 | keirekipro-backend |
| イメージ | {AWS_ACCOUNT_ID}.dkr.ecr.ap-northeast-1.amazonaws.com/keirekipro-backend:latest |
| 必須コンテナ | はい |
| ポートマッピング | 8080/tcp |
| stopTimeout | 120秒 |

### 3.3 リソース制限

| 項目 | 設定値 |
|------|--------|
| CPU（ハード制限） | 256 |
| メモリ（ハード制限） | 2048 MiB |
| メモリ（ソフト制限） | 1792 MiB |

### 3.4 環境変数

| 変数名 | 値 | 説明 |
|--------|-----|------|
| TZ | Asia/Tokyo | タイムゾーン |
| KEIREKIPRO_ENV | prod | 動かす環境の名前(設定の既定の値を環境ごとに選ぶ) |

### 3.5 シークレット参照

| 変数名 | 参照先（Secrets Manager ARN） |
|--------|-------------------------------|
| ※起動のときに backend が AWS SDK で名前を指して読む | keirekipro/rds |
| ※起動のときに backend が AWS SDK で名前を指して読む | keirekipro/redis |
| ※起動のときに backend が AWS SDK で名前を指して読む | keirekipro/jwt |
| ※起動のときに backend が AWS SDK で名前を指して読む | keirekipro/oidc/google |
| ※起動のときに backend が AWS SDK で名前を指して読む | keirekipro/oidc/github |

### 3.6 ログ設定

| 項目 | 設定値 |
|------|--------|
| ログドライバー | awslogs |
| awslogs-group | /ecs/keirekipro-backend |
| awslogs-region | ap-northeast-1 |
| awslogs-stream-prefix | ecs |

### 3.7 ヘルスチェック

| 項目 | 設定値 |
|------|--------|
| コマンド | CMD-SHELL, curl -f http://localhost:8080/healthz \|\| exit 1 |
| 間隔 | 30秒 |
| タイムアウト | 5秒 |
| 開始期間 | 180秒 |
| リトライ回数 | 3回 |

## 4. サービス設計

### 4.1 サービス基本設定

| 項目 | 設定値 |
|------|--------|
| サービス名 | keirekipro-backend-service |
| クラスター | keirekipro-cluster |
| 起動タイプ | FARGATE |
| プラットフォームバージョン | LATEST |
| 希望タスク数 | 0 |
| 最小ヘルス率 | 100% |
| 最大率 | 200% |

### 4.2 ネットワーク設定

| 項目 | 設定値 |
|------|--------|
| VPC | keirekipro-vpc |
| サブネット | keirekipro-public-1a, keirekipro-public-1c |
| セキュリティグループ | keirekipro-ecs-sg |
| パブリックIPの自動割り当て | 有効 |

### 4.3 ロードバランサー設定

| 項目 | 設定値 |
|------|--------|
| ロードバランサータイプ | Application Load Balancer |
| ターゲットグループ | keirekipro-backend-tg |
| コンテナ名 | keirekipro-backend |
| コンテナポート | 8080 |
| ヘルスチェック猶予期間 | 180秒 |

### 4.4 デプロイ設定

| 項目 | 設定値 |
|------|--------|
| デプロイメントタイプ | ローリングアップデート |
| デプロイメント回路ブレーカー | 有効 |
| ロールバック | 有効 |
| 最小ヘルス率 | 100% |
| 最大率 | 200% |

※デプロイ時の挙動
- 新タスク起動およびヘルスチェック通過後、旧タスクをALBターゲットグループから登録解除する
- 登録解除遅延（120秒）の間、進行中リクエストの完了を待機する
- 登録解除完了後、ECSがSIGTERMを送信し、backend のgraceful shutdown（最大90秒）でリクエスト完了後にプロセスを終了する
- stopTimeout（120秒）を超えた場合はSIGKILLで強制終了する

### 4.5 オートスケーリング設定

| 項目 | 設定値 |
|------|--------|
| 最小タスク数 | 1 |
| 最大タスク数 | 2 |
| スケーリングポリシータイプ | ターゲット追跡 |

#### スケールアウトポリシー

| 項目 | 設定値 |
|------|--------|
| メトリクス | ECSServiceAverageCPUUtilization |
| ターゲット値 | 60% |
| スケールアウトクールダウン | 300秒 |
| スケールインクールダウン | 300秒 |

## 5. Dockerfile設計

### 5.1 マルチステージビルド構成

```dockerfile
# 組み立ての工程(文脈は ./backend)
FROM golang:1.27.4-trixie AS builder
ARG TARGETARCH
ARG VERSION=dev
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY migrations.go mailtemplates.go ./
COPY cmd cmd
COPY internal internal
COPY db/migrations db/migrations
COPY assets/mail assets/mail
RUN CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} go build -trimpath \
        -ldflags="-s -w -X main.version=${VERSION}" \
        -o /out/keirekipro ./cmd/keirekipro

# 実行の工程(PDF を作る Chromium の入った土台)
FROM chromedp/headless-shell
RUN apt-get update && \
    apt-get upgrade -y --no-install-recommends && \
    apt-get install -y --no-install-recommends ca-certificates curl fontconfig && \
    rm -rf /var/lib/apt/lists/*
COPY assets/fonts/NotoSansJP-Regular.ttf assets/fonts/NotoSansJP-Bold.ttf \
     assets/fonts/NotoSerifJP-Regular.ttf assets/fonts/NotoSerifJP-Bold.ttf \
     /usr/share/fonts/keirekipro/
COPY assets/fonts.conf /etc/fonts/local.conf
RUN fc-cache -f
RUN groupadd --system --gid 10001 keirekipro && \
    useradd --system --uid 10001 --gid keirekipro --create-home --home-dir /home/keirekipro \
        --shell /usr/sbin/nologin keirekipro
COPY --from=builder /out/keirekipro /app/keirekipro
USER 10001:10001
WORKDIR /app
EXPOSE 8080
ENTRYPOINT ["/app/keirekipro"]
```

正は `docker/backend/Dockerfile.prod` である。土台のイメージの版は digest で固定し、Dependabot が更新を届ける。
マイグレーションの SQL とメールのひな形はプログラムに埋め込み、PDF のフォントは `backend/assets/fonts/` の4つのファイルを置く。

### 5.2 ビルド設定

| 項目 | 設定値 |
|------|--------|
| ベースイメージ（ビルド） | golang(版は `backend/go.mod` の toolchain と同じ) |
| ベースイメージ（実行） | chromedp/headless-shell(Debian trixie-slim と Chromium) |
| 実行ユーザー | keirekipro(uid 10001、非root) |
| 公開ポート | 8080 |

## 6. CloudWatch Logs設計

### 6.1 ロググループ設計

| 項目 | 設定値 |
|------|--------|
| ロググループ名 | /ecs/keirekipro-backend |
| 保持期間 | 14日 |
| 暗号化 | AWS管理キー |
