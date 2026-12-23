import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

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

const emptyUserInfo: UserInfoResponse = {
    id: "123",
    email: null,
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: false,
    authProviders: [],
    roles: ["USER"],
    emailVerified: false,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

describe("useUpdateUserInfo", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "updateUserInfo");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("成功時はエラーストアがクリアされ、ストア更新・通知が実行されること", async () => {
        const payload: UpdateUserInfoRequest = {
            username: "newuser",
        };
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
            passkeys: [],
        };
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(returnedUser));

        const { result } = renderHook(() => useUpdateUserInfo(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const request = readRequest(protectedFetch);
        expect(request).toMatchObject({ url: "/api/users/me", method: "PUT", accept: DEFAULT_ACCEPT });
        expect(request.body).toBeInstanceOf(FormData);
        expect([...(request.body as FormData).entries()]).toEqual([["username", "newuser"]]);

        expect(useErrorMessageStore.getState().message).toBeNull();
        expect(useErrorMessageStore.getState().errors).toEqual({});

        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(returnedUser);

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
            passkeys: [],
        };
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(returned));

        const { result } = renderHook(() => useUpdateUserInfo(), { wrapper });

        mutateHook(result, { twoFactorAuthEnabled: true });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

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
            passkeys: [],
        };
        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(expected);
    });

    it.each<[UpdateUserInfoRequest, string]>([
        [{ twoFactorAuthEnabled: true }, "二段階認証を有効にしました。"],
        [{ twoFactorAuthEnabled: false }, "二段階認証を無効にしました。"],
        [{ adminMailOptIn: true }, "お知らせメールの受信を有効にしました。"],
        [{ adminMailOptIn: false }, "お知らせメールの受信を無効にしました。"],
    ])("%o を送ったときは「%s」と知らせること", async (payload, message) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(emptyUserInfo));
        const { result } = renderHook(() => useUpdateUserInfo(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(useNotificationStore.getState()).toMatchObject({ message, type: "success" }));
    });
});
