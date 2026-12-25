import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, screen, within } from "@testing-library/react";
import { Route, Routes, useLocation } from "react-router";

import { ProtectedLayout } from "@/components/layouts";
import { protectedFetch } from "@/lib/apiClient";
import { useLocationBarStore, usePageNameStore, useUserAuthStore } from "@/stores";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const loginUser: User = {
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
};

describe("ProtectedLayout", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("ヘッダーに NoticeBell を出す", async () => {
        useUserAuthStore.getState().setLogin(loginUser);
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse({ count: 5 }));

        renderWithProviders(
            <Routes>
                <Route path="/" element={<ProtectedLayout />}>
                    <Route index element={<div>protected page</div>} />
                </Route>
            </Routes>,
        );

        const banner = screen.getByRole("banner");
        const bell = await within(banner).findByRole("button", { name: "お知らせ(未読 5 件)" });
        expect(readRequest(protectedFetch).url).toBe("/api/notices/unread-count");

        // タイトルとユーザーメニューの間に置き、テーマの切り替えのスイッチはヘッダーに出さない
        const title = within(banner).getByText("KeirekiPro");
        const userMenu = within(banner).getByText("test-user");
        expect(title.compareDocumentPosition(bell) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(bell.compareDocumentPosition(userMenu) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
        expect(within(banner).queryByRole("switch")).not.toBeInTheDocument();
    });

    describe("いまの場所の行", () => {
        const PathView = () => <div data-testid="path">{useLocation().pathname}</div>;

        const openAt = (route: string, roles: User["roles"] = ["USER", "ADMIN"]) => {
            useUserAuthStore.getState().setLogin({ ...loginUser, roles });
            vi.mocked(protectedFetch).mockResolvedValue(createApiResponse({ count: 0 }));
            return renderWithProviders(
                <Routes>
                    <Route element={<ProtectedLayout />}>
                        <Route path="*" element={<PathView />} />
                    </Route>
                </Routes>,
                { route },
            );
        };

        const bar = () => screen.getByRole("navigation", { name: "現在地" });
        const queryBar = () => screen.queryByRole("navigation", { name: "現在地" });
        const contentMargin = () =>
            getComputedStyle(screen.getByTestId("path").closest(".MuiContainer-root") as HTMLElement).marginTop;

        const R = ["職務経歴書一覧", "/resume/list"];
        const A = ["管理トップ", "/admin"];
        const settings = ["ユーザー設定", "/user"];
        const history = ["メール・お知らせ配信履歴", "/admin/announcements"];
        const compose = ["新規配信", "/admin/announcements/new"];
        const templates = ["メール・お知らせテンプレート", "/admin/templates"];
        const admins = ["管理者一覧", "/admin/admins"];

        it.each([
            ["/resume/new", [R], "新規作成"],
            ["/resume/resume-1", [R], "職務経歴書"],
            ["/backup", [R], "バックアップ"],
            ["/contact", [R], "お問い合わせ"],
            ["/notices", [R], "お知らせ"],
            ["/notices/1", [R, ["お知らせ", "/notices"]], "詳細"],
            ["/user", [R], "ユーザー設定"],
            ["/password/change", [R, settings], "パスワード変更"],
            ["/email/set", [R, settings], "メールアドレスの設定"],
            ["/admin/announcements", [A], "メール・お知らせ配信履歴"],
            ["/admin/announcements/1", [A, history], "配信詳細"],
            ["/admin/announcements/new", [A], "新規配信"],
            ["/admin/announcements/confirm", [A, compose], "配信内容の確認"],
            ["/admin/templates", [A], "メール・お知らせテンプレート"],
            ["/admin/templates/new", [A, templates], "新規作成"],
            ["/admin/templates/1", [A, templates], "編集"],
            ["/admin/admins", [A], "管理者一覧"],
            ["/admin/admins/new", [A, admins], "管理者を追加"],
            ["/admin/role-changes", [A], "権限変更履歴"],
        ])("%s では、上の画面の名前をリンクにし、いまの画面の名前を押せない文字で出す", (route, links, current) => {
            openAt(route);

            const shown = within(bar())
                .getAllByRole("link")
                .map((link) => [link.textContent, link.getAttribute("href")]);
            expect(shown).toEqual(links);
            expect(within(bar()).getByText(current)).toHaveAttribute("aria-current", "page");
        });

        it("先頭の名前と途中の名前を押すと、その画面に移る", async () => {
            const { user } = openAt("/admin/admins/new");

            await user.click(within(bar()).getByRole("link", { name: "管理者一覧" }));
            expect(screen.getByTestId("path")).toHaveTextContent("/admin/admins");

            await user.click(within(bar()).getByRole("link", { name: "管理トップ" }));
            expect(screen.getByTestId("path")).toHaveTextContent(/^\/admin$/);
        });

        it.each(["/resume/list", "/admin"])("%s では、隠していてもいなくても何も出さない", (route) => {
            openAt(route);
            expect(queryBar()).not.toBeInTheDocument();
            expect(contentMargin()).toBe("96px");

            act(() => useLocationBarStore.getState().setHidden(true));
            expect(screen.queryByRole("button", { name: "現在地を表示" })).not.toBeInTheDocument();
        });

        it("隠すと、ほかの画面に移っても隠れたままで、現在地を表示を押すと戻る", async () => {
            const { user } = openAt("/user");
            expect(contentMargin()).toBe("136px");

            await user.click(within(bar()).getByRole("button", { name: "隠す" }));
            expect(queryBar()).not.toBeInTheDocument();
            expect(contentMargin()).toBe("112px");

            await user.click(screen.getByText("KeirekiPro"));
            expect(screen.getByTestId("path")).toHaveTextContent("/resume/list");
            expect(screen.queryByRole("button", { name: "現在地を表示" })).not.toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "お知らせ" }));
            expect(screen.getByTestId("path")).toHaveTextContent("/notices");
            expect(queryBar()).not.toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "現在地を表示" }));
            expect(bar()).toBeInTheDocument();
            expect(screen.queryByRole("button", { name: "現在地を表示" })).not.toBeInTheDocument();
        });

        it("職務経歴書の編集画面では、画面が渡した名前を出し、ほかの画面では出さない", async () => {
            const { user } = openAt("/resume/resume-1");
            act(() => usePageNameStore.getState().setPageName("株式会社A 応募用"));
            expect(within(bar()).getByText("株式会社A 応募用")).toHaveAttribute("aria-current", "page");
            expect(within(bar()).queryByText("職務経歴書")).not.toBeInTheDocument();

            act(() => usePageNameStore.getState().setPageName(""));
            expect(within(bar()).getByText("職務経歴書")).toBeInTheDocument();

            act(() => usePageNameStore.getState().setPageName("株式会社A 応募用"));
            await user.click(within(bar()).getByRole("link", { name: "職務経歴書一覧" }));
            expect(screen.queryByText("株式会社A 応募用")).not.toBeInTheDocument();
        });

        it("新規作成の画面では、渡された名前が残っていても使わない", () => {
            usePageNameStore.getState().setPageName("株式会社A 応募用");
            openAt("/resume/new");
            expect(within(bar()).getByText("新規作成")).toBeInTheDocument();
        });

        it.each(["/admin", "/admin/admins"])(
            "管理者でない人が %s を開いたときは、職務経歴書一覧へのリンクだけを出し、管理の画面の名前を出さない",
            (route) => {
                openAt(route, ["USER"]);
                expect(within(bar()).getAllByRole("link")).toHaveLength(1);
                expect(within(bar()).getByRole("link", { name: "職務経歴書一覧" })).toBeInTheDocument();
                expect(within(bar()).getByText("ページが見つかりません")).toBeInTheDocument();
            },
        );

        it("ログインが終わると出さない", () => {
            openAt("/admin/admins");
            act(() => useUserAuthStore.getState().setLogout());
            expect(queryBar()).not.toBeInTheDocument();
        });
    });
});
