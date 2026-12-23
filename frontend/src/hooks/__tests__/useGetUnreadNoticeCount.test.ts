import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { UNREAD_NOTICE_COUNT_QUERY_KEY, useGetUnreadNoticeCount } from "@/hooks";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";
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

describe("useGetUnreadNoticeCount", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("ログインしているときは GET /api/notices/unread-count を送り、読んでいない数を返す", async () => {
        useUserAuthStore.getState().setLogin(loginUser);
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ count: 4 }));

        const { result } = renderHook(() => useGetUnreadNoticeCount(), { wrapper: createQueryWrapper() });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));
        expect(result.current.data).toBe(4);
        expect(protectedFetch).toHaveBeenCalledTimes(1);
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/notices/unread-count",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        // お知らせを読んだ画面が数を取り直させるときに使うキー
        expect(UNREAD_NOTICE_COUNT_QUERY_KEY).toEqual(["getUnreadNoticeCount"]);
    });

    it("ログインしていないときは要求を送らない", async () => {
        const { result } = renderHook(() => useGetUnreadNoticeCount(), { wrapper: createQueryWrapper() });

        // 要求を送るなら、描いた直後に送り始める。少し待っても送らないことを確かめる
        await new Promise((resolve) => setTimeout(resolve, 20));
        expect(result.current.fetchStatus).toBe("idle");
        expect(result.current.data).toBeUndefined();
        expect(protectedFetch).not.toHaveBeenCalled();
    });

    it("数を取れなかったときは失敗の状態を返す", async () => {
        useUserAuthStore.getState().setLogin(loginUser);
        vi.mocked(protectedFetch).mockRejectedValueOnce(new Error("server error"));

        const { result } = renderHook(() => useGetUnreadNoticeCount(), { wrapper: createQueryWrapper() });

        await waitFor(() => expect(result.current.isError).toBe(true));
        expect(result.current.data).toBeUndefined();
    });
});
