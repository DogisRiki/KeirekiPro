import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

const mockedNavigate = vi.hoisted(() => vi.fn());
vi.mock("react-router", async () => {
    const actual = await vi.importActual<typeof ReactRouter>("react-router");
    return {
        ...actual,
        useNavigate: () => mockedNavigate,
    };
});

import { renderHook, waitFor } from "@testing-library/react";

import { paths } from "@/config/paths";
import { useSetEmailAndPassword } from "@/features/user";
import type { SetEmailAndPasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

describe("useSetEmailAndPassword", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockedNavigate.mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        vi.spyOn(useUserAuthStore.getState(), "updateUserInfo");
    });

    it("成功すると確認のメールを送ったことと設定待ちであることを伝える文を出す", async () => {
        const payload: SetEmailAndPasswordRequest = {
            email: "new@example.com",
            password: "pass123",
            confirmPassword: "pass123",
        };
        // 設定したメールアドレスは、確認を済ませるまで設定待ちになる
        const returnedUser: User = {
            id: "1",
            email: null,
            username: "test-user",
            profileImage: null,
            twoFactorAuthEnabled: false,
            hasPassword: true,
            authProviders: ["google"],
            roles: ["USER"],
            emailVerified: false,
            pendingEmail: "new@example.com",
            adminMailOptIn: true,
        };
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(returnedUser));

        const { result } = renderHook(() => useSetEmailAndPassword(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me/email-password",
            method: "POST",
            body: { email: "new@example.com", password: "pass123", confirmPassword: "pass123" },
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "確認のメールを送りました。\nメールの中の確認のリンクを押すまで、メールアドレスは設定待ちです。",
            "success",
        );

        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(returnedUser);

        expect(mockedNavigate).toHaveBeenCalledWith(paths.user, { replace: true });
    });

    it("メールアドレスなしペイロードの場合、ストア更新・通知・リダイレクトが実行されること", async () => {
        const payload: SetEmailAndPasswordRequest = {
            password: "pass123",
            confirmPassword: "pass123",
        };
        const returnedUser: User = {
            id: "1",
            email: null,
            username: "test-user",
            profileImage: null,
            twoFactorAuthEnabled: false,
            hasPassword: true,
            authProviders: [],
            roles: ["USER"],
            emailVerified: true,
            pendingEmail: null,
            adminMailOptIn: true,
        };
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(returnedUser));

        const { result } = renderHook(() => useSetEmailAndPassword(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch).body).toEqual({ password: "pass123", confirmPassword: "pass123" });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "パスワードを設定しました。",
            "success",
        );

        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(returnedUser);

        expect(mockedNavigate).toHaveBeenCalledWith(paths.user, { replace: true });
    });
});
