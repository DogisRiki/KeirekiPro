import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { screen } from "@testing-library/react";

import type { Resume, SectionName } from "@/features/resume";
import { createCurrentSection, useResumeStore } from "@/features/resume";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume, emptyTechStack } from "../../../__tests__/resumeTestData";

const filledResume = (): Resume => {
    const base = cloneResume();
    return {
        ...base,
        lastName: "鈴木",
        firstName: "一郎",
        projects: [{ ...base.projects[0], overview: "概要です", achievement: "成果" }],
        certifications: [{ id: "certification-1", name: "応用情報技術者試験", date: "2020-04" }],
        portfolios: [
            { id: "portfolio-1", name: "作品", overview: "作品の概要", techStack: null, link: "https://a.example" },
        ],
        snsPlatforms: [{ id: "sns-1", name: "Zenn", link: "https://zenn.dev/example" }],
        selfPromotions: [{ id: "self-1", title: "強み", content: "自己PRの内容" }],
    };
};

const infrastructureCases: { section: SectionName; id: string | null; examples: string[] }[] = [
    { section: "summary", id: null, examples: ["インフラエンジニアとして、サーバーとネットワークの設計"] },
    {
        section: "project",
        id: "project-1",
        examples: [
            "基幹システムのAWS移行プロジェクト",
            "オンプレミス環境で稼働している",
            "インフラエンジニア5名",
            "サーバー50台、ネットワーク機器20台",
            "インフラリーダー",
            "・サーバーの構築を自動化し",
            "AWS、Windows Server、Zabbix",
        ],
    },
    { section: "certification", id: "certification-1", examples: ["LPIC-1"] },
    {
        section: "portfolio",
        id: "portfolio-1",
        examples: ["自宅サーバーの監視環境", "自宅サーバーの稼働状況", "Terraform, Prometheus, Grafana"],
    },
    { section: "selfPromotion", id: "self-1", examples: ["安定稼働を支える運用改善力", "障害の原因を分析し"] },
];

const cases: { section: SectionName; id: string | null; label: RegExp; example: string; count?: string }[] = [
    { section: "basicInfo", id: null, label: /^職務経歴書名/, example: "KeirekiPro" },
    { section: "basicInfo", id: null, label: /^姓/, example: "山田" },
    { section: "basicInfo", id: null, label: /^名/, example: "太郎" },
    { section: "summary", id: null, label: /^職務要約/, example: "約7年間従事しています", count: "2 / 400" },
    { section: "workingConditions", id: null, label: /^稼働可能日数/, example: "週5日（月140〜180時間）" },
    { section: "workingConditions", id: null, label: /^稼働開始可能日/, example: "即日、2027年4月1日〜" },
    { section: "workingConditions", id: null, label: /^稼働形態/, example: "フルリモート希望（月1回の出社は可）" },
    { section: "workingConditions", id: null, label: /^最寄り駅/, example: "JR山手線 渋谷駅" },
    { section: "workingConditions", id: null, label: /^希望単価/, example: "月80万円（税別）、応相談" },
    { section: "career", id: "career-1", label: /^会社名/, example: "株式会社ABC" },
    { section: "project", id: "project-1", label: /^会社名/, example: "株式会社ABC" },
    {
        section: "project",
        id: "project-1",
        label: /^プロジェクト名/,
        example: "ECサイトのマイクロサービス化プロジェクト",
    },
    { section: "project", id: "project-1", label: /^プロジェクト概要/, example: "導入実績25万店舗", count: "4 / 1000" },
    { section: "project", id: "project-1", label: /^URL/, example: "https://example.com" },
    { section: "project", id: "project-1", label: /^チーム構成/, example: "8名" },
    { section: "project", id: "project-1", label: /^規模/, example: "プロジェクト全体20名" },
    { section: "project", id: "project-1", label: /^役割/, example: "テックリード" },
    {
        section: "project",
        id: "project-1",
        label: /^主な成果/,
        example: "・デプロイ頻度を週1回から1日3回に改善",
        count: "2 / 1000",
    },
    { section: "certification", id: "certification-1", label: /^資格名/, example: "基本情報技術者試験" },
    { section: "portfolio", id: "portfolio-1", label: /^ポートフォリオ名/, example: "TaskFlow" },
    {
        section: "portfolio",
        id: "portfolio-1",
        label: /^ポートフォリオ概要/,
        example: "個人の生産性向上",
        count: "5 / 1000",
    },
    { section: "portfolio", id: "portfolio-1", label: /^リンク/, example: "http" },
    {
        section: "portfolio",
        id: "portfolio-1",
        label: /^技術スタック/,
        example: "React, TypeScript, Firebase",
        count: "0 / 1000",
    },
    { section: "snsPlatform", id: "sns-1", label: /^プラットフォーム名/, example: "GitHub" },
    { section: "snsPlatform", id: "sns-1", label: /^リンク/, example: "http" },
    { section: "selfPromotion", id: "self-1", label: /^タイトル/, example: "技術的な課題解決能力" },
    {
        section: "selfPromotion",
        id: "self-1",
        label: /^内容/,
        example: "常に技術トレンドをキャッチアップし",
        count: "7 / 1000",
    },
];

describe("入力項目の下の記入例と文字数", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
        vi.mocked(protectedFetch).mockImplementation((url) =>
            Promise.resolve(createApiResponse(url === "/api/tech-stacks" ? emptyTechStack : { names: [] })),
        );
    });

    it.each(cases)(
        "$section の $label は、入力した後も記入例を表示し、上限がある複数行の項目だけに文字数を表示すること",
        ({ section, id, label, example, count }) => {
            const store = useResumeStore.getState();
            store.setResume(filledResume());
            store.setActiveSection(section);
            store.setActiveEntryId(id);
            renderWithProviders(createCurrentSection(section));

            const input = screen
                .getAllByLabelText<HTMLInputElement>(label)
                .find((element) => element.matches("input, textarea"))!;
            const guide = document.getElementById(input.getAttribute("aria-describedby")!)!;
            expect(guide).toHaveTextContent("（例）");
            expect(guide).toHaveTextContent(example);
            expect(guide.textContent?.match(/\d+ \/ (400|1000)$/)?.[0]).toBe(count);
        },
    );

    it.each(infrastructureCases)(
        "職種を選択すると、$section の記入例を、その職種の内容にすること",
        ({ section, id, examples }) => {
            const store = useResumeStore.getState();
            store.setResume({ ...filledResume(), occupation: "infrastructure" });
            store.setActiveSection(section);
            store.setActiveEntryId(id);
            const { container } = renderWithProviders(createCurrentSection(section));

            examples.forEach((example) => expect(container).toHaveTextContent(example));
        },
    );
});
