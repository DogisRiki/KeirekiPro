import { fireEvent, screen, waitFor, within } from "@testing-library/react";
import { Route, Routes, useLocation } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AdminListContainer } from "@/features/admin";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import {
    authenticationCredentialJson,
    createCancelError,
    installPasskeyMock,
    passkeyRequestOptions,
    readRequests,
    removePasskeyMock,
    renderWithProviders,
    resetStoresAndMocks,
    setNarrow,
} from "@/test";

import { admin, operator, respond } from "./adminRoleTestData";

const self = admin({
    id: operator.id,
    username: "鈴木 一郎",
    email: "suzuki@example.com",
    grantedAt: "2026-08-03T01:15:00Z",
});

const LocationState = () => <output aria-label="画面の状態">{JSON.stringify(useLocation().state)}</output>;

const renderList = (route: string | { pathname: string; state: unknown } = "/admin/admins") =>
    renderWithProviders(
        <Routes>
            <Route
                path="/admin/admins"
                element={
                    <>
                        <AdminListContainer />
                        <LocationState />
                    </>
                }
            />
            <Route path="/admin/admins/new" element={<div>追加の画面</div>} />
            <Route path="/admin/role-changes" element={<div>履歴の画面</div>} />
        </Routes>,
        { route },
    );

const respondWith = (answers: Record<string, unknown>) =>
    vi.mocked(protectedFetch).mockImplementation(respond(answers) as typeof protectedFetch);

const startRevoke = async (user: ReturnType<typeof renderList>["user"]) => {
    const row = await screen.findByRole("row", { name: /高橋 次郎/ });
    await user.click(within(row).getByRole("button", { name: "権限を解除" }));
    return screen.findByRole("dialog", { name: "管理者権限の解除" });
};

describe("AdminListContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        useUserAuthStore.getState().setLogin(operator);
    });

    afterEach(() => {
        removePasskeyMock();
    });

    it("管理者ごとに名前とメールアドレスと付与の日時とパスキーの有無を出し、自分の解除は押せない", async () => {
        respondWith({
            "GET /api/admin/admins": {
                items: [self, admin({ hasPasskey: false }), admin({ id: "admin-3", username: "", email: "" })],
                total: 3,
            },
        });
        renderList();

        const table = await screen.findByRole("table", { name: "管理者一覧" });
        const rows = within(table).getAllByRole("row").slice(1);
        expect(
            rows.map((row) =>
                within(row)
                    .getAllByRole("cell")
                    .slice(0, 4)
                    .map((cell) => cell.textContent),
            ),
        ).toEqual([
            ["鈴木 一郎自分", "suzuki@example.com", "2026/08/03 10:15", "登録済み"],
            ["高橋 次郎", "takahashi@example.com", "2026/10/21 18:40", "未登録"],
            ["-", "-", "2026/10/21 18:40", "登録済み"],
        ]);
        expect(rows.map((row) => within(row).getByRole<HTMLButtonElement>("button").disabled)).toEqual([
            true,
            false,
            false,
        ]);
        expect(screen.getByText("全 3 件中 1〜3 件を表示")).toBeInTheDocument();
    });

    it("狭い画面では、同じ中身を1件ずつ縦に並べる", async () => {
        setNarrow(true);
        respondWith({ "GET /api/admin/admins": { items: [self, admin({ hasPasskey: false })], total: 2 } });
        renderList();

        const items = within(await screen.findByRole("list", { name: "管理者一覧" })).getAllByRole("listitem");
        expect(items.map((item) => item.textContent)).toEqual([
            "鈴木 一郎自分suzuki@example.com権限付与日時2026/08/03 10:15パスキー登録済み権限を解除",
            "高橋 次郎takahashi@example.com権限付与日時2026/10/21 18:40パスキー未登録権限を解除",
        ]);
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });

    it("20人ずつ出し、次のページを開ける", async () => {
        respondWith({
            "GET /api/admin/admins": (url: URL) =>
                url.searchParams.get("page") === "0"
                    ? { items: [self], total: 21 }
                    : { items: [admin({ username: "21人目" })], total: 21 },
        });
        const { user } = renderList();

        await user.click(await screen.findByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("21人目")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "GET").map(({ url }) => url)).toEqual([
            "/api/admin/admins?page=0&size=20",
            "/api/admin/admins?page=1&size=20",
        ]);
    });

    it.each([
        ["管理者を追加", "追加の画面"],
        ["権限変更履歴", "履歴の画面"],
    ])("右上の %s を押すとその画面に移る", async (button, page) => {
        respondWith({ "GET /api/admin/admins": { items: [self], total: 1 } });
        const { user } = renderList();

        await user.click(await screen.findByRole("button", { name: button }));

        expect(await screen.findByText(page)).toBeInTheDocument();
    });

    it("一覧を取れないときも、右上のボタンを出す", async () => {
        respondWith({ "GET /api/admin/admins": new ApiError(500, undefined, new Headers()) });
        renderList();

        expect(await screen.findByRole("button", { name: "管理者を追加" })).toBeInTheDocument();
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });

    it("パスキーで本人確認をしてから権限を解除し、一覧を取り直して知らせる", async () => {
        installPasskeyMock();
        let revoked = false;
        respondWith({
            "GET /api/admin/admins": () =>
                revoked ? { items: [self], total: 1 } : { items: [self, admin()], total: 2 },
            "POST /api/admin/admins/admin-2/revoke/options": passkeyRequestOptions,
            "POST /api/admin/admins/admin-2/revoke": () => {
                revoked = true;
                return { mailSent: true };
            },
        });
        const { user } = renderList();

        const dialog = await startRevoke(user);
        expect(
            within(dialog).getByText("高橋 次郎（takahashi@example.com）の管理者権限を解除します。"),
        ).toBeInTheDocument();
        expect(within(dialog).queryByRole("textbox")).not.toBeInTheDocument();
        expect(readRequests(protectedFetch, "POST")).toEqual([]);
        await user.click(within(dialog).getByRole("button", { name: "パスキーで確認" }));

        await waitFor(() => expect(screen.queryByText("高橋 次郎")).not.toBeInTheDocument());
        expect(readRequests(protectedFetch, "POST").map(({ url, body }) => [url, body])).toEqual([
            ["/api/admin/admins/admin-2/revoke/options", undefined],
            ["/api/admin/admins/admin-2/revoke", authenticationCredentialJson],
        ]);
        expect(useNotificationStore.getState()).toMatchObject({
            message: "管理者権限を解除しました。",
            type: "success",
        });
        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
    });

    it("解除のメールを送れなかったときは、OK を押すまで知らせを出す", async () => {
        installPasskeyMock();
        respondWith({
            "GET /api/admin/admins": { items: [self, admin()], total: 2 },
            "POST /api/admin/admins/admin-2/revoke/options": passkeyRequestOptions,
            "POST /api/admin/admins/admin-2/revoke": { mailSent: false },
        });
        const { user } = renderList();

        await user.click(within(await startRevoke(user)).getByRole("button", { name: "パスキーで確認" }));

        const failure = await screen.findByRole("dialog", { name: "通知メールの送信エラー" });
        expect(
            within(failure).getByText("管理者権限を解除しましたが、通知メールを送信できませんでした。"),
        ).toBeInTheDocument();
        expect(useNotificationStore.getState().message).toBeNull();
        await user.click(within(failure).getByRole("button", { name: "OK" }));
        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
    });

    it("付与のメールを送れずに移ってきたときは知らせを出し、OK を押したあとは開き直しても出さない", async () => {
        respondWith({ "GET /api/admin/admins": { items: [self], total: 1 } });
        const { user } = renderList({ pathname: "/admin/admins", state: { grantMailFailed: true } });

        const failure = await screen.findByRole("dialog", { name: "通知メールの送信エラー" });
        expect(
            within(failure).getByText("管理者権限を付与しましたが、通知メールを送信できませんでした。"),
        ).toBeInTheDocument();
        await user.click(within(failure).getByRole("button", { name: "OK" }));

        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(screen.getByRole("status", { name: "画面の状態" })).toHaveTextContent("null");
    });

    it("本人確認を取り消すと、解除の要求を送らずに一覧に戻り、確認できなかったことを出す", async () => {
        installPasskeyMock().get.mockRejectedValue(createCancelError());
        respondWith({
            "GET /api/admin/admins": { items: [self, admin()], total: 2 },
            "POST /api/admin/admins/admin-2/revoke/options": passkeyRequestOptions,
        });
        const { user } = renderList();

        await user.click(within(await startRevoke(user)).getByRole("button", { name: "パスキーで確認" }));

        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(useErrorMessageStore.getState().message).toBe("本人確認ができませんでした。もう一度お試しください。");
        expect(readRequests(protectedFetch, "POST")).toHaveLength(1);
    });

    it("backend が断ったときは、確認の画面を閉じ、一覧を取り直す", async () => {
        installPasskeyMock();
        respondWith({
            "GET /api/admin/admins": { items: [self, admin()], total: 2 },
            "POST /api/admin/admins/admin-2/revoke/options": new ApiError(400, { message: "断った" }, new Headers()),
        });
        const { user } = renderList();

        await user.click(within(await startRevoke(user)).getByRole("button", { name: "パスキーで確認" }));

        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        await waitFor(() => expect(readRequests(protectedFetch, "GET")).toHaveLength(2));
        expect(useNotificationStore.getState().message).toBeNull();
    });

    it("本人確認のあいだは閉じられず、二重に押せない", async () => {
        installPasskeyMock().get.mockReturnValue(new Promise(() => {}));
        respondWith({
            "GET /api/admin/admins": { items: [self, admin()], total: 2 },
            "POST /api/admin/admins/admin-2/revoke/options": passkeyRequestOptions,
        });
        const { user } = renderList();
        const dialog = await startRevoke(user);

        await user.click(within(dialog).getByRole("button", { name: "パスキーで確認" }));
        await waitFor(() => expect(within(dialog).getByRole("button", { name: "パスキーで確認" })).toBeDisabled());
        expect(within(dialog).getByRole("button", { name: "キャンセル" })).toBeDisabled();
        // 押せなくなったボタンからはフォーカスが外れ、user.keyboard の Escape がダイアログに届かない
        fireEvent.keyDown(dialog, { key: "Escape" });

        expect(dialog).toBeInTheDocument();
        expect(readRequests(protectedFetch, "POST")).toHaveLength(1);
    });

    it("確認の画面でキャンセルを押すと、何も送らずに閉じる", async () => {
        respondWith({ "GET /api/admin/admins": { items: [self, admin()], total: 2 } });
        const { user } = renderList();

        await user.click(within(await startRevoke(user)).getByRole("button", { name: "キャンセル" }));

        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(readRequests(protectedFetch, "POST")).toEqual([]);
    });
});
