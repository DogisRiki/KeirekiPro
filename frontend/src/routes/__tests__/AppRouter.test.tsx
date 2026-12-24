import { ThemeProvider } from "@mui/material";
import { act, render, screen, within } from "@testing-library/react";
import { Suspense } from "react";
import { createMemoryRouter, redirect } from "react-router";
import { RouterProvider } from "react-router/dom";
import { vi } from "vitest";

import type * as ErrorsModule from "@/components/errors";
import { paths } from "@/config/paths";
import { lightTheme } from "@/config/theme";
import { stubState } from "@/routes/__tests__/routeStubs";
import { ProtectedLoader, PublicLoader } from "@/routes/AppLoader";
import { AppRouter, routes } from "@/routes/AppRouter";
import { useUserAuthStore } from "@/stores";
import { resetStoresAndMocks } from "@/test";

vi.mock("@/routes/AppLoader", () => ({
    ProtectedLoader: vi.fn(),
    PublicLoader: vi.fn(),
}));

vi.mock("@/components/layouts", async () => {
    const { createStubLayout } = await import("@/routes/__tests__/routeStubs");
    return { ProtectedLayout: createStubLayout("protected"), PublicLayout: createStubLayout("public") };
});

vi.mock("@/components/errors", async (importOriginal) => {
    const { createStubPage } = await import("@/routes/__tests__/routeStubs");
    return {
        ...(await importOriginal<typeof ErrorsModule>()),
        NotFound: createStubPage("NotFound"),
        ServerError: createStubPage("ServerError"),
    };
});

// 役割の取り直しは AdminGuard のテストで確かめる
vi.mock("@/hooks/useRefreshRoles", () => ({ useRefreshRoles: vi.fn() }));

vi.mock("@/pages/AdminHome", async () => ({
    AdminHome: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminHome"),
}));
vi.mock("@/pages/AdminAnnouncementConfirm", async () => ({
    AdminAnnouncementConfirm: (await import("@/routes/__tests__/routeStubs")).createStubPage(
        "AdminAnnouncementConfirm",
    ),
}));
vi.mock("@/pages/AdminAnnouncementDetail", async () => ({
    AdminAnnouncementDetail: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminAnnouncementDetail"),
}));
vi.mock("@/pages/AdminTemplateList", async () => ({
    AdminTemplateList: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminTemplateList"),
}));
vi.mock("@/pages/AdminTemplateEdit", async () => {
    const { useParams } = await import("react-router");
    const StubPage = (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminTemplateEdit");
    // 新しく作る経路と直す経路を見分けるため、経路の ID も出す
    return {
        AdminTemplateEdit: () => (
            <>
                <StubPage />
                <div>template-id:{useParams().id ?? "(なし)"}</div>
            </>
        ),
    };
});
vi.mock("@/pages/AdminAnnouncementList", async () => ({
    AdminAnnouncementList: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminAnnouncementList"),
}));
vi.mock("@/pages/AdminAnnouncementNew", async () => ({
    AdminAnnouncementNew: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminAnnouncementNew"),
}));
vi.mock("@/pages/AdminList", async () => ({
    AdminList: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminList"),
}));
vi.mock("@/pages/AdminNew", async () => ({
    AdminNew: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminNew"),
}));
vi.mock("@/pages/AdminRoleChangeList", async () => ({
    AdminRoleChangeList: (await import("@/routes/__tests__/routeStubs")).createStubPage("AdminRoleChangeList"),
}));
vi.mock("@/pages/Backup", async () => ({
    Backup: (await import("@/routes/__tests__/routeStubs")).createStubPage("Backup"),
}));
vi.mock("@/pages/ChangePassword", async () => ({
    ChangePassword: (await import("@/routes/__tests__/routeStubs")).createStubPage("ChangePassword"),
}));
vi.mock("@/pages/Contact", async () => ({
    Contact: (await import("@/routes/__tests__/routeStubs")).createStubPage("Contact"),
}));
vi.mock("@/pages/LandingPage", async () => ({
    LandingPage: (await import("@/routes/__tests__/routeStubs")).createStubPage("LandingPage"),
}));
vi.mock("@/pages/Login", async () => ({
    Login: (await import("@/routes/__tests__/routeStubs")).createStubPage("Login"),
}));
vi.mock("@/pages/Maintenance", async () => ({
    Maintenance: (await import("@/routes/__tests__/routeStubs")).createStubPage("Maintenance"),
}));
vi.mock("@/pages/NoticeDetail", async () => ({
    NoticeDetail: (await import("@/routes/__tests__/routeStubs")).createStubPage("NoticeDetail"),
}));
vi.mock("@/pages/NoticeList", async () => ({
    NoticeList: (await import("@/routes/__tests__/routeStubs")).createStubPage("NoticeList"),
}));
vi.mock("@/pages/PasskeyInvite", async () => ({
    PasskeyInvite: (await import("@/routes/__tests__/routeStubs")).createStubPage("PasskeyInvite"),
}));
vi.mock("@/pages/PasskeyRegister", async () => ({
    PasskeyRegister: (await import("@/routes/__tests__/routeStubs")).createStubPage("PasskeyRegister"),
}));
vi.mock("@/pages/PasskeyReset", async () => ({
    PasskeyReset: (await import("@/routes/__tests__/routeStubs")).createStubPage("PasskeyReset"),
}));
vi.mock("@/pages/Privacy", async () => ({
    Privacy: (await import("@/routes/__tests__/routeStubs")).createStubPage("Privacy"),
}));
vi.mock("@/pages/Register", async () => ({
    Register: (await import("@/routes/__tests__/routeStubs")).createStubPage("Register"),
}));
vi.mock("@/pages/RequestPasskeyReset", async () => ({
    RequestPasskeyReset: (await import("@/routes/__tests__/routeStubs")).createStubPage("RequestPasskeyReset"),
}));
vi.mock("@/pages/RequestPasswordReset", async () => ({
    RequestPasswordReset: (await import("@/routes/__tests__/routeStubs")).createStubPage("RequestPasswordReset"),
}));
vi.mock("@/pages/ResetPassword", async () => ({
    ResetPassword: (await import("@/routes/__tests__/routeStubs")).createStubPage("ResetPassword"),
}));
vi.mock("@/pages/Resume", async () => ({
    Resume: (await import("@/routes/__tests__/routeStubs")).createStubPage("Resume"),
}));
vi.mock("@/pages/ResumeList", async () => ({
    ResumeList: (await import("@/routes/__tests__/routeStubs")).createStubPage("ResumeList"),
}));
vi.mock("@/pages/ResumeNew", async () => ({
    ResumeNew: (await import("@/routes/__tests__/routeStubs")).createStubPage("ResumeNew"),
}));
vi.mock("@/pages/SetEmail", async () => ({
    SetEmail: (await import("@/routes/__tests__/routeStubs")).createStubPage("SetEmail"),
}));
vi.mock("@/pages/SettingUser", async () => ({
    SettingUser: (await import("@/routes/__tests__/routeStubs")).createStubPage("SettingUser"),
}));
vi.mock("@/pages/Terms", async () => ({
    Terms: (await import("@/routes/__tests__/routeStubs")).createStubPage("Terms"),
}));
vi.mock("@/pages/TwoFactor", async () => ({
    TwoFactor: (await import("@/routes/__tests__/routeStubs")).createStubPage("TwoFactor"),
}));
vi.mock("@/pages/VerifyEmail", async () => ({
    VerifyEmail: (await import("@/routes/__tests__/routeStubs")).createStubPage("VerifyEmail"),
}));

const renderAt = (path: string) => {
    const router = createMemoryRouter(routes, { initialEntries: [path] });
    return render(
        <ThemeProvider theme={lightTheme}>
            <Suspense fallback={<div>loading</div>}>
                <RouterProvider router={router} />
            </Suspense>
        </ThemeProvider>,
    );
};

const protectedPages = [
    ["/resume/list", "ResumeList"],
    ["/resume/new", "ResumeNew"],
    ["/resume/resume-1", "Resume"],
    ["/backup", "Backup"],
    ["/user", "SettingUser"],
    ["/password/change", "ChangePassword"],
    ["/email/set", "SetEmail"],
    ["/contact", "Contact"],
    ["/notices", "NoticeList"],
    ["/notices/notice-1", "NoticeDetail"],
] as const;

const publicPages = [
    ["/login", "Login"],
    ["/two-factor", "TwoFactor"],
    ["/register", "Register"],
    ["/password/reset", "RequestPasswordReset"],
    ["/password/reset/reset-token", "ResetPassword"],
    ["/passkey/reset", "RequestPasskeyReset"],
    ["/passkey/reset/enrollment-token", "PasskeyReset"],
    ["/passkey/register", "PasskeyRegister"],
] as const;

const openPages = [
    ["/terms", "Terms"],
    ["/privacy", "Privacy"],
    ["/500", "ServerError"],
    ["/maintenance", "Maintenance"],
    ["/email/verify", "VerifyEmail"],
] as const;

describe("routes", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        stubState.throwInPage = false;
        vi.mocked(ProtectedLoader).mockResolvedValue(null);
        vi.mocked(PublicLoader).mockResolvedValue(null);
    });

    it.each(protectedPages)("%sは、ログインが必要な判定の下で%sを表示すること", async (path, page) => {
        renderAt(path);

        const layout = await screen.findByTestId("layout:protected");
        expect(within(layout).getByText(`page:${page}`)).toBeInTheDocument();
        expect(ProtectedLoader).toHaveBeenCalledTimes(1);
        expect(PublicLoader).not.toHaveBeenCalled();
    });

    it.each(publicPages)("%sは、ログイン済みなら入れない判定の下で%sを表示すること", async (path, page) => {
        renderAt(path);

        const layout = await screen.findByTestId("layout:public");
        expect(within(layout).getByText(`page:${page}`)).toBeInTheDocument();
        expect(PublicLoader).toHaveBeenCalledTimes(1);
        expect(ProtectedLoader).not.toHaveBeenCalled();
    });

    it("/passkey/inviteは、ログインが必要な判定の下で、ログイン前の見た目で表示すること", async () => {
        renderAt("/passkey/invite");

        const layout = await screen.findByTestId("layout:public");
        expect(within(layout).getByText("page:PasskeyInvite")).toBeInTheDocument();
        expect(ProtectedLoader).toHaveBeenCalledTimes(1);
        expect(PublicLoader).not.toHaveBeenCalled();
    });

    it("トップ画面は、ログイン済みなら入れない判定の下で、レイアウトを使わずに表示すること", async () => {
        renderAt("/");

        expect(await screen.findByText("page:LandingPage")).toBeInTheDocument();
        expect(screen.queryByTestId("layout:public")).not.toBeInTheDocument();
        expect(PublicLoader).toHaveBeenCalledTimes(1);
        expect(ProtectedLoader).not.toHaveBeenCalled();
    });

    it.each(openPages)("%sは、ログインの有無に関係なく%sを表示すること", async (path, page) => {
        renderAt(path);

        expect(await screen.findByText(`page:${page}`)).toBeInTheDocument();
        expect(screen.queryByTestId("layout:public")).not.toBeInTheDocument();
        expect(screen.queryByTestId("layout:protected")).not.toBeInTheDocument();
        expect(PublicLoader).not.toHaveBeenCalled();
        expect(ProtectedLoader).not.toHaveBeenCalled();
    });

    it("/email/verify はログインしていなくても確認のリンクの画面を出す", async () => {
        vi.mocked(ProtectedLoader).mockRejectedValue(new Error("unauthorized"));

        renderAt("/email/verify");

        expect(await screen.findByText("page:VerifyEmail")).toBeInTheDocument();
        expect(screen.queryByTestId("layout:public")).not.toBeInTheDocument();
        expect(screen.queryByTestId("layout:protected")).not.toBeInTheDocument();
        expect(ProtectedLoader).not.toHaveBeenCalled();
        expect(PublicLoader).not.toHaveBeenCalled();
    });

    it.each(["/no-such-page", "/resume", "/resume/resume-1/extra"])(
        "定義の無いURL(%s)では、見つからない画面を表示すること",
        async (path) => {
            renderAt(path);

            expect(await screen.findByText("page:NotFound")).toBeInTheDocument();
            expect(PublicLoader).not.toHaveBeenCalled();
            expect(ProtectedLoader).not.toHaveBeenCalled();
        },
    );

    it("ログインしていない人が /admin を開くとログインの画面に移る", async () => {
        vi.mocked(ProtectedLoader).mockImplementation(() => {
            throw redirect(paths.login);
        });

        renderAt("/admin");

        const layout = await screen.findByTestId("layout:public");
        expect(within(layout).getByText("page:Login")).toBeInTheDocument();
        expect(ProtectedLoader).toHaveBeenCalledTimes(1);
    });

    it("ADMIN の無い利用者が /admin を開くと、ログインが必要な判定の下で見つからない画面を出す", async () => {
        useUserAuthStore.getState().setLogin({
            id: "user-1",
            email: "user@example.com",
            username: "test-user",
            profileImage: null,
            twoFactorAuthEnabled: false,
            hasPassword: true,
            authProviders: [],
            roles: ["USER"],
            emailVerified: true,
            pendingEmail: null,
            adminMailOptIn: true,
            passkeys: [],
        });

        renderAt("/admin");

        const layout = await screen.findByTestId("layout:protected");
        expect(within(layout).getByText("page:NotFound")).toBeInTheDocument();
        expect(ProtectedLoader).toHaveBeenCalledTimes(1);
    });

    it.each([
        ["/admin", ["ADMIN", "USER"], "AdminHome"],
        ["/admin", ["USER"], "NotFound"],
        ["/admin/announcements", ["ADMIN", "USER"], "AdminAnnouncementList"],
        ["/admin/announcements", ["USER"], "NotFound"],
        ["/admin/announcements/ann-1", ["ADMIN", "USER"], "AdminAnnouncementDetail"],
        ["/admin/announcements/ann-1", ["USER"], "NotFound"],
        ["/admin/announcements/new", ["ADMIN", "USER"], "AdminAnnouncementNew"],
        ["/admin/announcements/new", ["USER"], "NotFound"],
        ["/admin/announcements/confirm", ["ADMIN", "USER"], "AdminAnnouncementConfirm"],
        ["/admin/announcements/confirm", ["USER"], "NotFound"],
        ["/admin/templates", ["ADMIN", "USER"], "AdminTemplateList"],
        ["/admin/templates", ["USER"], "NotFound"],
        ["/admin/templates/new", ["ADMIN", "USER"], "AdminTemplateEdit"],
        ["/admin/templates/new", ["USER"], "NotFound"],
        ["/admin/templates/tpl-1", ["ADMIN", "USER"], "AdminTemplateEdit"],
        ["/admin/templates/tpl-1", ["USER"], "NotFound"],
        ["/admin/admins", ["ADMIN", "USER"], "AdminList"],
        ["/admin/admins", ["USER"], "NotFound"],
        ["/admin/admins/new", ["ADMIN", "USER"], "AdminNew"],
        ["/admin/admins/new", ["USER"], "NotFound"],
        ["/admin/role-changes", ["ADMIN", "USER"], "AdminRoleChangeList"],
        ["/admin/role-changes", ["USER"], "NotFound"],
    ] as const)("%s を役割 %j の利用者が開くと %s を出す", async (path, roles, page) => {
        useUserAuthStore.getState().setLogin({
            id: "user-1",
            email: "user@example.com",
            username: "test-user",
            profileImage: null,
            twoFactorAuthEnabled: false,
            hasPassword: true,
            authProviders: [],
            roles: [...roles],
            emailVerified: true,
            pendingEmail: null,
            adminMailOptIn: true,
            passkeys: [],
        });

        renderAt(path);

        const layout = await screen.findByTestId("layout:protected");
        expect(await within(layout).findByText(`page:${page}`)).toBeInTheDocument();
        expect(ProtectedLoader).toHaveBeenCalledTimes(1);
    });

    it.each([
        ["/admin/templates/new", "(なし)"],
        ["/admin/templates/tpl-1", "tpl-1"],
    ] as const)("%s はテンプレートの ID を %s として編集の画面に渡す", async (path, templateId) => {
        useUserAuthStore.getState().setLogin({
            id: "user-1",
            email: "user@example.com",
            username: "test-user",
            profileImage: null,
            twoFactorAuthEnabled: false,
            hasPassword: true,
            authProviders: [],
            roles: ["ADMIN", "USER"],
            emailVerified: true,
            pendingEmail: null,
            adminMailOptIn: true,
            passkeys: [],
        });

        renderAt(path);

        const layout = await screen.findByTestId("layout:protected");
        expect(await within(layout).findByText("page:AdminTemplateEdit")).toBeInTheDocument();
        expect(within(layout).getByText(`template-id:${templateId}`)).toBeInTheDocument();
    });

    it("ログインが必要な判定で弾かれたときは、画面を表示しないこと", async () => {
        vi.mocked(ProtectedLoader).mockRejectedValue(new Error("unauthorized"));

        renderAt("/resume/list");

        expect(await screen.findByRole("alert")).toHaveTextContent("Ooops, something went wrong :(");
        expect(screen.queryByText("page:ResumeList")).not.toBeInTheDocument();
    });

    it.each([
        ...protectedPages,
        ...publicPages,
        ...openPages,
        ["/", "LandingPage"] as const,
        ["/no-such-page", "NotFound"] as const,
    ])("%sの描画に失敗したときは、エラー画面を表示すること", async (path) => {
        vi.spyOn(console, "error").mockImplementation(() => {});
        stubState.throwInPage = true;

        renderAt(path);

        expect(await screen.findByRole("alert")).toHaveTextContent("Ooops, something went wrong :(");
    });
});

describe("AppRouter", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        stubState.throwInPage = false;
        vi.mocked(ProtectedLoader).mockResolvedValue(null);
        vi.mocked(PublicLoader).mockResolvedValue(null);
    });

    it("ブラウザのURLに合わせて画面を表示すること", async () => {
        render(
            <ThemeProvider theme={lightTheme}>
                <AppRouter />
            </ThemeProvider>,
        );

        act(() => {
            window.history.pushState({}, "", "/terms");
            window.dispatchEvent(new PopStateEvent("popstate"));
        });

        expect(await screen.findByText("page:Terms")).toBeInTheDocument();
    });
});
