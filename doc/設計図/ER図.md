# ER図

本番のデータベースの表と、表どうしの関係を示す。列と型は `backend/db/migrations/` のSQLをすべて当てたあとの形である。
`PK` は主キー、`FK` は外部キー、`UK` は重複を許さない列を表す。

## ユーザーと認証

```mermaid
erDiagram
    direction LR

    users ||--o{ user_auth_providers : user_id
    users ||--o{ user_roles : user_id
    roles ||--o{ user_roles : role_id
    users ||--o| user_token_versions : user_id

    users["users ユーザー"] {
        uuid id PK "識別子"
        varchar(255) email UK "メールアドレス(NULL可)"
        varchar(255) password "パスワード(NULL可)"
        varchar(255) username "ユーザー名(NULL可)"
        varchar(255) profile_image "プロフィール画像(NULL可)"
        boolean two_factor_auth_enabled "二段階認証設定"
        timestamp(6) created_at "作成日時"
        timestamp(6) updated_at "更新日時"
        timestamp email_verified_at "メールアドレスを確認した日時(NULL可)"
        varchar(255) pending_email "確認が終わっていない変更後のメールアドレス(NULL可)"
    }
    user_auth_providers["user_auth_providers 外部認証連携"] {
        uuid id PK "識別子"
        uuid user_id FK "ユーザーID"
        varchar(50) provider_name "プロバイダー名"
        varchar(255) provider_user_id "プロバイダ側ユーザーID"
        timestamp(6) created_at "作成日時"
        timestamp(6) updated_at "更新日時"
    }
    user_roles["user_roles ユーザー-ロール紐付け"] {
        uuid user_id PK, FK "ユーザーID"
        uuid role_id PK, FK "ロールID"
        timestamp(6) created_at "付与日時"
    }
    roles["roles ロール"] {
        uuid id PK "ロールID"
        varchar(50) name UK "ロール名(例: USER, ADMIN)"
        timestamp(6) created_at "作成日時"
        timestamp(6) updated_at "更新日時"
    }
    user_token_versions["user_token_versions ユーザートークンバージョン"] {
        uuid user_id PK, FK "ユーザーID"
        bigint token_version "トークンバージョン"
        timestamp(6) updated_at "更新日時"
    }
```

## 職務経歴書

`users` の列は、上の「ユーザーと認証」の図にある。

```mermaid
erDiagram
    direction LR

    users ||--o{ resumes : user_id
    resumes ||--o{ careers : resume_id
    resumes ||--o{ certifications : resume_id
    resumes ||--o{ portfolios : resume_id
    resumes ||--o{ sns_platforms : resume_id
    resumes ||--o{ self_promotions : resume_id

    resumes["resumes 職務経歴書"] {
        uuid id PK "識別子"
        uuid user_id FK "ユーザーID"
        varchar(255) name "職務経歴書名"
        date date "作成日"
        varchar(255) last_name "姓(NULL可)"
        varchar(255) first_name "名(NULL可)"
        timestamp(6) created_at "作成日時"
        timestamp(6) updated_at "更新日時"
    }
    careers["careers 職歴"] {
        uuid id PK "識別子"
        uuid resume_id FK "職務経歴書ID"
        varchar(255) company_name "会社名"
        date start_date "入社年月"
        date end_date "退職年月(NULL可)"
        boolean is_active "在籍中フラグ"
    }
    certifications["certifications 資格"] {
        uuid id PK "識別子"
        uuid resume_id FK "職務経歴書ID"
        varchar(255) name "資格名"
        date date "取得日"
    }
    portfolios["portfolios ポートフォリオ"] {
        uuid id PK "識別子"
        uuid resume_id FK "職務経歴書ID"
        varchar(255) name "ポートフォリオ名"
        text overview "概要"
        text tech_stack "技術スタック(NULL可)"
        varchar(255) link "リンク"
    }
    sns_platforms["sns_platforms SNSプラットフォーム"] {
        uuid id PK "識別子"
        uuid resume_id FK "職務経歴書ID"
        varchar(255) name "プラットフォーム名"
        varchar(255) link "リンク"
    }
    self_promotions["self_promotions 自己PR"] {
        uuid id PK "識別子"
        uuid resume_id FK "職務経歴書ID"
        varchar(255) title "タイトル"
        text content "コンテンツ"
    }
```

## 職務経歴書のプロジェクト

`resumes` の列は、上の「職務経歴書」の図にある。

```mermaid
erDiagram
    direction LR

    resumes ||--o{ projects : resume_id
    projects ||--o| project_tech_stacks : project_id

    projects["projects プロジェクト"] {
        uuid id PK "識別子"
        uuid resume_id FK "職務経歴書ID"
        varchar(255) company_name "会社名"
        date start_date "開始年月"
        date end_date "終了年月(NULL可)"
        boolean is_active "継続中フラグ"
        varchar(255) name "プロジェクト名"
        text overview "概要"
        varchar(255) team_comp "チーム構成"
        text role "役割"
        text achievement "成果"
        boolean requirements "要件定義"
        boolean basic_design "基本設計"
        boolean detailed_design "詳細設計"
        boolean implementation "実装・単体テスト"
        boolean integration_test "結合テスト"
        boolean system_test "総合テスト"
        boolean maintenance "運用・保守"
    }
    project_tech_stacks["project_tech_stacks プロジェクト技術スタック"] {
        uuid project_id PK, FK "プロジェクトID"
        text[] frontend_languages "フロントエンド開発言語(NULL可)"
        text[] frontend_framework "フロントエンドフレームワーク(NULL可)"
        text[] frontend_libraries "フロントエンドライブラリ(NULL可)"
        text[] frontend_build_tool "フロントエンドビルドツール(NULL可)"
        text[] frontend_package_manager "フロントエンドパッケージマネージャー(NULL可)"
        text[] frontend_linters "フロントエンドリンター(NULL可)"
        text[] frontend_formatters "フロントエンドフォーマッター(NULL可)"
        text[] frontend_testing_tools "フロントエンドテストツール(NULL可)"
        text[] backend_languages "バックエンド開発言語(NULL可)"
        text[] backend_framework "バックエンドフレームワーク(NULL可)"
        text[] backend_libraries "バックエンドライブラリ(NULL可)"
        text[] backend_build_tool "バックエンドビルドツール(NULL可)"
        text[] backend_package_manager "バックエンドパッケージマネージャー(NULL可)"
        text[] backend_linters "バックエンドリンター(NULL可)"
        text[] backend_formatters "バックエンドフォーマッター(NULL可)"
        text[] backend_testing_tools "バックエンドテストツール(NULL可)"
        text[] orm_tools "ORMツール(NULL可)"
        text[] auth "認証関連技術(NULL可)"
        text[] clouds "クラウド(NULL可)"
        text[] operating_system "OS(NULL可)"
        text[] containers "コンテナ(NULL可)"
        text[] database "データベース(NULL可)"
        text[] web_server "Webサーバー(NULL可)"
        text[] ci_cd_tool "CI/CDツール(NULL可)"
        text[] iac_tools "IaCツール(NULL可)"
        text[] monitoring_tools "監視ツール(NULL可)"
        text[] logging_tools "ロギングツール(NULL可)"
        text[] source_control "ソース管理(NULL可)"
        text[] project_management "プロジェクト管理(NULL可)"
        text[] communication_tool "コミュニケーション(NULL可)"
        text[] documentation_tools "ドキュメント(NULL可)"
        text[] api_development_tools "API開発(NULL可)"
        text[] design_tools "デザイン(NULL可)"
        text[] editor "エディタ(NULL可)"
        text[] development_environment "開発環境(NULL可)"
    }
```

## 入力の候補のマスタ

```mermaid
erDiagram
    direction LR

    tech_stack_category_mst ||--o{ tech_stack_mst : category_code

    tech_stack_category_mst["tech_stack_category_mst 技術スタックカテゴリマスタ"] {
        varchar(64) code PK "カテゴリコード"
        varchar(32) main_category "メインカテゴリ"
        varchar(64) sub_category "サブカテゴリ"
    }
    tech_stack_mst["tech_stack_mst 技術スタックマスタ"] {
        integer id PK "識別子"
        varchar(255) name "技術名"
        varchar(64) category_code FK "カテゴリコード"
    }
    certification_mst["certification_mst 資格マスタ"] {
        integer id PK "識別子"
        varchar(255) name "資格名"
    }
    sns_platform_mst["sns_platform_mst SNSプラットフォームマスタ"] {
        integer id PK "識別子"
        varchar(255) name "プラットフォーム名"
    }
```
