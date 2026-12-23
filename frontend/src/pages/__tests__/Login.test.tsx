import { screen } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { env } from "@/config/env";
import type { Notice } from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { Login } from "@/pages/Login";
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

describe("Login", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(notices));
    });

    it("お知らせの欄を置く", async () => {
        renderWithProviders(<Login />);

        const region = await screen.findByRole("region", { name: "お知らせ" });
        expect(region).toHaveTextContent("【KeirekiPro】サービス終了のお知らせ");

        // アプリの名前の下、ログインの欄の上に置く
        const appName = screen.getByText(env.APP_NAME);
        const passkeyLogin = screen.getByRole("button", { name: "パスキーでログイン" });
        expect(appName.compareDocumentPosition(region) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(region.compareDocumentPosition(passkeyLogin) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    });
});
