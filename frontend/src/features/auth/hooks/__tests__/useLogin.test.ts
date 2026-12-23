import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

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
import {
    createApiResponse,
    createQueryWrapper,
    installPasskeyMock,
    mutateHook,
    readRequest,
    removePasskeyMock,
    resetStoresAndMocks,
} from "@/test";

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
        passkeys: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.mocked(getUserInfo).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "setLogin");
        mockedNavigate.mockReset();
    });

    afterEach(removePasskeyMock);

    it.each([
        ["パスキーが未登録", [], paths.passkey.invite],
        [
            "パスキーが登録済み",
            [{ id: "passkey-1", name: "Windows Hello", createdAt: "2026-12-01T09:00:00Z", lastUsedAt: null }],
            paths.resume.list,
        ],
    ])("パスキーを使える端末で%sの利用者を、登録の案内か一覧へ移すこと", async (_, passkeys, destination) => {
        installPasskeyMock();
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 200));
        vi.mocked(getUserInfo).mockResolvedValueOnce({ ...fakeUser, passkeys });

        const { result } = renderHook(() => useLogin(), { wrapper });
        mutateHook(result, payload);

        await waitFor(() => expect(mockedNavigate).toHaveBeenCalledWith(destination, { replace: true }));
    });

    it("ステータス200時は2FA無効としてユーザ情報取得・ログイン・リダイレクトが行われること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse("12345", 200));
        vi.mocked(getUserInfo).mockResolvedValueOnce(fakeUser);

        const { result } = renderHook(() => useLogin(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/login",
            method: "POST",
            body: payload,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(getUserInfo).toHaveBeenCalled();

        expect(useUserAuthStore.getState().setLogin).toHaveBeenCalledWith(fakeUser);

        expect(mockedNavigate).toHaveBeenCalledWith(paths.resume.list, { replace: true });
    });

    it("ステータス202時は2FA有効として二段階認証画面へのリダイレクトのみ行われること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse("", 202));

        const { result } = renderHook(() => useLogin(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(getUserInfo).not.toHaveBeenCalled();

        expect(useUserAuthStore.getState().setLogin).not.toHaveBeenCalled();

        expect(mockedNavigate).toHaveBeenCalledWith(paths.twoFactor, { replace: true });
    });
});
