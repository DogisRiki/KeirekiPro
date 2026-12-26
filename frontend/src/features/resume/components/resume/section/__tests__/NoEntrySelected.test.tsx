import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { screen } from "@testing-library/react";

import type { ListSectionName } from "@/features/resume";
import { createCurrentSection, useResumeStore } from "@/features/resume";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume, emptyTechStack } from "../../../__tests__/resumeTestData";

const cases: { section: ListSectionName; label: string }[] = [
    { section: "career", label: "職歴" },
    { section: "project", label: "プロジェクト" },
    { section: "certification", label: "保有資格" },
    { section: "portfolio", label: "ポートフォリオ" },
    { section: "snsPlatform", label: "SNS" },
    { section: "selfPromotion", label: "自己PR" },
];

describe("登録が0件のときの入力画面", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
        vi.mocked(protectedFetch).mockImplementation((url) =>
            Promise.resolve(createApiResponse(url === "/api/tech-stacks" ? emptyTechStack : { names: [] })),
        );
    });

    it.each(cases)("$section の入力画面は、追加のボタンを案内する文言だけを表示すること", ({ section, label }) => {
        const store = useResumeStore.getState();
        store.setResume(
            cloneResume({
                careers: [],
                projects: [],
                certifications: [],
                portfolios: [],
                snsPlatforms: [],
                selfPromotions: [],
            }),
        );
        store.setActiveSection(section);

        const { container } = renderWithProviders(createCurrentSection(section));

        expect(container).toHaveTextContent(new RegExp(`^「${label}を追加」を押すと、ここに入力項目が表示されます。$`));
        expect(screen.queryByRole("textbox")).not.toBeInTheDocument();
    });
});
