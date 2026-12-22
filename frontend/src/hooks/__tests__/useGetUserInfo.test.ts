import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useGetUserInfo } from "@/hooks";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

describe("useGetUserInfo", () => {
    // 前のテストで取った利用者の情報が残らないよう、テストごとに取った値の置き場を作り直す
    let wrapper: ReturnType<typeof createQueryWrapper>;

    const mockUser: User = {
        id: "1",
        email: "test-user@example.com",
        username: "test-user",
        profileImage: null,
        twoFactorAuthEnabled: false,
        hasPassword: true,
        authProviders: ["github"],
        roles: ["USER"],
        emailVerified: true,
        pendingEmail: null,
        adminMailOptIn: true,
        passkeys: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        wrapper = createQueryWrapper();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
    });

    it("成功時はAPIが呼び出され、データが返され、画面が出している誤りを消さないこと", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(mockUser));

        const { result } = renderHook(() => useGetUserInfo(), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useErrorMessageStore.getState().clearErrors).not.toHaveBeenCalled();

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(result.current.data).toEqual(mockUser);
    });

    it("画面の中で取るときは、期限切れのときにトークンを取り直せるよう、skipAuthRefresh を付けずに送ること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(mockUser));

        const { result } = renderHook(() => useGetUserInfo(), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]?.skipAuthRefresh).toBeUndefined();
    });

    it("API が外部認証の一覧を null で返したときは空の一覧にして返すこと", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ ...mockUser, authProviders: null }));

        const { result } = renderHook(() => useGetUserInfo(), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));
        expect(result.current.data?.authProviders).toEqual([]);
    });
});
