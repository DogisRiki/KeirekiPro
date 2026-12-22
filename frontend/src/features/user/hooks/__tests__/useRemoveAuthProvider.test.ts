import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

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
        passkeys: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useUserAuthStore.getState(), "updateUserInfo");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        useUserAuthStore.getState().setLogin(initialUser);
    });

    it("成功時はエラーストアがクリアされ、ユーザー情報と通知が更新されること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { result } = renderHook(() => useRemoveAuthProvider(), { wrapper });

        mutateHook(result, "google" as AuthProvider);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me/auth-provider/google",
            method: "DELETE",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(useUserAuthStore.getState().updateUserInfo).toHaveBeenCalledWith({
            ...initialUser,
            authProviders: ["github"],
        });

        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith("連携を解除しました。", "success");
    });
});
