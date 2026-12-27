import type { ListSectionName, ProcessMap, SectionInfo, WorkingConditions } from "@/features/resume";
import {
    BasicInfoSection,
    CareerSection,
    CertificationSection,
    PortfolioSection,
    ProjectSection,
    SelfPromotionSection,
    SnsPlatformSection,
    SummarySection,
    WorkingConditionsSection,
} from "@/features/resume";

export const sections: SectionInfo[] = [
    { key: "basicInfo", label: "基本", type: "single", component: BasicInfoSection },
    { key: "summary", label: "職務要約", type: "single", component: SummarySection },
    { key: "workingConditions", label: "稼働条件", type: "single", component: WorkingConditionsSection },
    { key: "career", label: "職歴", type: "list", component: CareerSection },
    { key: "project", label: "プロジェクト", type: "list", component: ProjectSection },
    { key: "certification", label: "保有資格", type: "list", component: CertificationSection },
    { key: "portfolio", label: "ポートフォリオ", type: "list", component: PortfolioSection },
    { key: "snsPlatform", label: "SNS", type: "list", component: SnsPlatformSection },
    { key: "selfPromotion", label: "自己PR", type: "list", component: SelfPromotionSection },
] as const;

/** 入力画面と書類に表示する順に並べる。label は、backend が PDF に表示する項目名と同じにする */
export const WORKING_CONDITION_FIELDS: { name: keyof WorkingConditions; label: string; example: string }[] = [
    { name: "availableDays", label: "稼働可能日数", example: "週5日（月140〜180時間）" },
    { name: "availableFrom", label: "稼働開始可能日", example: "即日、2027年4月1日〜" },
    { name: "workStyle", label: "稼働形態", example: "フルリモート希望（月1回の出社は可）" },
    { name: "nearestStation", label: "最寄り駅", example: "JR山手線 渋谷駅" },
    { name: "desiredRate", label: "希望単価", example: "月80万円（税別）、応相談" },
];

export const processList: ProcessMap = {
    requirements: "要件定義",
    basicDesign: "基本設計",
    detailedDesign: "詳細設計",
    implementation: "実装・単体テスト",
    integrationTest: "結合テスト",
    systemTest: "総合テスト",
    maintenance: "運用・保守",
} as const;

export const techStackInfo = [
    {
        title: "フロントエンド",
        fields: [
            { label: "言語", path: ["frontend", "languages"] },
            { label: "フレームワーク", path: ["frontend", "frameworks"] },
            { label: "ライブラリ", path: ["frontend", "libraries"] },
            { label: "ビルドツール", path: ["frontend", "buildTools"] },
            { label: "パッケージマネージャー", path: ["frontend", "packageManagers"] },
            { label: "リンター", path: ["frontend", "linters"] },
            { label: "フォーマッター", path: ["frontend", "formatters"] },
            { label: "テストツール", path: ["frontend", "testingTools"] },
        ],
    },
    {
        title: "バックエンド",
        fields: [
            { label: "言語", path: ["backend", "languages"] },
            { label: "フレームワーク", path: ["backend", "frameworks"] },
            { label: "ライブラリ", path: ["backend", "libraries"] },
            { label: "ビルドツール", path: ["backend", "buildTools"] },
            { label: "パッケージマネージャー", path: ["backend", "packageManagers"] },
            { label: "リンター", path: ["backend", "linters"] },
            { label: "フォーマッター", path: ["backend", "formatters"] },
            { label: "テストツール", path: ["backend", "testingTools"] },
            { label: "ORM", path: ["backend", "ormTools"] },
            { label: "認証/認可", path: ["backend", "auth"] },
        ],
    },
    {
        title: "モバイル",
        fields: [
            { label: "言語", path: ["mobile", "languages"] },
            { label: "フレームワーク・ライブラリ", path: ["mobile", "frameworks"] },
            { label: "開発・配布ツール", path: ["mobile", "developmentTools"] },
        ],
    },
    {
        title: "インフラ",
        fields: [
            { label: "クラウド", path: ["infrastructure", "clouds"] },
            { label: "OS", path: ["infrastructure", "operatingSystems"] },
            { label: "仮想化", path: ["infrastructure", "virtualizationTools"] },
            { label: "コンテナ", path: ["infrastructure", "containers"] },
            { label: "データベース", path: ["infrastructure", "databases"] },
            { label: "Webサーバー", path: ["infrastructure", "webServers"] },
            { label: "ネットワーク機器", path: ["infrastructure", "networkDevices"] },
            { label: "CI/CD", path: ["infrastructure", "ciCdTools"] },
            { label: "IaC", path: ["infrastructure", "iacTools"] },
            { label: "監視", path: ["infrastructure", "monitoringTools"] },
            { label: "ロギング", path: ["infrastructure", "loggingTools"] },
        ],
    },
    {
        title: "データ分析・AI",
        fields: [
            { label: "データ基盤", path: ["dataAi", "dataPlatforms"] },
            { label: "BI", path: ["dataAi", "biTools"] },
            { label: "ETL・ワークフロー", path: ["dataAi", "etlTools"] },
            { label: "機械学習", path: ["dataAi", "machineLearningTools"] },
            { label: "生成AI開発", path: ["dataAi", "generativeAiTools"] },
        ],
    },
    {
        title: "開発支援ツール",
        fields: [
            { label: "ソース管理", path: ["tools", "sourceControls"] },
            { label: "プロジェクト管理", path: ["tools", "projectManagements"] },
            { label: "コミュニケーション", path: ["tools", "communicationTools"] },
            { label: "ドキュメント", path: ["tools", "documentationTools"] },
            { label: "API開発", path: ["tools", "apiDevelopmentTools"] },
            { label: "テスト管理・自動化", path: ["tools", "testManagementTools"] },
            { label: "デザイン", path: ["tools", "designTools"] },
            { label: "エディタ/IDE", path: ["tools", "editors"] },
            { label: "AIツール", path: ["tools", "aiTools"] },
            { label: "開発環境", path: ["tools", "developmentEnvironments"] },
        ],
    },
] as const;

/** backend の上限と同じ値。backend も UTF-16 の単位で数えるので、string.length と比べられる */
export const LONG_TEXT_MAX_LENGTH = 1000;
export const SUMMARY_MAX_LENGTH = 400;

/** 登録が0件のときに表示する、項目の呼び方と記入例 */
export const ENTRY_GUIDES: Record<ListSectionName, { label: string; examples: { name: string; value: string }[] }> = {
    career: {
        label: "職歴",
        examples: [
            { name: "会社名", value: "株式会社ABC" },
            { name: "入社年月", value: "2020/04" },
            { name: "退職年月", value: "在職中" },
        ],
    },
    project: {
        label: "プロジェクト",
        examples: [
            { name: "会社名", value: "株式会社ABC" },
            { name: "プロジェクト名", value: "ECサイトのマイクロサービス化プロジェクト" },
            { name: "開始年月", value: "2023/04" },
            { name: "終了年月", value: "2024/03" },
            { name: "役割", value: "テックリード（設計、実装、レビュー、技術選定を担当）" },
        ],
    },
    certification: {
        label: "保有資格",
        examples: [
            { name: "資格名", value: "基本情報技術者試験" },
            { name: "取得年月", value: "2020/04" },
        ],
    },
    portfolio: {
        label: "ポートフォリオ",
        examples: [
            { name: "ポートフォリオ名", value: "TaskFlow - タスク管理アプリケーション" },
            { name: "リンク", value: "https://example.com" },
            { name: "技術スタック", value: "React, TypeScript, Firebase" },
        ],
    },
    snsPlatform: {
        label: "SNS",
        examples: [
            { name: "プラットフォーム名", value: "GitHub" },
            { name: "リンク", value: "https://github.com/example" },
        ],
    },
    selfPromotion: {
        label: "自己PR",
        examples: [
            { name: "タイトル", value: "技術的な課題解決能力" },
            {
                name: "内容",
                value: "パフォーマンス最適化とスケーラブルなアーキテクチャ設計に強みがあり、前職では機能改善により平均レスポンスタイムを60%削減した実績があります。",
            },
        ],
    },
};

export const TEMP_ID_PREFIX = "temp_";

export const AUTO_SAVE_INTERVAL_MS = 5000;

/** 自動保存は利用者の操作なしに動くので、失敗しても編集中の画面から移らない */
export const AUTO_SAVE_REQUEST_OPTIONS = { skipErrorPage: true } as const;

export const DELETE_ENTRY_MUTATION_KEY = ["deleteResumeEntry"] as const;

/** 同じ項目の保存と削除が入れ替わって、削除した項目が戻らないように、1つずつ順に送る */
export const ENTRY_MUTATION_SCOPE = { id: "resumeEntry" } as const;

/** 編集画面の「エクスポートに必要な項目」から、カーソルを移すために使う */
export const BASIC_INFO_FIELD_IDS = {
    date: "resume-date",
    lastName: "resume-last-name",
    firstName: "resume-first-name",
} as const;

export const SUMMARY_FIELD_ID = "resume-summary";
