import { screen, waitFor, within } from "@testing-library/react";
import { Route, Routes, useLocation } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AdminAddContainer } from "@/features/admin";
import { protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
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

import { candidate, respond } from "./adminRoleTestData";

const ListStub = () => <div>一覧の画面 {JSON.stringify(useLocation().state)}</div>;

const renderAdd = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/admins/new" element={<AdminAddContainer />} />
            <Route path="/admin/admins" element={<ListStub />} />
        </Routes>,
        { route: "/admin/admins/new" },
    );

type TestUser = ReturnType<typeof renderAdd>["user"];

const respondWith = (answers: Record<string, unknown>) =>
    vi.mocked(protectedFetch).mockImplementation(respond(answers) as typeof protectedFetch);

const search = (user: TestUser, text: string) =>
    user.type(screen.getByRole("textbox", { name: "ユーザー名かメールアドレス" }), text);

const openGrant = async (user: TestUser) => {
    await search(user, "山田");
    await user.click(await screen.findByRole("button", { name: "権限を付与" }));
    const dialog = await screen.findByRole("dialog", { name: "管理者権限の付与" });
    return {
        dialog,
        emailField: within(dialog).getByRole("textbox", { name: /^メールアドレス/ }),
        confirmButton: within(dialog).getByRole("button", { name: "パスキーで確認" }),
    };
};

describe("AdminAddContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    afterEach(() => {
        removePasskeyMock();
    });

    it("何も入れていないときと空白だけのときは、探さずに入力を促す", async () => {
        const { user } = renderAdd();
        expect(screen.getByText("ユーザー名かメールアドレスを入力してください")).toBeInTheDocument();

        await search(user, "   ");
        await new Promise((resolve) => setTimeout(resolve, 400));

        expect(screen.getByText("ユーザー名かメールアドレスを入力してください")).toBeInTheDocument();
        expect(protectedFetch).not.toHaveBeenCalled();
    });

    it("入力した文字で探し、名前とメールアドレスと登録日とパスキーの有無を出す", async () => {
        respondWith({
            "GET /api/admin/admin-candidates": {
                items: [
                    candidate(),
                    candidate({ id: "user-2", username: "山田 花子", email: "", hasPasskey: false }),
                    candidate({ id: "user-3", username: "山田 優", email: "yu@example.com", isAdmin: true }),
                ],
            },
        });
        const { user } = renderAdd();
        await search(user, " 山田 ");

        const table = await screen.findByRole("table", { name: "検索結果" });
        expect(
            within(table)
                .getAllByRole("row")
                .slice(1)
                .map((row) =>
                    within(row)
                        .getAllByRole("cell")
                        .map((cell) => cell.textContent),
                ),
        ).toEqual([
            ["山田 太郎", "yamada@example.com", "2026/05/12", "登録済み", "権限を付与"],
            ["山田 花子", "-", "2026/05/12", "未登録", "権限を付与"],
            ["山田 優", "yu@example.com", "2026/05/12", "登録済み", "管理者"],
        ]);
        expect(within(table).getAllByRole("button")).toHaveLength(2);
        const [{ url }] = readRequests(protectedFetch, "GET").slice(-1);
        expect(new URL(url, "http://localhost").searchParams.get("query")).toBe("山田");
        expect(screen.queryByText(/上限の50件/)).not.toBeInTheDocument();
    });

    it("狭い画面では、同じ中身を1件ずつ縦に並べる", async () => {
        setNarrow(true);
        respondWith({ "GET /api/admin/admin-candidates": { items: [candidate()] } });
        const { user } = renderAdd();
        await search(user, "山田");

        const list = await screen.findByRole("list", { name: "検索結果" });
        expect(within(list).getByRole("listitem")).toHaveTextContent(
            "山田 太郎yamada@example.com登録日2026/05/12パスキー登録済み権限を付与",
        );
    });

    it("該当する人がいないときは、いないことを出す", async () => {
        respondWith({ "GET /api/admin/admin-candidates": { items: [] } });
        const { user } = renderAdd();
        await search(user, "いない人");

        expect(await screen.findByText("該当するユーザーがいません")).toBeInTheDocument();
    });

    it("上限の50人が見つかったときは、絞り込むよう示す", async () => {
        respondWith({
            "GET /api/admin/admin-candidates": {
                items: Array.from({ length: 50 }, (_, i) => candidate({ id: `user-${i}` })),
            },
        });
        const { user } = renderAdd();
        await search(user, "a");

        expect(await screen.findByText("上限の50件を表示しています。条件を絞り込んでください。")).toBeInTheDocument();
    });

    it.each([
        ["パスキーを登録していない", { hasPasskey: false }, "管理者権限の付与には、パスキーの登録が必要です。"],
        [
            "確認済みのメールアドレスが無い",
            { hasVerifiedEmail: false },
            "管理者権限の付与には、確認済みのメールアドレスが必要です。",
        ],
    ])("%s人を選ぶと、理由を示して断る", async (_, overrides, reason) => {
        respondWith({ "GET /api/admin/admin-candidates": { items: [candidate(overrides)] } });
        const { user } = renderAdd();
        await search(user, "山田");
        await user.click(await screen.findByRole("button", { name: "権限を付与" }));

        const dialog = await screen.findByRole("dialog", { name: "管理者権限を付与できません" });
        expect(within(dialog).getByText(reason)).toBeInTheDocument();
        await user.click(within(dialog).getByRole("button", { name: "OK" }));

        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(readRequests(protectedFetch, "POST")).toEqual([]);
    });

    it("入力したメールアドレスが相手のものと一致するまで、パスキーでの本人確認に進めない", async () => {
        respondWith({ "GET /api/admin/admin-candidates": { items: [candidate()] } });
        const { user } = renderAdd();
        const { dialog, emailField, confirmButton } = await openGrant(user);

        expect(dialog).toHaveTextContent("山田 太郎（yamada@example.com）に管理者権限を付与します。");
        expect(confirmButton).toBeDisabled();
        expect(within(dialog).queryByText("メールアドレスが一致しません")).not.toBeInTheDocument();

        await user.type(emailField, "ken.yamada@example.com{Enter}");
        expect(within(dialog).getByText("メールアドレスが一致しません")).toBeInTheDocument();
        expect(confirmButton).toBeDisabled();
        expect(readRequests(protectedFetch, "POST")).toEqual([]);

        await user.clear(emailField);
        await user.click(emailField);
        await user.paste(" yamada@example.com ");
        expect(within(dialog).queryByText("メールアドレスが一致しません")).not.toBeInTheDocument();
        expect(confirmButton).toBeEnabled();
    });

    it.each([
        ["送れたとき", true, "管理者権限を付与しました。", "null"],
        ["送れなかったとき", false, null, '{"grantMailFailed":true}'],
    ])("付与すると管理者の一覧に移り、メールを%sの知らせを出す", async (_, mailSent, notification, state) => {
        installPasskeyMock();
        respondWith({
            "GET /api/admin/admin-candidates": { items: [candidate()] },
            "POST /api/admin/admins/user-1/grant/options": passkeyRequestOptions,
            "POST /api/admin/admins/user-1/grant": { mailSent },
        });
        const { user } = renderAdd();
        const { emailField, confirmButton } = await openGrant(user);
        await user.type(emailField, "yamada@example.com");
        await user.click(confirmButton);

        expect(await screen.findByText(`一覧の画面 ${state}`)).toBeInTheDocument();
        expect(useNotificationStore.getState().message).toBe(notification);
        expect(readRequests(protectedFetch, "POST").map(({ url, body }) => [url, body])).toEqual([
            ["/api/admin/admins/user-1/grant/options", { email: "yamada@example.com" }],
            ["/api/admin/admins/user-1/grant", authenticationCredentialJson],
        ]);
    });

    it("本人確認を取り消すと、付与の要求を送らずに元の画面に戻り、確認できなかったことを出す", async () => {
        installPasskeyMock().get.mockRejectedValue(createCancelError());
        respondWith({
            "GET /api/admin/admin-candidates": { items: [candidate()] },
            "POST /api/admin/admins/user-1/grant/options": passkeyRequestOptions,
        });
        const { user } = renderAdd();
        const { emailField, confirmButton } = await openGrant(user);
        await user.type(emailField, "yamada@example.com");
        await user.click(confirmButton);

        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(useErrorMessageStore.getState().message).toBe("本人確認ができませんでした。もう一度お試しください。");
        expect(screen.getByText("山田 太郎")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "POST")).toHaveLength(1);
    });
});
