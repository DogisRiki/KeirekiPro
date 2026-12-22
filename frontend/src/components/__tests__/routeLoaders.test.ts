import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { paths } from "@/config/paths";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { ProtectedLoader, PublicLoader } from "@/routes/AppLoader";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, readRequest, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const user: User = {
    id: "user-1",
    email: "user@example.com",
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

const expectRedirectResponse = async (loaderPromise: Promise<unknown>, location: string) => {
    let response: unknown;

    try {
        await loaderPromise;
    } catch (error) {
        response = error;
    }

    expect(response).toBeInstanceOf(Response);
    expect((response as Response).status).toBe(302);
    expect((response as Response).headers.get("Location")).toBe(location);
};

describe("route loaders", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("PublicLoaderは認証済みの場合に職務経歴書一覧へredirectすること", async () => {
        useUserAuthStore.getState().setLogin(user);

        await expectRedirectResponse(PublicLoader(), paths.resume.list);
    });

    it("ProtectedLoaderは未認証でcurrent userを取得できない場合にloginへredirectすること", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(401, undefined, new Headers()));

        await expectRedirectResponse(ProtectedLoader(), paths.login);
    });

    it("ProtectedLoaderはcurrent user取得後にstoreへ認証状態を反映すること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(user));

        await expect(ProtectedLoader()).resolves.toBeNull();

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useUserAuthStore.getState().user).toEqual(user);
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
    });

    it("ProtectedLoaderはAPIが外部認証の一覧をnullで返したときに空の一覧にしてstoreへ反映すること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ ...user, authProviders: null }));

        await expect(ProtectedLoader()).resolves.toBeNull();

        expect(useUserAuthStore.getState().user).toEqual(user);
    });

    it.each([
        ["PublicLoader", PublicLoader],
        ["ProtectedLoader", ProtectedLoader],
    ])("%sは起動のときの利用者の情報の取得を skipAuthRefresh を付けて送ること", async (_, loader) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(user));

        await loader().catch(() => undefined);

        expect(protectedFetch).toHaveBeenCalledTimes(1);
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ skipAuthRefresh: true });
    });

    it("PublicLoaderは未認証でcurrent userを取得できない場合にそのまま画面を出すこと", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(401, undefined, new Headers()));

        await expect(PublicLoader()).resolves.toBeNull();
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
    });
});
