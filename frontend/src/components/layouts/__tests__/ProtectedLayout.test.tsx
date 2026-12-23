import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { screen, within } from "@testing-library/react";
import { Route, Routes } from "react-router";

import { ProtectedLayout } from "@/components/layouts";
import { protectedFetch } from "@/lib/apiClient";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const loginUser: User = {
    id: "user-1",
    email: "user@example.com",
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

describe("ProtectedLayout", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("上部の帯に NoticeBell を出す", async () => {
        useUserAuthStore.getState().setLogin(loginUser);
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse({ count: 5 }));

        renderWithProviders(
            <Routes>
                <Route path="/" element={<ProtectedLayout />}>
                    <Route index element={<div>protected page</div>} />
                </Route>
            </Routes>,
        );

        const banner = screen.getByRole("banner");
        const bell = await within(banner).findByRole("button", { name: "お知らせ(未読 5 件)" });
        expect(readRequest(protectedFetch).url).toBe("/api/notices/unread-count");

        // 題名とユーザーメニューの間に置き、テーマの切り替えのスイッチは帯に出さない
        const title = within(banner).getByText("KeirekiPro");
        const userMenu = within(banner).getByText("test-user");
        expect(title.compareDocumentPosition(bell) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(bell.compareDocumentPosition(userMenu) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(within(banner).queryByRole("switch")).not.toBeInTheDocument();
    });
});
