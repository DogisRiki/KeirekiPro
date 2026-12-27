import { screen } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import type { Notice } from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { LandingPage } from "@/pages/LandingPage";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";

const notices: Notice[] = [
    {
        id: "notice-1",
        title: "【KeirekiPro】サービス終了のお知らせ",
        body: "ご利用者 様",
        sentAt: "2027-03-31T10:00:00+09:00",
        purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
    },
];

describe("LandingPage", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(notices));
    });

    it("お知らせの欄を置く", async () => {
        renderWithProviders(<LandingPage />);

        const region = await screen.findByRole("region", { name: "お知らせ" });
        expect(region).toHaveTextContent("【KeirekiPro】サービス終了のお知らせ");

        // 最初の見出しとボタンの下、主な機能の上に置く
        const login = screen.getByRole("button", { name: "ログイン" });
        const features = screen.getByRole("heading", { name: "主な機能" });
        expect(login.compareDocumentPosition(region) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(region.compareDocumentPosition(features) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    });

    it("技術の数を約660種類と表示する", () => {
        renderWithProviders(<LandingPage />);

        expect(screen.getByText(/開発ツールなど約660種類の技術スタック/)).toBeInTheDocument();
        expect(screen.getByText(/使用した技術を約660種類から選択/)).toBeInTheDocument();
        expect(screen.queryByText(/570/)).not.toBeInTheDocument();
    });

    it("職種ごとの技術の分類を表示する", () => {
        renderWithProviders(<LandingPage />);

        for (const name of ["Frontend", "Backend", "Mobile", "Embedded", "Infrastructure", "Data & AI", "Tools"]) {
            expect(screen.getByRole("heading", { name })).toBeInTheDocument();
        }
        for (const item of [
            "OS・RTOS",
            "セキュリティ・認証基盤",
            "仮想化",
            "ネットワーク機器",
            "生成AI開発",
            "テスト管理・自動化",
            "AIツール",
            "業務システム・CMS",
        ]) {
            expect(screen.getByText(item)).toBeInTheDocument();
        }
    });

    it("職務経歴書のサンプルの画像と、PDF を別のタブで開くボタンを置く", () => {
        renderWithProviders(<LandingPage />);

        expect(screen.getByRole("heading", { name: "職務経歴書のサンプル" })).toBeInTheDocument();
        expect(screen.getAllByRole("img").map((image) => image.getAttribute("src"))).toEqual([
            expect.stringContaining("resume-sample-1.png"),
            expect.stringContaining("resume-sample-2.png"),
        ]);
        const link = screen.getByRole("link", { name: "サンプルのPDFを開く" });
        expect(link).toHaveAttribute("href", expect.stringContaining("resume-sample.pdf"));
        expect(link).toHaveAttribute("target", "_blank");
    });
});
