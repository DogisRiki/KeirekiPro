import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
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
import { useVerifyTwoFactor } from "@/features/auth";
import { DEFAULT_ACCEPT, protectedFetch, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import {
    createApiResponse,
    createQueryWrapper,
    installPasskeyMock,
    mutateHook,
    readRequest,
    removePasskeyMock,
    resetStoresAndMocks,
} from "@/test";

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
        roles: [],
        emailVerified: true,
        pendingEmail: null,
        passkeys: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.mocked(protectedFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "setLogin");
        mockedNavigate.mockReset();
    });

    afterEach(removePasskeyMock);

    it("成功時はエラーストアをクリア・ログイン情報取得・認証ストア更新・リダイレクトが実行されること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 200));
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(dummyUser));

        const { result } = renderHook(() => useVerifyTwoFactor(), { wrapper });

        mutateHook(result, dummyCode);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/2fa/verify",
            method: "POST",
            body: { code: dummyCode },
            accept: DEFAULT_ACCEPT,
        });

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useUserAuthStore.getState().setLogin).toHaveBeenCalledWith(dummyUser);

        expect(mockedNavigate).toHaveBeenCalledWith(paths.resume.list, { replace: true });
    });

    it("パスキーが未登録の管理者は、ログインの状態にせず、トークンを渡して必須の登録の画面へ移すこと", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(
            createApiResponse({ passkeyRegistrationToken: "admin-token" }, 202),
        );

        const { result } = renderHook(() => useVerifyTwoFactor(), { wrapper });
        mutateHook(result, dummyCode);

        await waitFor(() =>
            expect(mockedNavigate).toHaveBeenCalledWith(paths.passkey.register, {
                replace: true,
                state: { token: "admin-token", reason: "admin" },
            }),
        );
        expect(protectedFetch).not.toHaveBeenCalled();
        expect(useUserAuthStore.getState().setLogin).not.toHaveBeenCalled();
    });

    it("パスキーが未登録の利用者は、パスキーを使える端末では登録の案内へ移すこと", async () => {
        installPasskeyMock();
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 200));
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(dummyUser));

        const { result } = renderHook(() => useVerifyTwoFactor(), { wrapper });
        mutateHook(result, dummyCode);

        await waitFor(() => expect(mockedNavigate).toHaveBeenCalledWith(paths.passkey.invite, { replace: true }));
    });
});
