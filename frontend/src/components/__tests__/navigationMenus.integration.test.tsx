import { screen } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// ログアウトの要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { MainMenu, UserMenu } from "@/components/ui";
import { paths } from "@/config/paths";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useLeaveGuardStore, useThemeStore, useUserAuthStore } from "@/stores";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";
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

describe("navigation menus", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useLeaveGuardStore.setState({ confirmLeave: null });
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(undefined, 204));
    });

    it("MainMenuはmenu表示後のclickで対象画面へ遷移すること", async () => {
        const { user } = renderWithProviders(
            <>
                <MainMenu />
                <Routes>
                    <Route path="/" element={<div>top</div>} />
                    <Route path={paths.backup} element={<div>backup destination</div>} />
                </Routes>
            </>,
        );

        await user.click(screen.getByRole("button", { name: "menu" }));
        await user.click(screen.getByRole("menuitem", { name: /バックアップ/ }));

        expect(screen.getByText("backup destination")).toBeInTheDocument();
    });

    it("UserMenuは設定遷移とログアウトを処理すること", async () => {
        useUserAuthStore.getState().setLogin(user);

        const { user: uiUser } = renderWithProviders(
            <>
                <UserMenu />
                <Routes>
                    <Route path="/" element={<div>top</div>} />
                    <Route path={paths.user} element={<div>user destination</div>} />
                    <Route path={paths.login} element={<div>login destination</div>} />
                </Routes>
            </>,
        );

        await uiUser.click(screen.getByText("test-user"));
        await uiUser.click(screen.getByRole("menuitem", { name: /ユーザー設定/ }));
        expect(screen.getByText("user destination")).toBeInTheDocument();

        await uiUser.click(screen.getByText("test-user"));
        await uiUser.click(screen.getByRole("menuitem", { name: /ログアウト/ }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/auth/logout",
            method: "POST",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
    });

    it.each([
        [true, 1],
        [false, 0],
    ])("UserMenuはパスワードを持つか(%s)に合わせて、パスワード変更の項目を%d個出すこと", async (hasPassword, count) => {
        useUserAuthStore.getState().setLogin({ ...user, hasPassword });

        const { user: uiUser } = renderWithProviders(<UserMenu />);
        await uiUser.click(screen.getByText("test-user"));

        expect(screen.getByRole("menuitem", { name: /ユーザー設定/ })).toBeInTheDocument();
        expect(screen.queryAllByRole("menuitem", { name: /パスワード/ })).toHaveLength(count);
    });

    it("UserMenuはダークモードの項目でテーマを切り替え、メニューを開いたままにすること", async () => {
        useUserAuthStore.getState().setLogin(user);

        const { user: uiUser } = renderWithProviders(<UserMenu />);

        await uiUser.click(screen.getByText("test-user"));
        const darkMode = screen.getByRole("menuitemcheckbox", { name: /ダークモード/ });
        expect(darkMode).not.toBeChecked();

        await uiUser.click(darkMode);
        expect(useThemeStore.getState().mode).toBe("dark");
        expect(screen.getByRole("menuitemcheckbox", { name: /ダークモード/ })).toBeChecked();

        await uiUser.click(screen.getByRole("menuitemcheckbox", { name: /ダークモード/ }));
        expect(useThemeStore.getState().mode).toBe("light");
    });

    it("UserMenuは保存していない変更があるとき、確かめで離れないほうを選ぶとログアウトしないこと", async () => {
        useUserAuthStore.getState().setLogin(user);
        const confirmLeave = vi.fn().mockResolvedValue(false);
        useLeaveGuardStore.setState({ confirmLeave });

        const { user: uiUser } = renderWithProviders(<UserMenu />);

        await uiUser.click(screen.getByText("test-user"));
        await uiUser.click(screen.getByRole("menuitem", { name: /ログアウト/ }));

        expect(confirmLeave).toHaveBeenCalledTimes(1);
        expect(protectedFetch).not.toHaveBeenCalled();
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
    });

    it("UserMenuは保存していない変更があるとき、確かめで離れるほうを選ぶとログアウトすること", async () => {
        useUserAuthStore.getState().setLogin(user);
        const confirmLeave = vi.fn().mockResolvedValue(true);
        useLeaveGuardStore.setState({ confirmLeave });

        const { user: uiUser } = renderWithProviders(
            <>
                <UserMenu />
                <Routes>
                    <Route path="/" element={<div>top</div>} />
                    <Route path={paths.login} element={<div>login destination</div>} />
                </Routes>
            </>,
        );

        await uiUser.click(screen.getByText("test-user"));
        await uiUser.click(screen.getByRole("menuitem", { name: /ログアウト/ }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(confirmLeave).toHaveBeenCalledTimes(1);
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/auth/logout",
            method: "POST",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
    });
});
