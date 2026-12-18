import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

vi.mock("@/hooks", () => ({
    getUserInfo: vi.fn(),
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
import { useLogin } from "@/features/auth";
import { getUserInfo } from "@/hooks";
import type { LoginRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useLogin", () => {
    const wrapper = createQueryWrapper();
    const payload: LoginRequest = { email: "test-user@example.com", password: "pass123" };
    const fakeUser = {
        id: "1",
        email: "test-user@example.com",
        username: "test-user",
        profileImage: null,
        twoFactorAuthEnabled: false,
        hasPassword: true,
        authProviders: [],
        roles: [],
        emailVerified: true,
        pendingEmail: null,
        adminMailOptIn: true,
    };

    beforeEach(() => {
        // 状態の置き場をクリア
        resetStoresAndMocks([]);
        // publicFetchのモックをリセット
        vi.mocked(publicFetch).mockReset();
        // getUserInfoのモックをリセット
        vi.mocked(getUserInfo).mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "setLogin");
        // navigateをリセット
        mockedNavigate.mockReset();
    });

    it("ステータス200時は2FA無効としてユーザ情報取得・ログイン・リダイレクトが行われること", async () => {
        // publicFetchの成功レスポンスをセット
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse("12345", 200));
        // getUserInfoの戻り値をセット
        vi.mocked(getUserInfo).mockResolvedValueOnce(fakeUser);

        // フックをレンダリング
        const { result } = renderHook(() => useLogin(), { wrapper });

        // ミューテート実行
        mutateHook(result, payload);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // ログインの API に、メールアドレスとパスワードを JSON で送ること
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/login",
            method: "POST",
            body: payload,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // getUserInfoが呼び出されること
        expect(getUserInfo).toHaveBeenCalled();

        // setLoginが正しいユーザ情報で呼び出されること
        expect(useUserAuthStore.getState().setLogin).toHaveBeenCalledWith(fakeUser);

        // リダイレクトが正しい引数で呼び出されること
        expect(mockedNavigate).toHaveBeenCalledWith(paths.resume.list, { replace: true });
    });

    it("ステータス202時は2FA有効として二段階認証画面へのリダイレクトのみ行われること", async () => {
        // publicFetchの成功レスポンスをセット
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse("", 202));

        // フックをレンダリング
        const { result } = renderHook(() => useLogin(), { wrapper });

        // ミューテート実行
        mutateHook(result, payload);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // getUserInfoは呼ばれないこと
        expect(getUserInfo).not.toHaveBeenCalled();

        // setLoginは呼ばれないこと
        expect(useUserAuthStore.getState().setLogin).not.toHaveBeenCalled();

        // リダイレクトが正しい引数で呼び出されること
        expect(mockedNavigate).toHaveBeenCalledWith(paths.twoFactor, { replace: true });
    });
});
