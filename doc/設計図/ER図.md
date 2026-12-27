# ER図

本番のデータベースの表と、表どうしの関係を示す。列と型は `backend/db/migrations/` のSQLをすべて当てたあとの形である。
`PK` は主キー、`FK` は外部キー、`UK` は重複を許さない列を表す。

## ユーザーと認証

`admin_role_changes` の `users` への参照は、ユーザーが退会すると NULL になり、履歴の行は残る。コマンドでの操作は操作者を持たないので、`actor_id` は初めから NULL である。

```mermaid
erDiagram
    direction LR

    users ||--o{ user_auth_providers : user_id
    users ||--o{ user_passkeys : user_id
    users ||--o{ user_roles : user_id
    roles ||--o{ user_roles : role_id
    users ||--o| user_token_versions : user_id
    users |o--o{ admin_role_changes : actor_id
    users |o--o{ admin_role_changes : target_id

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
        boolean admin_mail_opt_in "管理者からの重要な連絡でないメールを受け取るか"
    }
    user_auth_providers["user_auth_providers 外部認証連携"] {
        uuid id PK "識別子"
        uuid user_id FK "ユーザーID"
        varchar(50) provider_name "プロバイダー名"
        varchar(255) provider_user_id "プロバイダ側ユーザーID"
        timestamp(6) created_at "作成日時"
        timestamp(6) updated_at "更新日時"
    }
    user_passkeys["user_passkeys パスキー"] {
        uuid id PK "識別子"
        uuid user_id FK "ユーザーID"
        bytea credential_id UK "認証器が決めたパスキーのID"
        bytea public_key "公開鍵(COSE の形)"
        integer algorithm "署名の方式(COSE の番号)"
        bigint sign_count "認証器が数えた署名の回数"
        text[] transports "認証器とのつなぎ方"
        bytea aaguid "認証器の種類のID"
        boolean backup_eligible "ほかの端末と同期できるパスキーかどうか"
        boolean backup_state "ほかの端末と同期されているかどうか"
        varchar(255) name "パスキー名"
        timestamp(6) created_at "登録日時"
        timestamp(6) last_used_at "最終利用日時(NULL可)"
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
    admin_role_changes["admin_role_changes 管理者権限の変更履歴"] {
        uuid id PK "識別子"
        varchar(20) change_type "操作の種類(grant revoke grant_command revoke_command)"
        uuid actor_id FK "操作した管理者(NULL可)"
        uuid target_id FK "権限が変わったユーザー(NULL可)"
        timestamp(6) changed_at "操作日時"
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
        text summary "職務要約(NULL可)"
        jsonb pdf_settings "PDFの設定(NULL可)"
        varchar(255) available_days "稼働可能日数(NULL可)"
        varchar(255) available_from "稼働開始可能日(NULL可)"
        varchar(255) work_style "稼働形態(NULL可)"
        varchar(255) nearest_station "最寄り駅(NULL可)"
        varchar(255) desired_rate "希望単価(NULL可)"
        varchar(32) occupation "職種(NULL可)"
    }
    careers["careers 職歴"] {
        uuid id PK "識別子"
        uuid resume_id FK "職務経歴書ID"
        varchar(255) company_name "会社名"
        date start_date "入社年月"
        date end_date "退職年月(NULL可)"
        boolean is_active "在籍中フラグ"
        varchar(16) contract_type "就業形態(employee / freelance)"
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
        varchar(255) url "URL(NULL可)"
        varchar(255) scale "規模(NULL可)"
        text[] additional_processes "追加の工程"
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
        text[] mobile_languages "モバイル開発言語(NULL可)"
        text[] mobile_frameworks "モバイルフレームワーク・ライブラリ(NULL可)"
        text[] mobile_development_tools "モバイル開発・配布ツール(NULL可)"
        text[] virtualization_tools "仮想化(NULL可)"
        text[] network_devices "ネットワーク機器(NULL可)"
        text[] data_platforms "データ基盤(NULL可)"
        text[] bi_tools "BI(NULL可)"
        text[] etl_tools "ETL・ワークフロー(NULL可)"
        text[] machine_learning_tools "機械学習(NULL可)"
        text[] generative_ai_tools "生成AI開発(NULL可)"
        text[] test_management_tools "テスト管理・自動化(NULL可)"
        text[] ai_tools "AIツール(NULL可)"
        text[] embedded_languages "組み込み開発言語(NULL可)"
        text[] embedded_operating_systems "組み込みOS・RTOS(NULL可)"
        text[] embedded_development_tools "マイコン・開発ツール(NULL可)"
        text[] infrastructure_languages "インフラ構築・運用言語(NULL可)"
        text[] security_tools "セキュリティ・認証基盤(NULL可)"
        text[] data_ai_languages "データ分析言語(NULL可)"
        text[] business_systems "業務システム・CMS(NULL可)"
    }
```

## 管理者のメールとお知らせ

`users` の列は、上の「ユーザーと認証」の図にある。`users` への参照は、ユーザーが退会すると NULL になり、送った記録の行は残る。
`notice_reads` は、同じ送信と同じユーザーの組の行を2つ持たない。ユーザーが退会して `user_id` が NULL になった行は、この決まりから外れる。
`mail_suppressions` は、メールを送らないメールアドレスの SHA-256 の値を持ち、ほかの表とつながらない。

```mermaid
erDiagram
    direction LR

    users |o--o{ announcement_templates : created_by
    users |o--o{ announcement_templates : updated_by
    users |o--o{ announcements : created_by
    users |o--o{ announcements : cancelled_by
    users |o--o{ announcements : withdrawn_by
    announcements ||--o{ announcement_selected_users : announcement_id
    announcements ||--o{ announcement_recipients : announcement_id
    announcements ||--o{ notice_reads : announcement_id
    users |o--o{ announcement_selected_users : user_id
    users |o--o{ announcement_recipients : user_id
    users |o--o{ notice_reads : user_id

    announcement_templates["announcement_templates メールテンプレート"] {
        uuid id PK "識別子"
        varchar(50) name UK "テンプレート名"
        varchar(100) subject "件名"
        text body "本文"
        boolean important "重要な連絡かどうか"
        uuid created_by FK "作った管理者(NULL可)"
        uuid updated_by FK "最後に直した管理者(NULL可)"
        timestamp(6) created_at "作成日時"
        timestamp(6) updated_at "更新日時"
    }
    announcements["announcements 管理者の送信"] {
        uuid id PK "識別子"
        varchar(16) status "状態(scheduled sending sent cancelled)"
        varchar(8) channel "送る手段(mail notice both)"
        varchar(64) purpose_code "用途の値"
        varchar(16) audience "送り先の決め方(all selected filter)"
        varchar(64) filter_key "絞り込みの条件の値(NULL可)"
        text filter_value "絞り込みの条件に当てる値(NULL可)"
        varchar(100) mail_subject "メールの件名(NULL可)"
        text mail_body "メールの本文(NULL可)"
        boolean important "重要な連絡かどうか(NULL可)"
        varchar(100) notice_title "お知らせのタイトル(NULL可)"
        text notice_body "お知らせの本文(NULL可)"
        date notice_display_until "お知らせの表示を終える日(NULL可)"
        time(0) notice_display_until_time "お知らせの表示を終える時刻"
        boolean notify_undeliverable "メールを送れない人にお知らせを出すか"
        boolean notice_skipped_expired "表示を終える日時を過ぎていてお知らせを出さなかったか"
        timestamp(6) scheduled_at "送る予定の日時"
        timestamp(6) started_at "送り始めた日時(NULL可)"
        timestamp(6) finished_at "送り終えた日時(NULL可)"
        timestamp(6) cancelled_at "予約を取り消した日時(NULL可)"
        timestamp(6) withdrawn_at "お知らせを取り下げた日時(NULL可)"
        uuid created_by FK "送った管理者(NULL可)"
        uuid cancelled_by FK "予約を取り消した管理者(NULL可)"
        uuid withdrawn_by FK "お知らせを取り下げた管理者(NULL可)"
        timestamp(6) created_at "作成日時"
    }
    announcement_selected_users["announcement_selected_users 送り先に選んだユーザー"] {
        uuid id PK "識別子"
        uuid announcement_id FK "送信の識別子"
        uuid user_id FK "選んだユーザー(NULL可)"
    }
    announcement_recipients["announcement_recipients 送信の宛先"] {
        uuid id PK "識別子"
        uuid announcement_id FK "送信の識別子"
        uuid user_id FK "宛先のユーザー(NULL可)"
        varchar(16) mail_status "メールの状態(NULL可)"
        varchar(32) not_sent_reason "メールを送らなかった理由(NULL可)"
        varchar(255) ses_message_id "SES が返したメッセージの識別子(NULL可)"
        boolean notice_target "お知らせを出す宛先かどうか"
        timestamp(6) updated_at "更新日時"
    }
    notice_reads["notice_reads お知らせを読んだ記録"] {
        uuid id PK "識別子"
        uuid announcement_id FK "送信の識別子"
        uuid user_id FK "読んだユーザー(NULL可)"
        timestamp(6) read_at "読んだ日時"
    }
    mail_suppressions["mail_suppressions メールを送らないメールアドレス"] {
        bytea email_sha256 PK "小文字にしたメールアドレスの SHA-256 の値"
        timestamp(6) created_at "作成日時"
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
