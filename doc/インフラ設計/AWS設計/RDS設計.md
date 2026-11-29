# RDS設計書

## 1. インスタンス設計

### 1.1 基本設定

| 項目 | 設定値 |
|------|--------|
| エンジン | PostgreSQL |
| エンジンバージョン | 17 |

※ Terraform の `engine_version` には、メジャーバージョンの `17` だけを書く。マイナーバージョンまで書くと、AWS が版を上げたあとに、Terraform が元の版に戻そうとして適用に失敗するためである。マイナーバージョンの上げ方は「6. メンテナンス設定」に書く。
| インスタンス識別子 | keirekipro-db |
| インスタンスクラス | db.t4g.micro |
| マルチAZ配置 | 無効 |
| デプロイオプション | シングルインスタンス |

### 1.2 ストレージ設定

| 項目 | 設定値 |
|------|--------|
| ストレージタイプ | gp3 |
| 割り当てストレージ | 20 GB |
| 最大ストレージ | 20 GB |
| ストレージの自動スケーリング | 無効 |
| プロビジョンドIOPS | 3,000（gp3デフォルト） |
| スループット | 125 MiB/s（gp3デフォルト） |

### 1.3 接続設定

| 項目 | 設定値 |
|------|--------|
| VPC | keirekipro-vpc |
| サブネットグループ | keirekipro-db-subnet-group |
| パブリックアクセス | 無効 |
| セキュリティグループ | keirekipro-rds-sg |
| ポート | 5432 |

## 2. サブネットグループ設計

| 項目 | 設定値 |
|------|--------|
| 名前 | keirekipro-db-subnet-group |
| 説明 | Subnet group for KeirekiPro RDS |
| VPC | keirekipro-vpc |
| サブネット | keirekipro-private-1a, keirekipro-private-1c |

## 3. パラメータグループ設計

| 項目 | 設定値 |
|------|--------|
| パラメータグループ名 | keirekipro-db-params |
| ファミリー | postgres17 |

### 3.1 カスタムパラメータ

| パラメータ名 | 設定値 | 説明 |
|-------------|--------|------|
| timezone | Asia/Tokyo | データベースのタイムゾーン。日本時間でタイムスタンプを扱う |
| log_statement | none | 実行されたSQL文のログ出力設定。本番環境ではセキュリティとパフォーマンスの観点から無効化 |
| log_min_duration_statement | 1000 | 指定ミリ秒以上かかったクエリをログ出力。1秒以上のスロークエリを記録しパフォーマンス問題の調査に使用 |

## 4. 認証設定

| 項目 | 設定値 |
|------|--------|
| マスターユーザー名 | keirekipro_master |
| マスターパスワード | Terraformの`random_password`で生成（32文字、特殊文字なし） |
| IAMデータベース認証 | 無効 |

## 5. バックアップ設定

| 項目 | 設定値 |
|------|--------|
| 自動バックアップ | 有効 |
| バックアップ保持期間 | 7日 |
| バックアップウィンドウ | 22:55-23:25 UTC（JST 07:55-08:25） |
| スナップショットのコピータグ | 有効 |

※ RDSは停止中に自動バックアップを取らない。そのため、バックアップウィンドウはRDSが動いている時間（JST 07:50-20:05）に置き、メンテナンスウィンドウと重ならないようにする。

## 6. メンテナンス設定

| 項目 | 設定値 |
|------|--------|
| 自動マイナーバージョンアップグレード | 有効 |
| メンテナンスウィンドウ | Tue:23:30-Wed:00:00 UTC（JST 水08:30-09:00） |

※ RDSは平日の定時の起動から停止までの間（JST 07:50-20:05）しか動かず、停止中は予定されていた保守が取り消される。そのため、メンテナンスウィンドウはRDSが動いている時間に置く。

### 6.1 マイナーバージョンの上がり方

AWS は、メジャーバージョンごとに、自動で上げる先のマイナーバージョンを1つ決める。自動マイナーバージョンアップグレードは、今の版より新しい版を AWS が上げる先に決めているときだけ、メンテナンスウィンドウの中で版を上げる。AWS が上げる先を決めていない版では、自動の版上げは起きない。2026年10月には、サポートの切れた 17.4 から上げる先が無く、本番の RDS が 17.4 のまま残った。

今の版から自動で上げる先の版は、次のコマンドで確かめる。`AutoUpgrade` が `True` の行の版が、自動で上げる先の版である。`True` の行が無いときは、手で版を上げる。

```bash
aws rds describe-db-engine-versions --engine postgres --engine-version <今の版> --include-all --region ap-northeast-1 --query "DBEngineVersions[*].ValidUpgradeTarget[*].{AutoUpgrade:AutoUpgrade,EngineVersion:EngineVersion}" --output table
```

手で版を上げるときは、RDS が動いている時間に、次のコマンドを打つ。`<上げる先の版>` には、上のコマンドの表にある 17 系の版を入れる。コマンドを打つとすぐに版上げが始まり、版上げの間、RDS はおよそ10分止まる。Terraform の `engine_version` はメジャーバージョンだけを書いているので、手で版を上げても Terraform に差分は出ない。

```bash
aws rds modify-db-instance --db-instance-identifier keirekipro-db --engine-version <上げる先の版> --apply-immediately --region ap-northeast-1 --profile keirekipro-admin
```

版上げが終わったかは、次のコマンドで確かめる。出力が `["available", "<上げる先の版>", {}]` になれば、版上げは終わっている。

```bash
aws rds describe-db-instances --db-instance-identifier keirekipro-db --region ap-northeast-1 --query "DBInstances[0].[DBInstanceStatus,EngineVersion,PendingModifiedValues]" --output json
```

## 7. モニタリング設定

| 項目 | 設定値 |
|------|--------|
| 拡張モニタリング | 無効 |
| Performance Insights | 無効 |
| CloudWatch Logsエクスポート | 無効 |

## 8. 暗号化設定

| 項目 | 設定値 |
|------|--------|
| 保管時の暗号化 | 有効 |
| KMSキー | AWS管理キー（aws/rds） |

## 9. 削除保護設定

| 項目 | 設定値 |
|------|--------|
| 削除保護 | 有効 |
| 最終スナップショット | 有効 |
| 最終スナップショット識別子 | keirekipro-db-final-snapshot |

※ 削除保護を有効にすることで、Terraformやマネジメントコンソールからの誤操作によるRDSインスタンスの削除を防止する。削除する場合は、先に削除保護を無効化する手順が必要となる。

## 10. 初期データベース設計

| 項目 | 設定値 |
|------|--------|
| 初期データベース名 | keireki_pro |
| 文字セット | UTF8 |
| 照合順序 | en_US.UTF-8 |

## 11. ユーザー設計

### 11.1 マスターユーザー（アプリケーションでも使用）

| 項目 | 設定値 |
|------|--------|
| ユーザー名 | keirekipro_master |
| パスワード管理 | Terraformの`random_password`で生成 |
| パスワード保管 | Secrets Manager（keirekipro/rds） |
| 用途 | データベース管理作業、アプリケーションからの接続 |

※ ポートフォリオ用途のため、運用簡素化を優先しマスターユーザーをアプリケーションからも使用する。本番運用では最小権限の原則に従いアプリケーション専用ユーザーを作成することを推奨。

### 11.2 テーブル構築・マスタデータ挿入

| 項目 | 設定値 |
|------|--------|
| マイグレーションツール | backend の部品 `internal/platform/migrate`(履歴の表は `flyway_schema_history` の形) |
| 実行タイミング | アプリケーション起動時 |
| マイグレーションファイル配置 | backend/db/migrations/ |
| 実行ユーザー | keirekipro_master |

## 12. Secrets Manager連携

### 12.1 シークレット設計

| シークレット名 | 用途 | 管理方法 |
|---------------|------|---------|
| keirekipro/rds | アプリケーションからのDB接続情報 | Terraformで作成・値設定 |
