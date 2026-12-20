import { act, screen, waitFor } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 利用者の情報の取得と保存の要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { SettingUserContainer } from "@/features/user";
import { type ApiResponse, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const baseUser: User = {
    id: "user-1",
    email: "user@example.com",
    username: "current-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
};

const isUserInfoRequest = (url: string, method: string | undefined) => url === "/api/users/me" && method === "GET";

// 設定の画面は、開くと利用者の情報を取り直す。その答えはサーバーの今の利用者で返し、保存の要求には積んだ答えを順に返す
let serverUser: User = baseUser;
const queuedResponses: ApiResponse<unknown>[] = [];

// 利用者の情報の取得を除いた、保存で送った要求の中身
const sentBodies = () =>
    vi
        .mocked(protectedFetch)
        .mock.calls.map((_, index) => readRequest(protectedFetch, index))
        .filter((request) => !isUserInfoRequest(request.url, request.method))
        .map((request) => [...(request.body as FormData).entries()]);

describe("SettingUserContainer の受信の設定", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        serverUser = baseUser;
        queuedResponses.length = 0;
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(async (url, options) =>
            isUserInfoRequest(url, options.method) ? createApiResponse(serverUser) : queuedResponses.shift(),
        );
    });

    it("値が変わったときだけ adminMailOptIn を送る", async () => {
        useUserAuthStore.getState().setLogin(baseUser);
        queuedResponses.push(
            createApiResponse({ ...baseUser, username: "updated-user" }),
            createApiResponse({ ...baseUser, username: "updated-user", adminMailOptIn: false }),
        );

        const { user } = renderWithProviders(<SettingUserContainer />);

        // 2段階認証の切り替えの下に置く
        const twoFactor = await screen.findByRole("switch", { name: /二段階認証/ });
        const optIn = screen.getByRole("switch", { name: /お知らせメールの受信/ });
        expect(twoFactor.compareDocumentPosition(optIn) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(optIn).toBeChecked();

        // スイッチを触らずに保存したときは送らない
        const usernameInput = screen.getByRole("textbox", { name: /ユーザー名/ });
        await user.clear(usernameInput);
        await user.type(usernameInput, "updated-user");
        await user.click(screen.getByRole("button", { name: "保存" }));
        await waitFor(() => expect(sentBodies()).toHaveLength(1));
        expect(sentBodies()[0]).toEqual([["username", "updated-user"]]);

        // 切ってから保存したときは送り、保存の答えをストアに写す
        await user.click(optIn);
        await user.click(screen.getByRole("button", { name: "保存" }));
        await waitFor(() => expect(sentBodies()).toHaveLength(2));
        expect(sentBodies()[1]).toEqual([["adminMailOptIn", "false"]]);
        await waitFor(() => expect(useUserAuthStore.getState().user?.adminMailOptIn).toBe(false));
    });

    it("サーバーから届いた受信の設定を出し、欄の誤りをスイッチの下に出す", async () => {
        useUserAuthStore.getState().setLogin(baseUser);
        serverUser = { ...baseUser, adminMailOptIn: false };

        renderWithProviders(<SettingUserContainer />);

        await waitFor(() => expect(screen.getByRole("switch", { name: /お知らせメールの受信/ })).not.toBeChecked());

        act(() => {
            useErrorMessageStore.setState({
                message: null,
                errors: { adminMailOptIn: ["受信の設定が正しくありません。"] },
            });
        });
        const error = await screen.findByText(/受信の設定が正しくありません。/);
        const optIn = screen.getByRole("switch", { name: /お知らせメールの受信/ });
        expect(optIn.compareDocumentPosition(error) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(
            screen.getByText("パスワード設定済み").compareDocumentPosition(error) & Node.DOCUMENT_POSITION_PRECEDING,
        ).toBeTruthy();
    });
});
