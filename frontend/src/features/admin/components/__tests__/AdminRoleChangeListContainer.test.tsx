import { screen, within } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AdminRoleChangeListContainer } from "@/features/admin";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { readRequests, renderWithProviders, resetStoresAndMocks, setNarrow } from "@/test";

import { person, respond, roleChange } from "./adminRoleTestData";

const withdrawn = person({ kind: "withdrawn", username: "", email: "" });
const command = person({ kind: "command", username: "", email: "" });

const respondWith = (answer: unknown) =>
    vi
        .mocked(protectedFetch)
        .mockImplementation(respond({ "GET /api/admin/admin-role-changes": answer }) as typeof protectedFetch);

describe("AdminRoleChangeListContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("操作ごとに日時と種類と操作者と対象者を出し、コマンドと退会した人は名前の代わりの文を出す", async () => {
        respondWith({
            items: [
                roleChange({ id: "4", type: "revoke" }),
                roleChange({ id: "3", type: "grant", actor: withdrawn }),
                roleChange({ id: "2", type: "revoke_command", actor: command, target: withdrawn }),
                roleChange({ id: "1", type: "grant_command", actor: command, target: person({ username: "" }) }),
            ],
            total: 4,
        });
        renderWithProviders(<AdminRoleChangeListContainer />);

        const table = await screen.findByRole("table", { name: "権限変更履歴" });
        const at = "2026/12/20 15:03";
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
            [at, "権限解除", "鈴木 一郎", "suzuki@example.com", "山田 太郎", "yamada@example.com"],
            [at, "権限付与", "退会済み", "-", "山田 太郎", "yamada@example.com"],
            [at, "権限解除（コマンド）", "コマンド", "-", "退会済み", "-"],
            [at, "権限付与（コマンド）", "コマンド", "-", "-", "suzuki@example.com"],
        ]);
    });

    it("狭い画面では、同じ中身を1件ずつ縦に並べる", async () => {
        setNarrow(true);
        respondWith({ items: [roleChange()], total: 1 });
        renderWithProviders(<AdminRoleChangeListContainer />);

        const list = await screen.findByRole("list", { name: "権限変更履歴" });
        expect(within(list).getByRole("listitem")).toHaveTextContent(
            "2026/12/20 15:03権限付与操作者鈴木 一郎メールアドレスsuzuki@example.com対象者山田 太郎メールアドレスyamada@example.com",
        );
    });

    it("20件ずつ出し、次のページを開ける", async () => {
        respondWith((url: URL) => ({
            items: [
                roleChange(url.searchParams.get("page") === "1" ? { target: person({ username: "21件目の人" }) } : {}),
            ],
            total: 21,
        }));
        const { user } = renderWithProviders(<AdminRoleChangeListContainer />);

        await user.click(await screen.findByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("21件目の人")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "GET").map(({ url }) => url)).toEqual([
            "/api/admin/admin-role-changes?page=0&size=20",
            "/api/admin/admin-role-changes?page=1&size=20",
        ]);
    });

    it("履歴が無いときは、無いことを出す", async () => {
        respondWith({ items: [], total: 0 });
        renderWithProviders(<AdminRoleChangeListContainer />);

        expect(await screen.findByText("変更履歴がありません")).toBeInTheDocument();
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });

    it("履歴を取れないときは、無いとは出さない", async () => {
        respondWith(new ApiError(500, undefined, new Headers()));
        renderWithProviders(<AdminRoleChangeListContainer />);

        await vi.waitFor(() => expect(screen.queryByRole("progressbar")).not.toBeInTheDocument());
        expect(screen.queryByText("変更履歴がありません")).not.toBeInTheDocument();
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });
});
