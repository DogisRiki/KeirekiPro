import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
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
        // 状態の置き場とモック関数をリセット
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockedNavigate.mockReset();
        // 各種ストアをスパイ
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
        // モックレスポンス(設定したメールアドレスは、確認を済ませるまで設定待ちになる)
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

        // フックをレンダリング
        const { result } = renderHook(() => useSetEmailAndPassword(), { wrapper });

        // ミューテート実行
        mutateHook(result, payload);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // メールアドレスとパスワードを設定する API に、入力した値を送ること
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me/email-password",
            method: "POST",
            body: { email: "new@example.com", password: "pass123", confirmPassword: "pass123" },
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // setNotificationが正しい引数で呼び出されること
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "確認のメールを送りました。\nメールの中の確認のリンクを押すまで、メールアドレスは設定待ちです。",
            "success",
        );

        // updateUserInfoが正しい引数で呼び出されること
        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(returnedUser);

        // navigateが正しい引数で呼び出されること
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

        // フックをレンダリング
        const { result } = renderHook(() => useSetEmailAndPassword(), { wrapper });

        // ミューテート実行
        mutateHook(result, payload);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // メールアドレスを入れずに送ること
        expect(readRequest(protectedFetch).body).toEqual({ password: "pass123", confirmPassword: "pass123" });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // setNotificationが正しい引数で呼び出されること
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "パスワードを設定しました。",
            "success",
        );

        // updateUserInfoが正しい引数で呼び出されること
        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith(returnedUser);

        // navigateが正しい引数で呼び出されること
        expect(mockedNavigate).toHaveBeenCalledWith(paths.user, { replace: true });
    });
});
