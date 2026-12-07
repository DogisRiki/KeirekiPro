import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

// 利用者の情報の取得は、まだ共通の部品に替わっていないため、元の送り方を差し替える
vi.mock("@/lib", () => ({
    protectedApiClient: { get: vi.fn() },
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
import { useVerifyTwoFactor } from "@/features/auth";
import { protectedApiClient } from "@/lib";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useVerifyTwoFactor", () => {
    const wrapper = createQueryWrapper();
    const dummyCode = "123456";
    const dummyUser = {
        id: "1",
        email: null,
        username: "test-user",
        profileImage: null,
        twoFactorAuthEnabled: false,
        hasPassword: true,
        authProviders: [],
        emailVerified: true,
        pendingEmail: null,
    };

    beforeEach(() => {
        // Zustandストアをクリア
        resetStoresAndMocks([]);
        // HTTPモックをリセット
        vi.mocked(publicFetch).mockReset();
        vi.mocked(protectedApiClient.get).mockReset();
        // ストアメソッドをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "setLogin");
        mockedNavigate.mockReset();
    });

    it("成功時はエラーストアをクリア・ログイン情報取得・認証ストア更新・リダイレクトが実行されること", async () => {
        // 二段階認証の成功レスポンスをセット
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));
        // getUserInfoの成功レスポンスをセット
        vi.mocked(protectedApiClient.get).mockResolvedValueOnce({ data: dummyUser } as Awaited<
            ReturnType<typeof protectedApiClient.get>
        >);

        // フックをレンダリング
        const { result } = renderHook(() => useVerifyTwoFactor(), { wrapper });

        // ミューテート実行
        mutateHook(result, dummyCode);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // 二段階認証の API に、コードを JSON で送ること
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/2fa/verify",
            method: "POST",
            body: { code: dummyCode },
            accept: DEFAULT_ACCEPT,
        });

        // getUserInfoが呼び出されること
        expect(protectedApiClient.get).toHaveBeenCalledWith("/users/me");

        // setLoginが取得したユーザー情報で呼び出されること
        expect(useUserAuthStore.getState().setLogin).toHaveBeenCalledWith(dummyUser);

        // navigateが正しい引数で呼び出されること
        expect(mockedNavigate).toHaveBeenCalledWith(paths.resume.list, { replace: true });
    });
});
