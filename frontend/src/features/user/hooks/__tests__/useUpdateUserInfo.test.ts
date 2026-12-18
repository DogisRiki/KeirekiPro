import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useUpdateUserInfo } from "@/features/user";
import type { UpdateUserInfoRequest, UserInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

describe("useUpdateUserInfo", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        // 状態の置き場とモック関数をリセット
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "updateUserInfo");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("成功時はエラーストアがクリアされ、ストア更新・通知が実行されること", async () => {
        const payload: UpdateUserInfoRequest = {
            username: "newuser",
        };
        // APIレスポンス
        const returnedUser: User = {
            id: "123",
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
        };
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(returnedUser));

        // フックをレンダリング
        const { result } = renderHook(() => useUpdateUserInfo(), { wrapper });

        // ミューテート実行
        mutateHook(result, payload);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // 利用者の情報を更新する API に、入力した値をフォームで送ること
        const request = readRequest(protectedFetch);
        expect(request).toMatchObject({ url: "/api/users/me", method: "PUT", accept: DEFAULT_ACCEPT });
        expect(request.body).toBeInstanceOf(FormData);
        expect([...(request.body as FormData).entries()]).toEqual([["username", "newuser"]]);

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().message).toBeNull();
        expect(useErrorMessageStore.getState().errors).toEqual({});

        // ストア更新が呼ばれていること
        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(returnedUser);

        // 通知がセットされていること
        expect(useNotificationStore.getState().message).toBe("ユーザー情報を更新しました。");
        expect(useNotificationStore.getState().type).toBe("success");
        expect(useNotificationStore.getState().isShow).toBe(true);
    });

    it("API が外部認証の一覧を null で返したときは、空の一覧にしてストアに反映すること", async () => {
        const returned: UserInfoResponse = {
            id: "123",
            email: "test-user@example.com",
            username: "test-user",
            profileImage: null,
            twoFactorAuthEnabled: true,
            hasPassword: true,
            authProviders: null,
            roles: ["USER"],
            emailVerified: true,
            pendingEmail: null,
            adminMailOptIn: true,
        };
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(returned));

        const { result } = renderHook(() => useUpdateUserInfo(), { wrapper });

        mutateHook(result, { twoFactorAuthEnabled: true });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // 二段階認証の設定は文字列にしてフォームで送ること
        expect([...(readRequest(protectedFetch).body as FormData).entries()]).toEqual([
            ["twoFactorAuthEnabled", "true"],
        ]);
        const expected: User = {
            id: "123",
            email: "test-user@example.com",
            username: "test-user",
            profileImage: null,
            twoFactorAuthEnabled: true,
            hasPassword: true,
            authProviders: [],
            roles: ["USER"],
            emailVerified: true,
            pendingEmail: null,
            adminMailOptIn: true,
        };
        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(expected);
    });
});
