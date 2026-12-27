import type { ListSectionName, Occupation } from "@/features/resume";

export interface OccupationExamples {
    summary: string;
    project: {
        name: string;
        startDate: string;
        overview: string;
        teamComp: string;
        scale: string;
        role: string;
        achievements: string[];
    };
    techStack: string;
    certification: string;
    portfolio: { name: string; overview: string; techStack: string };
    snsPlatform: { name: string; link: string };
    /** guideContent は、登録が0件のときの記入例に、content の代わりに表示する短い文 */
    selfPromotion: { title: string; content: string; guideContent?: string };
}

const GITHUB = { name: "GitHub", link: "https://github.com/example" };
const BEHANCE = { name: "Behance", link: "https://www.behance.net/example" };
const NOTE = { name: "note", link: "https://note.com/example" };

/** 職種を選択していないときの記入例 */
const DEFAULT_EXAMPLES: OccupationExamples = {
    summary:
        "Webアプリケーションの開発に約7年間従事しています。直近の3年間は、ECサイトのマイクロサービス化プロジェクトで、テックリードとして設計、実装、レビューを担当しました。",
    project: {
        name: "ECサイトのマイクロサービス化プロジェクト",
        startDate: "2023/04",
        overview: "導入実績25万店舗の大規模ECプラットフォームのマイクロサービス化プロジェクト",
        teamComp: "8名（エンジニア6名、デザイナー1名、プロダクトマネージャー1名）",
        scale: "プロジェクト全体20名、導入店舗25万店舗",
        role: "テックリード（設計、実装、レビュー、技術選定を担当）",
        achievements: [
            "・デプロイ頻度を週1回から1日3回に改善",
            "・本番環境での重大インシデントを月平均5件から1件未満に削減",
            "・新機能のリリースサイクルを2週間から3日に短縮",
            "・マイクロサービスのリファレンスアーキテクチャを確立し、新規サービス作成時間を70%短縮",
        ],
    },
    techStack: "React、AWS、Docker",
    certification: "基本情報技術者試験",
    portfolio: {
        name: "TaskFlow - タスク管理アプリケーション",
        overview:
            "個人の生産性向上のためのタスク管理アプリケーション。React Hooksを活用した効率的なステート管理と、Firebaseを用いたリアルタイムデータ同期を実装。",
        techStack: "React, TypeScript, Firebase",
    },
    snsPlatform: GITHUB,
    selfPromotion: {
        title: "技術的な課題解決能力",
        content:
            "常に技術トレンドをキャッチアップし、適切な技術選定と実装を行うことができます。特に、パフォーマンス最適化とスケーラブルなアーキテクチャ設計に強みがあり、前職では機能改善により平均レスポンスタイムを60%削減した実績があります。",
        guideContent:
            "パフォーマンス最適化とスケーラブルなアーキテクチャ設計に強みがあり、前職では機能改善により平均レスポンスタイムを60%削減した実績があります。",
    },
};

const EXAMPLES: Record<Occupation, OccupationExamples> = {
    systemEngineer: {
        summary:
            "業務システムの開発に約8年間従事しています。直近の3年間は、製造業向けの販売管理システムの再構築プロジェクトで、要件定義から総合テストまでを担当しました。",
        project: {
            name: "販売管理システムの再構築プロジェクト",
            startDate: "2021/04",
            overview: "製造業の企業が20年間使用してきた販売管理システムを、Webシステムに再構築するプロジェクト",
            teamComp: "12名（プロジェクトマネージャー1名、システムエンジニア4名、プログラマー7名）",
            scale: "プロジェクト全体30名、200人月",
            role: "サブリーダー（要件定義、設計、プログラマー3名の進捗管理とレビューを担当）",
            achievements: [
                "・受注の入力画面を見直し、1件あたりの入力時間を5分から2分に短縮",
                "・月次の締め処理を8時間から1時間に短縮",
                "・設計書のレビュー項目を整備し、結合テストの不具合を40%削減",
                "・予定した稼働日に、重大な障害なくシステムを切り替え",
            ],
        },
        techStack: "Java、Spring Boot、Oracle Database",
        certification: "応用情報技術者試験",
        portfolio: {
            name: "在庫管理アプリケーション",
            overview: "小規模な店舗向けの在庫管理アプリケーション。入出庫の登録と、在庫が不足した商品の通知を実装。",
            techStack: "Java, Spring Boot, PostgreSQL",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "業務を理解して設計する力",
            content:
                "業務の担当者から要望を聞き取り、システムの設計に反映することができます。特に、販売管理と在庫管理の業務知識に強みがあり、前職では受注の入力時間を60%短縮した実績があります。",
        },
    },
    frontend: {
        summary:
            "フロントエンドエンジニアとして、Webサービスの画面開発に約5年間従事しています。直近の2年間は、予約サイトのフロントエンド刷新プロジェクトで、画面の設計、実装、表示速度の改善を担当しました。",
        project: {
            name: "予約サイトのフロントエンド刷新プロジェクト",
            startDate: "2022/04",
            overview: "月間利用者100万人の宿泊予約サイトの画面を、Next.jsで再構築するプロジェクト",
            teamComp: "7名（フロントエンドエンジニア3名、バックエンドエンジニア3名、デザイナー1名）",
            scale: "月間利用者100万人",
            role: "フロントエンドリーダー（画面の設計、実装、レビュー、共通コンポーネントの整備を担当）",
            achievements: [
                "・トップページの表示時間を4秒から1.5秒に短縮",
                "・共通コンポーネントを整備し、新しい画面の開発期間を30%短縮",
                "・入力フォームの改善により、予約の完了率を1.2倍に向上",
                "・画面の自動テストを導入し、リリース後の表示の不具合を半減",
            ],
        },
        techStack: "TypeScript、React、Next.js",
        certification: "基本情報技術者試験",
        portfolio: {
            name: "レシピ共有サイト",
            overview: "写真付きのレシピを投稿、検索できるWebサイト。スマートフォンでの操作性と表示速度を重視して実装。",
            techStack: "TypeScript, Next.js, CSS",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "使いやすさと表示速度の改善",
            content:
                "デザイナーと連携し、使いやすい画面を短期間で実装することができます。特に、表示速度の改善に強みがあり、前職ではトップページの表示時間を60%以上短縮した実績があります。",
        },
    },
    backend: {
        summary:
            "バックエンドエンジニアとして、Webサービスの開発に約6年間従事しています。直近の3年間は、決済サービスの開発プロジェクトで、APIの設計、実装、運用を担当しました。",
        project: {
            name: "決済サービスのAPI開発プロジェクト",
            startDate: "2021/04",
            overview: "ECサイトの加盟店向けに、クレジットカードと銀行振込の決済APIを提供するプロジェクト",
            teamComp: "6名（バックエンドエンジニア4名、インフラエンジニア1名、プロダクトマネージャー1名）",
            scale: "加盟店3,000社、月間取引100万件",
            role: "バックエンドエンジニア（APIの設計、実装、性能改善、運用を担当）",
            achievements: [
                "・データベースの検索を見直し、APIの平均応答時間を800ミリ秒から200ミリ秒に短縮",
                "・決済の二重処理を防止する仕組みを導入し、二重決済による返金対応を0件に削減",
                "・自動テストのカバレッジを40%から85%に向上",
                "・API仕様書を整備し、加盟店からの問い合わせを30%削減",
            ],
        },
        techStack: "Go、PostgreSQL、AWS",
        certification: "データベーススペシャリスト試験",
        portfolio: {
            name: "家計簿API",
            overview: "収入と支出を記録、集計するWeb API。OpenAPIによる仕様の定義と、自動テストを実装。",
            techStack: "Go, PostgreSQL, Docker",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "性能と信頼性を両立する設計力",
            content:
                "利用者の増加に対応できるAPIとデータベースを設計することができます。特に、処理速度の改善に強みがあり、前職ではAPIの平均応答時間を75%短縮した実績があります。",
        },
    },
    mobile: {
        summary:
            "スマホアプリエンジニアとして、iOSとAndroidのアプリ開発に約5年間従事しています。直近の2年間は、フィットネスアプリの開発プロジェクトで、設計、実装、ストアへの公開を担当しました。",
        project: {
            name: "フィットネスアプリの開発プロジェクト",
            startDate: "2022/04",
            overview: "運動と食事の記録を管理する、iOSとAndroidのアプリを開発するプロジェクト",
            teamComp: "8名（スマホアプリエンジニア4名、バックエンドエンジニア2名、デザイナー1名、ディレクター1名）",
            scale: "累計50万ダウンロード",
            role: "iOSアプリの開発リーダー（設計、実装、レビュー、ストアへの公開を担当）",
            achievements: [
                "・アプリが異常終了する割合を1.5%から0.2%に削減",
                "・起動時間を3秒から1秒に短縮",
                "・ストアの評価を3.2から4.5に改善",
                "・リリース作業を自動化し、公開の頻度を月1回から週1回に向上",
            ],
        },
        techStack: "Swift、Kotlin、Firebase",
        certification: "基本情報技術者試験",
        portfolio: {
            name: "習慣記録アプリ",
            overview: "毎日の習慣を記録し、継続日数を表示するiOSアプリ。通知とウィジェットを実装し、App Storeで公開。",
            techStack: "Swift, SwiftUI, Firebase",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "安定したアプリを継続して届ける力",
            content:
                "利用者の評価と不具合の記録をもとに、アプリを継続して改善することができます。特に、動作の安定性の改善に強みがあり、前職では異常終了の割合を1.5%から0.2%に削減した実績があります。",
        },
    },
    embedded: {
        summary:
            "組み込みエンジニアとして、車載機器と家電製品の制御ソフトウェアの開発に約7年間従事しています。直近の3年間は、車載カメラの制御ソフトウェアの開発で、設計、実装、実機評価を担当しました。",
        project: {
            name: "車載カメラの制御ソフトウェア開発プロジェクト",
            startDate: "2021/04",
            overview: "運転を支援する車載カメラの、画像の取得と通信を制御するソフトウェアを開発するプロジェクト",
            teamComp: "10名（リーダー1名、組み込みエンジニア7名、評価担当2名）",
            scale: "プロジェクト全体40名",
            role: "サブリーダー（通信制御の設計、実装、実機評価、メンバー3名のレビューを担当）",
            achievements: [
                "・処理の優先順位を見直し、起動時間を2秒から0.8秒に短縮",
                "・メモリの使用量を30%削減し、既存の部品のまま新機能を追加",
                "・実機評価の手順を自動化し、評価期間を2週間から4日に短縮",
                "・量産の開始後、ソフトウェアに起因する不具合0件を継続",
            ],
        },
        techStack: "C、C++、Python",
        certification: "エンベデッドシステムスペシャリスト試験",
        portfolio: {
            name: "室温の記録装置",
            overview:
                "温度センサーで室温を記録し、設定した温度を超えると通知する装置。制御ソフトウェアと通信機能を実装。",
            techStack: "C, Python",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "ハードウェアを理解した開発力",
            content:
                "回路図とデータシートを読み、ハードウェアの制約に合わせてソフトウェアを設計することができます。特に、処理速度とメモリの最適化に強みがあり、前職では機器の起動時間を60%短縮した実績があります。",
        },
    },
    infrastructure: {
        summary:
            "インフラエンジニアとして、サーバーとネットワークの設計、構築、運用に約6年間従事しています。直近の2年間は、基幹システムのAWS移行プロジェクトで、基本設計から運用までを担当しました。",
        project: {
            name: "基幹システムのAWS移行プロジェクト",
            startDate: "2022/04",
            overview: "オンプレミス環境で稼働している製造業の基幹システムを、AWSに移行するプロジェクト",
            teamComp: "6名（プロジェクトマネージャー1名、インフラエンジニア5名）",
            scale: "サーバー50台、ネットワーク機器20台",
            role: "インフラリーダー（設計、構築、移行計画の作成、レビューを担当）",
            achievements: [
                "・サーバーの構築を自動化し、作業時間を5日から1日に短縮",
                "・監視項目の見直しにより、夜間の障害対応を月平均10件から2件に削減",
                "・サーバー構成の最適化により、インフラ費用を30%削減",
                "・計画停止の時間内に、データの欠損なく移行を完了",
            ],
        },
        techStack: "AWS、Windows Server、Zabbix",
        certification: "LPIC-1",
        portfolio: {
            name: "自宅サーバーの監視環境",
            overview:
                "自宅サーバーの稼働状況を可視化する監視環境。構成をコードで管理し、負荷の監視と障害の通知を実装。",
            techStack: "Terraform, Prometheus, Grafana",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "安定稼働を支える運用改善力",
            content:
                "障害の原因を分析し、再発防止策の実施まで取り組むことができます。特に、監視設計と構築作業の自動化に強みがあり、前職では夜間の障害対応を80%削減した実績があります。",
        },
    },
    sre: {
        summary:
            "SREとして、Webサービスの信頼性の向上と運用の自動化に約4年間従事しています。直近の2年間は、動画配信サービスで、監視基盤の構築、障害対応、リリース作業の自動化を担当しました。",
        project: {
            name: "動画配信サービスの信頼性向上プロジェクト",
            startDate: "2022/04",
            overview:
                "利用者の急増に対応するため、動画配信サービスの基盤をKubernetesに移行し、運用を自動化するプロジェクト",
            teamComp: "5名（SRE4名、エンジニアリングマネージャー1名）",
            scale: "利用者200万人、サービス30個",
            role: "SRE（基盤の設計と構築、監視の整備、障害対応、開発チームの支援を担当）",
            achievements: [
                "・サービスの稼働率を99.5%から99.95%に向上",
                "・障害の平均復旧時間を90分から20分に短縮",
                "・リリース作業を自動化し、作業時間を2時間から10分に短縮",
                "・アクセス数に応じてサーバーの台数を自動で増減し、サーバー費用を25%削減",
            ],
        },
        techStack: "Kubernetes、Terraform、Datadog",
        certification: "Certified Kubernetes Administrator (CKA)",
        portfolio: {
            name: "Kubernetesの学習環境",
            overview:
                "コマンド1つでKubernetesの環境を作成できるテンプレート。監視とログの収集を組み込み、手順をGitHubで公開。",
            techStack: "Terraform, Kubernetes, Prometheus",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "信頼性を数値で改善する力",
            content:
                "稼働率と復旧時間の目標を定め、開発チームと協力して改善することができます。特に、監視と運用の自動化に強みがあり、前職では障害の平均復旧時間を90分から20分に短縮した実績があります。",
        },
    },
    security: {
        summary:
            "セキュリティエンジニアとして、脆弱性診断とインシデント対応に約5年間従事しています。直近の2年間は、金融機関のセキュリティ強化プロジェクトで、リスク分析と対策の推進を担当しました。",
        project: {
            name: "金融機関のセキュリティ強化プロジェクト",
            startDate: "2022/04",
            overview: "金融機関のWebシステムと社内ネットワークのリスクを分析し、対策を導入するプロジェクト",
            teamComp: "6名（プロジェクトマネージャー1名、セキュリティエンジニア5名）",
            scale: "14拠点、端末1,100台",
            role: "セキュリティエンジニア（リスク分析、脆弱性診断、対策の提案、監視体制の構築を担当）",
            achievements: [
                "・Webシステム12件の脆弱性診断を実施し、重大な脆弱性をすべて公開前に解消",
                "・監視ルールの見直しにより、誤検知を70%削減",
                "・不審なアクセスの検知から初動までの時間を4時間から30分に短縮",
                "・社内研修を実施し、訓練用の不審メールの開封率を20%から5%に改善",
            ],
        },
        techStack: "Splunk、AWS、Python",
        certification: "情報処理安全確保支援士",
        portfolio: {
            name: "ログ分析ツール",
            overview: "アクセスログから不審な通信を抽出し、一覧で表示するツール。検知ルールの追加と通知機能を実装。",
            techStack: "Python, Docker",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "リスクを分かりやすく伝える力",
            content:
                "脆弱性の影響と対策の優先順位を整理し、開発部門と経営層に説明することができます。特に、脆弱性診断と監視体制の構築に強みがあり、前職では検知から初動までの時間を4時間から30分に短縮した実績があります。",
        },
    },
    qa: {
        summary:
            "QAエンジニアとして、Webサービスとスマホアプリの品質保証に約5年間従事しています。直近の2年間は、ECサイトのリニューアルプロジェクトで、テスト計画、テスト設計、テスト自動化を担当しました。",
        project: {
            name: "ECサイトのリニューアルに伴う品質保証プロジェクト",
            startDate: "2022/04",
            overview: "会員数100万人のECサイトの全面リニューアルで、機能テストと回帰テストを実施するプロジェクト",
            teamComp: "10名（QAエンジニア3名、エンジニア6名、プロダクトマネージャー1名）",
            scale: "会員数100万人、対象画面80画面",
            role: "QAリーダー（テスト計画、テスト設計、テスト自動化、不具合の分析を担当）",
            achievements: [
                "・回帰テストを自動化し、実行時間を3日から4時間に短縮",
                "・リリース後の不具合を月平均8件から2件に削減",
                "・テスト観点の一覧を整備し、テスト設計の時間を40%短縮",
                "・不具合の傾向を分析し、開発チームのレビュー項目に反映",
            ],
        },
        techStack: "Playwright、Autify、TestRail",
        certification: "JSTQB認定テスト技術者資格 Foundation Level",
        portfolio: {
            name: "E2Eテストの自動化サンプル",
            overview: "デモサイトを対象にしたE2Eテストの自動化サンプル。保守しやすい構成にし、毎日の自動実行を実装。",
            techStack: "Playwright, TypeScript, GitHub Actions",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "品質改善の推進力",
            content:
                "不具合の傾向を分析し、開発の早い段階から品質を高めることができます。特に、テスト設計とテスト自動化に強みがあり、前職ではリリース後の不具合を75%削減した実績があります。",
        },
    },
    dataEngineer: {
        summary:
            "データエンジニアとして、データ分析基盤の設計と構築に約4年間従事しています。直近の2年間は、小売業のデータ分析基盤の構築プロジェクトで、設計、データパイプラインの開発、運用を担当しました。",
        project: {
            name: "小売業のデータ分析基盤の構築プロジェクト",
            startDate: "2022/04",
            overview: "店舗とECサイトの販売データを統合し、全社で分析できるデータ分析基盤を構築するプロジェクト",
            teamComp: "5名（データエンジニア3名、データアナリスト2名）",
            scale: "150店舗、1日300GBのデータ",
            role: "データエンジニア（基盤の設計、データパイプラインの開発、データ品質の管理を担当）",
            achievements: [
                "・データの集計処理を6時間から40分に短縮",
                "・手作業の集計レポート20件を自動化し、月60時間の作業を削減",
                "・データの欠損と重複を自動で検知し、集計の誤りを月5件から0件に削減",
                "・データの定義書を整備し、分析を利用する部門を2部門から8部門に拡大",
            ],
        },
        techStack: "BigQuery、dbt、Apache Airflow",
        certification: "データベーススペシャリスト試験",
        portfolio: {
            name: "気象データの分析基盤",
            overview: "公開されている気象データを毎日収集し、地域別の傾向をダッシュボードで表示するデータ基盤。",
            techStack: "Python, BigQuery, dbt",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "使われるデータ基盤を構築する力",
            content:
                "利用部門の要望を整理し、使いやすいデータ基盤を設計することができます。特に、処理の高速化とデータ品質の管理に強みがあり、前職では集計処理を6時間から40分に短縮した実績があります。",
        },
    },
    dataScientist: {
        summary:
            "データサイエンティストとして、需要予測と推薦システムのモデル開発に約4年間従事しています。直近の2年間は、小売業の需要予測プロジェクトで、データ分析、モデル構築、本番環境への導入を担当しました。",
        project: {
            name: "小売業の需要予測モデルの開発プロジェクト",
            startDate: "2022/04",
            overview: "商品の発注数を最適化するために、店舗別の需要を予測するモデルを開発するプロジェクト",
            teamComp: "4名（データサイエンティスト2名、データエンジニア1名、プロジェクトマネージャー1名）",
            scale: "150店舗、商品5,000点、過去3年分の販売データ",
            role: "データサイエンティスト（課題の整理、データ分析、モデル構築、効果検証を担当）",
            achievements: [
                "・需要予測の誤差を30%から12%に改善",
                "・発注数の最適化により、食品の廃棄量を20%削減",
                "・モデルの再学習を自動化し、更新の間隔を3か月から1週間に短縮",
                "・予測の根拠を可視化し、店舗の担当者が発注に利用する割合を90%に向上",
            ],
        },
        techStack: "Python、scikit-learn、PyTorch",
        certification: "統計検定2級",
        portfolio: {
            name: "住宅価格の予測モデル",
            overview: "公開データを使って住宅価格を予測するモデル。前処理、特徴量の作成、精度の比較の過程を公開。",
            techStack: "Python, scikit-learn",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "分析を業務の成果につなげる力",
            content:
                "業務の課題を分析のテーマに置き換え、導入後の効果検証まで行うことができます。特に、需要予測に強みがあり、前職では発注数の最適化により食品の廃棄量を20%削減した実績があります。",
        },
    },
    projectManager: {
        summary:
            "プロジェクトマネージャーとして、業務システムの開発プロジェクトの管理に約6年間従事しています。直近の2年間は、物流業の基幹システムの刷新プロジェクトで、計画の策定から稼働までを管理しました。",
        project: {
            name: "物流業の基幹システム刷新プロジェクト",
            startDate: "2022/04",
            overview: "全国の物流拠点で使用する基幹システムを、クラウドのシステムに刷新するプロジェクト",
            teamComp: "25名（プロジェクトマネージャー1名、リーダー4名、エンジニア20名）",
            scale: "300人月、予算3億円",
            role: "プロジェクトマネージャー（計画の策定、進捗、品質、予算の管理、顧客との調整を担当）",
            achievements: [
                "・予定した期間と予算の範囲内で、全拠点へのシステムの導入を完了",
                "・課題の管理方法を見直し、期限を過ぎた課題を30件から3件に削減",
                "・協力会社3社の作業の分担を見直し、1か月の開発の遅れを解消",
                "・稼働後3か月間の重大な障害0件を達成",
            ],
        },
        techStack: "Jira、Backlog、Confluence",
        certification: "プロジェクトマネージャ試験",
        portfolio: {
            name: "プロジェクト計画書のテンプレート",
            overview:
                "小規模なシステム開発で使える計画書と課題管理表のテンプレート。記入例と使い方の解説を付けて公開。",
            techStack: "Notion",
        },
        snsPlatform: NOTE,
        selfPromotion: {
            title: "関係者をまとめて計画を達成する力",
            content:
                "顧客、開発チーム、協力会社の間で優先順位を調整し、計画を達成することができます。特に、リスクの早期発見と対策に強みがあり、前職では25名のプロジェクトを予定した期間と予算の範囲内で完了させた実績があります。",
        },
    },
    productManager: {
        summary:
            "プロダクトマネージャーとして、法人向けクラウドサービスの企画と改善に約4年間従事しています。直近の2年間は、勤怠管理サービスで、ユーザー調査、ロードマップの策定、機能の企画を担当しました。",
        project: {
            name: "勤怠管理サービスの機能拡充プロジェクト",
            startDate: "2022/04",
            overview: "解約の理由の調査をもとに、勤怠管理サービスの申請と承認の機能を拡充するプロジェクト",
            teamComp: "9名（プロダクトマネージャー1名、エンジニア6名、デザイナー2名）",
            scale: "導入企業1,200社",
            role: "プロダクトマネージャー（ユーザー調査、ロードマップの策定、要件定義、効果検証を担当）",
            achievements: [
                "・導入企業30社への調査をもとに優先順位を見直し、解約率を月2.0%から1.1%に改善",
                "・申請の操作を7回から3回に減らし、問い合わせを40%削減",
                "・新機能の利用率が、公開から3か月で60%に到達",
                "・開発の優先順位の基準を定め、企画から公開までの期間を3か月から6週間に短縮",
            ],
        },
        techStack: "Figma、Jira、Looker",
        certification: "Certified ScrumMaster (CSM)",
        portfolio: {
            name: "家計簿アプリの改善提案",
            overview: "利用者10名への調査をもとに、家計簿アプリの課題と改善案をまとめた資料。画面の試作品も作成。",
            techStack: "Figma, Notion",
        },
        snsPlatform: NOTE,
        selfPromotion: {
            title: "ユーザーの課題から機能を企画する力",
            content:
                "ユーザー調査と利用データをもとに、開発する機能の優先順位を決定することができます。特に、既存サービスの改善に強みがあり、前職では解約率を月2.0%から1.1%に改善した実績があります。",
        },
    },
    itConsultant: {
        summary:
            "ITコンサルタントとして、業務改革とシステム導入の支援に約6年間従事しています。直近の2年間は、製造業の会計システムの導入プロジェクトで、現状分析、業務設計、要件定義を担当しました。",
        project: {
            name: "製造業の会計システム導入支援プロジェクト",
            startDate: "2022/04",
            overview: "グループ会社で異なる会計業務を標準化し、共通の会計システムを導入するプロジェクト",
            teamComp: "10名（コンサルタント4名、顧客のプロジェクト担当6名）",
            scale: "グループ会社8社、ベンダー3社、50人月",
            role: "コンサルタント（現状分析、業務設計、要件定義、ベンダー選定、進捗管理の支援を担当）",
            achievements: [
                "・8社の会計業務を標準化し、月次決算の期間を10営業日から5営業日に短縮",
                "・ベンダー3社の提案を比較する基準を作成し、導入費用を15%削減",
                "・利用部門への研修を20回実施し、稼働後の問い合わせを想定の半分に抑制",
                "・業務の手順書を統一し、担当者の引き継ぎ期間を1か月から1週間に短縮",
            ],
        },
        techStack: "Power BI、Backlog、Miro",
        certification: "ITストラテジスト試験",
        portfolio: {
            name: "業務改善の事例の解説記事",
            overview: "中小企業の業務改善の進め方を、現状分析から定着まで順に解説した記事。全5回で公開。",
            techStack: "Miro, Notion",
        },
        snsPlatform: NOTE,
        selfPromotion: {
            title: "業務の課題を整理して解決へ導く力",
            content:
                "業務の現状を可視化し、関係部門が合意できる改善策を提案することができます。特に、会計業務の標準化に強みがあり、前職では月次決算の期間を10営業日から5営業日に短縮した実績があります。",
        },
    },
    inHouse: {
        summary:
            "社内SEとして、社内システムの企画、導入、運用に約6年間従事しています。直近の2年間は、人事システムの刷新プロジェクトで、要件定義、ベンダーの選定と管理、社内への展開を担当しました。",
        project: {
            name: "人事システムの刷新プロジェクト",
            startDate: "2022/04",
            overview: "紙と表計算ソフトで管理していた人事の手続きを、クラウドの人事システムに移行するプロジェクト",
            teamComp: "7名（情報システム部門3名、人事部門4名）",
            scale: "利用者1,800名、グループ会社10社",
            role: "プロジェクトリーダー（要件定義、ベンダーの選定と管理、受け入れテスト、社内への展開を担当）",
            achievements: [
                "・入社と異動の手続きを電子化し、人事部門の作業を月80時間削減",
                "・ベンダー4社を比較し、年間の利用料を20%削減",
                "・操作マニュアルと説明会を用意し、導入後1か月で利用率98%を達成",
                "・問い合わせの内容を分析してFAQを整備し、問い合わせを50%削減",
            ],
        },
        techStack: "Power BI、Windows Server、SQL Server",
        certification: "情報セキュリティマネジメント試験",
        portfolio: {
            name: "備品の貸出管理アプリ",
            overview: "社内の備品の貸出と返却を記録するアプリケーション。返却期限の通知と、貸出状況の一覧を実装。",
            techStack: "C#, SQL Server",
        },
        snsPlatform: GITHUB,
        selfPromotion: {
            title: "利用部門と開発会社をつなぐ力",
            content:
                "利用部門の要望を整理し、開発会社と調整しながらシステムを導入することができます。特に、社内への定着に強みがあり、前職では人事システムの利用率を導入後1か月で98%にした実績があります。",
        },
    },
    support: {
        summary:
            "ヘルプデスクとシステムの運用監視に約4年間従事しています。直近の2年間は、企業向けクラウドサービスの運用チームで、問い合わせ対応、障害の一次対応、手順書の整備を担当しました。",
        project: {
            name: "企業向けクラウドサービスの運用サポート業務",
            startDate: "2022/04",
            overview: "企業向けクラウドサービスの監視と、利用企業からの問い合わせに対応する業務",
            teamComp: "15名（リーダー2名、オペレーター13名）",
            scale: "利用企業200社、24時間体制",
            role: "リーダー（問い合わせ対応、障害の一次対応、手順書の整備、新人の教育を担当）",
            achievements: [
                "・FAQを50件整備し、問い合わせを月600件から400件に削減",
                "・障害の切り分け手順を整備し、担当部門への連絡までの時間を30分から10分に短縮",
                "・問い合わせの当日中の解決率を65%から85%に向上",
                "・新人の研修資料を作成し、独り立ちまでの期間を3か月から6週間に短縮",
            ],
        },
        techStack: "Zabbix、Windows Server、Redmine",
        certification: "ITIL 4 Foundation",
        portfolio: {
            name: "PCトラブルの対処方法のまとめサイト",
            overview:
                "よくあるPCのトラブルと対処方法を、画面の画像付きで解説したサイト。症状から検索できる構成で制作。",
            techStack: "HTML, CSS",
        },
        snsPlatform: NOTE,
        selfPromotion: {
            title: "分かりやすい説明と改善の提案力",
            content:
                "専門用語を使わずに、相手の状況に合わせて操作方法を説明することができます。特に、手順書とFAQの整備に強みがあり、前職では問い合わせを月600件から400件に削減した実績があります。",
        },
    },
    webDesigner: {
        summary:
            "Webデザイナーとして、コーポレートサイトとECサイトの制作に約5年間従事しています。直近の2年間は、ECサイトのリニューアルプロジェクトで、画面構成、デザイン、コーディングを担当しました。",
        project: {
            name: "アパレルECサイトのリニューアルプロジェクト",
            startDate: "2022/04",
            overview:
                "スマートフォンからの購入を増やすために、アパレルECサイトのデザインを全面的に刷新するプロジェクト",
            teamComp: "5名（ディレクター1名、デザイナー2名、エンジニア2名）",
            scale: "約110ページ、月間30万PV",
            role: "メインデザイナー（画面構成、デザイン、コーディングを担当）",
            achievements: [
                "・購入完了までの画面数を5画面から3画面に減らし、購入率を1.5倍に改善",
                "・スマートフォンでの離脱率を60%から45%に改善",
                "・バナーの効果を比較し、クリック率を0.8%から1.6%に改善",
                "・デザインのルールを整備し、新規ページの制作時間を50%短縮",
            ],
        },
        techStack: "Adobe Photoshop、Adobe Illustrator、HTML",
        certification: "ウェブデザイン技能検定2級",
        portfolio: {
            name: "架空のカフェのWebサイト",
            overview:
                "架空のカフェを題材に制作したWebサイト。ターゲットの設定から、画面構成、デザイン、コーディングまでを一人で担当。",
            techStack: "Figma, Adobe Illustrator, HTML, CSS",
        },
        snsPlatform: BEHANCE,
        selfPromotion: {
            title: "成果につながるデザイン力",
            content:
                "アクセス解析の結果をもとに、デザインを改善することができます。特に、スマートフォン向けのデザインに強みがあり、前職ではECサイトの購入率を1.5倍に改善した実績があります。",
        },
    },
    uiDesigner: {
        summary:
            "UI/UXデザイナーとして、Webサービスとスマホアプリの設計に約5年間従事しています。直近の2年間は、健康管理アプリの改善プロジェクトで、ユーザー調査、情報設計、UIデザインを担当しました。",
        project: {
            name: "健康管理アプリのUI改善プロジェクト",
            startDate: "2022/04",
            overview: "利用を継続する人を増やすために、健康管理アプリの画面と操作の流れを見直すプロジェクト",
            teamComp: "8名（デザイナー2名、エンジニア5名、プロダクトマネージャー1名）",
            scale: "利用者30万人",
            role: "プロダクトデザイナー（ユーザー調査、情報設計、プロトタイプの作成、UIデザインを担当）",
            achievements: [
                "・利用者12名への調査をもとに記録画面を見直し、1か月後の継続率を25%から40%に改善",
                "・初回の設定の手順を8画面から4画面に減らし、設定の完了率を1.4倍に向上",
                "・デザインシステムを構築し、新しい画面のデザイン期間を50%短縮",
                "・ユーザビリティテストを毎月実施し、開発前に課題を発見する体制を整備",
            ],
        },
        techStack: "Figma、Miro、Notion",
        certification: "ウェブデザイン技能検定2級",
        portfolio: {
            name: "図書館の予約アプリの改善提案",
            overview: "図書館の利用者への調査をもとに、予約アプリの操作の流れと画面を再設計した提案。試作品も作成。",
            techStack: "Figma",
        },
        snsPlatform: BEHANCE,
        selfPromotion: {
            title: "調査に基づいて設計する力",
            content:
                "利用者への調査で課題を発見し、画面の設計に反映することができます。特に、利用者への聞き取りと行動の分析に強みがあり、前職ではアプリの1か月後の継続率を25%から40%に改善した実績があります。",
        },
    },
};

export const getExamples = (occupation: Occupation | null | undefined): OccupationExamples =>
    occupation ? EXAMPLES[occupation] : DEFAULT_EXAMPLES;

/** 登録が0件のときに表示する記入例 */
export const getEntryExamples = (
    section: ListSectionName,
    occupation: Occupation | null | undefined,
): { name: string; value: string }[] => {
    const { project, certification, portfolio, snsPlatform, selfPromotion } = getExamples(occupation);
    switch (section) {
        case "career":
            return [
                { name: "会社名", value: "株式会社ABC" },
                { name: "入社年月", value: "2020/04" },
                { name: "退職年月", value: "在職中" },
            ];
        case "project":
            return [
                { name: "会社名", value: "株式会社ABC" },
                { name: "プロジェクト名", value: project.name },
                { name: "開始年月", value: project.startDate },
                { name: "終了年月", value: "2024/03" },
                { name: "役割", value: project.role },
            ];
        case "certification":
            return [
                { name: "資格名", value: certification },
                { name: "取得年月", value: "2020/04" },
            ];
        case "portfolio":
            return [
                { name: "ポートフォリオ名", value: portfolio.name },
                { name: "リンク", value: "https://example.com" },
                { name: "技術スタック", value: portfolio.techStack },
            ];
        case "snsPlatform":
            return [
                { name: "プラットフォーム名", value: snsPlatform.name },
                { name: "リンク", value: snsPlatform.link },
            ];
        case "selfPromotion":
            return [
                { name: "タイトル", value: selfPromotion.title },
                { name: "内容", value: selfPromotion.guideContent ?? selfPromotion.content },
            ];
    }
};
