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
import { saveReauthenticationTab } from "@/utils";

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

const loaderArgs = (path: string) => ({ request: new Request(new URL(path, "http://localhost")) });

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
        sessionStorage.clear();
    });

    it("PublicLoaderは認証済みの場合に職務経歴書一覧へredirectすること", async () => {
        useUserAuthStore.getState().setLogin(user);

        await expectRedirectResponse(PublicLoader(loaderArgs(paths.login)), paths.resume.list);
    });

    it("ProtectedLoaderは未認証でcurrent userを取得できない場合にloginへredirectすること", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(401, undefined, new Headers()));

        await expectRedirectResponse(ProtectedLoader(loaderArgs(paths.resume.list)), paths.login);
    });

    it("ProtectedLoaderはcurrent user取得後にstoreへ認証状態を反映すること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(user));

        await expect(ProtectedLoader(loaderArgs(paths.resume.list))).resolves.toBeNull();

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

        await expect(ProtectedLoader(loaderArgs(paths.resume.list))).resolves.toBeNull();

        expect(useUserAuthStore.getState().user).toEqual(user);
    });

    it.each([
        ["PublicLoader", PublicLoader],
        ["ProtectedLoader", ProtectedLoader],
    ])("%sは起動のときの利用者の情報の取得を skipAuthRefresh を付けて送ること", async (_, loader) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(user));

        await loader(loaderArgs(paths.resume.list)).catch(() => undefined);

        expect(protectedFetch).toHaveBeenCalledTimes(1);
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ skipAuthRefresh: true });
    });

    it("PublicLoaderは未認証でcurrent userを取得できない場合にそのまま画面を出すこと", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(401, undefined, new Headers()));

        await expect(PublicLoader(loaderArgs(paths.login))).resolves.toBeNull();
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
    });

    describe("ログインの前に開いたユーザー設定", () => {
        const openLoggedOut = async (path: string) => {
            vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(401, undefined, new Headers()));
            await expectRedirectResponse(ProtectedLoader(loaderArgs(path)), paths.login);
            useUserAuthStore.getState().setLogin(user);
        };

        it.each([
            ["/user", "/user"],
            ["/user?tab=notice", "/user?tab=notice"],
            ["/user?tab=login&reauthentication=passkey", "/user?tab=login"],
        ])("%s を、ログインのあとに1回だけ開くこと", async (opened, returned) => {
            await openLoggedOut(opened);

            await expectRedirectResponse(ProtectedLoader(loaderArgs(paths.resume.list)), returned);
            await expect(ProtectedLoader(loaderArgs(paths.resume.list))).resolves.toBeNull();
        });

        it("ログインの続きに出るパスキー登録の案内のあとでも、開くこと", async () => {
            await openLoggedOut("/user?tab=notice");

            await expect(ProtectedLoader(loaderArgs(paths.passkey.invite))).resolves.toBeNull();
            await expectRedirectResponse(ProtectedLoader(loaderArgs(paths.resume.list)), "/user?tab=notice");
        });

        it("ログインのあとにほかの画面へ移ったときは、あとから開かないこと", async () => {
            await openLoggedOut("/user?tab=notice");

            await expect(ProtectedLoader(loaderArgs("/user?tab=login"))).resolves.toBeNull();
            await expect(ProtectedLoader(loaderArgs(paths.resume.list))).resolves.toBeNull();
        });

        it("ユーザー設定でない画面を開いたときは、職務経歴書の一覧のままにすること", async () => {
            await openLoggedOut(paths.backup);

            await expect(ProtectedLoader(loaderArgs(paths.resume.list))).resolves.toBeNull();
        });
    });

    describe("Google か GitHub での本人確認が期限切れになり、ログインの画面に戻されたとき", () => {
        const FAILED_LOGIN = `${paths.login}?error=oauth_failed`;

        it.each([
            ["login", "/user?tab=login&reauthentication=failed"],
            [null, "/user?reauthentication=failed"],
        ])("ログインが続いていれば、始めた種類(%s)のユーザー設定へ1回だけ移ること", async (tab, expected) => {
            saveReauthenticationTab(tab);
            useUserAuthStore.getState().setLogin(user);

            await expectRedirectResponse(PublicLoader(loaderArgs(FAILED_LOGIN)), expected);
            await expectRedirectResponse(PublicLoader(loaderArgs(FAILED_LOGIN)), paths.resume.list);
        });

        it("ログインが切れていれば、ログインのあとに、始めた種類のユーザー設定を開くこと", async () => {
            saveReauthenticationTab("login");
            vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(401, undefined, new Headers()));

            await expect(PublicLoader(loaderArgs(FAILED_LOGIN))).resolves.toBeNull();
            useUserAuthStore.getState().setLogin(user);
            await expectRedirectResponse(ProtectedLoader(loaderArgs(paths.resume.list)), "/user?tab=login");
        });

        it.each([
            ["失敗の印が無いログインの画面", () => PublicLoader(loaderArgs(paths.login))],
            ["ログインのほかの画面", () => PublicLoader(loaderArgs("/register?error=oauth_failed"))],
        ])("%sからは、ユーザー設定へ移らないこと", async (_, load) => {
            saveReauthenticationTab("login");
            useUserAuthStore.getState().setLogin(user);

            await expectRedirectResponse(load(), paths.resume.list);
        });

        it("本人確認から戻ってほかの画面を開いたあとの失敗では、ユーザー設定へ移らないこと", async () => {
            saveReauthenticationTab("login");
            useUserAuthStore.getState().setLogin(user);
            await ProtectedLoader(loaderArgs("/user?tab=login&reauthentication=passkey"));

            await expectRedirectResponse(PublicLoader(loaderArgs(FAILED_LOGIN)), paths.resume.list);
        });
    });
});
