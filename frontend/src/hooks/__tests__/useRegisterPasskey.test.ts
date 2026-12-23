import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook } from "@testing-library/react";

import { passkeyMessage } from "@/config/messages";
import { useRegisterPasskey } from "@/hooks";
import { protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import {
    createApiResponse,
    createCancelError,
    createQueryWrapper,
    installPasskeyMock,
    mutateHook,
    passkeyCreationOptions,
    readRequest,
    registrationCredentialJson,
    removePasskeyMock,
    resetStoresAndMocks,
    waitForHookError,
    waitForHookSuccess,
} from "@/test";
import type { User } from "@/types";

const user: User = {
    id: "user-1",
    email: "user@example.com",
    username: "current-user",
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

describe("useRegisterPasskey", () => {
    const wrapper = createQueryWrapper();
    let passkey: ReturnType<typeof installPasskeyMock>;

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        useUserAuthStore.getState().setLogin(user);
        passkey = installPasskeyMock();
    });

    afterEach(removePasskeyMock);

    it("作ったパスキーを送り、取り直した利用者の情報をストアに入れて、登録したことを伝えること", async () => {
        const registeredUser: User = {
            ...user,
            hasPassword: false,
            twoFactorAuthEnabled: false,
            passkeys: [{ id: "passkey-1", name: "Windows Hello", createdAt: "2026-12-01T09:00:00Z", lastUsedAt: null }],
        };
        vi.mocked(protectedFetch)
            .mockResolvedValueOnce(createApiResponse(passkeyCreationOptions))
            .mockResolvedValueOnce(createApiResponse(undefined, 204))
            .mockResolvedValueOnce(createApiResponse(registeredUser));

        const { result } = renderHook(() => useRegisterPasskey(), { wrapper });
        mutateHook(result, undefined);

        await waitForHookSuccess(result);
        expect(readRequest(protectedFetch)).toMatchObject({ url: "/api/users/me/passkeys/options", method: "POST" });
        expect(readRequest(protectedFetch, 1)).toMatchObject({
            url: "/api/users/me/passkeys",
            method: "POST",
            body: registrationCredentialJson,
        });
        expect(useUserAuthStore.getState().user).toEqual(registeredUser);
        expect(useNotificationStore.getState()).toMatchObject({ message: passkeyMessage.registered, type: "success" });
    });

    it("パスキーの作成を取り消したら、登録を送らずに、もう一度試すよう伝えること", async () => {
        passkey.create.mockRejectedValue(createCancelError());
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(passkeyCreationOptions));

        const { result } = renderHook(() => useRegisterPasskey(), { wrapper });
        mutateHook(result, undefined);

        await waitForHookError(result);
        expect(protectedFetch).toHaveBeenCalledTimes(1);
        expect(useErrorMessageStore.getState().message).toBe(passkeyMessage.registrationFailed);
        expect(useUserAuthStore.getState().user).toEqual(user);
    });
});
