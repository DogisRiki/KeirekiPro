import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useRemoveAuthProvider } from "@/features/user";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";
import type { AuthProvider, User } from "@/types";

describe("useRemoveAuthProvider", () => {
    const wrapper = createQueryWrapper();

    // テスト用の初期ユーザー情報
    const initialUser: User = {
        id: "1",
        email: "test-user@example.com",
        username: "test-user",
        profileImage: null,
        twoFactorAuthEnabled: false,
        hasPassword: true,
        authProviders: ["github", "google"],
        roles: ["USER"],
        emailVerified: true,
        pendingEmail: null,
        adminMailOptIn: true,
    };

    beforeEach(() => {
        // ストア・モック関数のリセット
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "updateUserInfo");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        // 認証ストアに初期ユーザーをセット
        useUserAuthStore.getState().setLogin(initialUser);
    });

    it("成功時はエラーストアがクリアされ、ユーザー情報と通知が更新されること", async () => {
        // protectedFetchの成功レスポンスをセット
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        // フックをレンダリング
        const { result } = renderHook(() => useRemoveAuthProvider(), { wrapper });

        // ミューテート実行（"google"を解除）
        mutateHook(result, "google" as AuthProvider);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // 解除する外部認証の名前を宛先に入れて、連携を解除する API を呼ぶこと
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me/auth-provider/google",
            method: "DELETE",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // updateUserInfoが呼ばれ、authProvidersから"google"が削除される
        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith({
            ...initialUser,
            authProviders: ["github"],
        });

        // setNotificationが正しい引数で呼び出されること
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith("連携を解除しました。", "success");
    });
});
