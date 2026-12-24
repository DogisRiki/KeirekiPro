import { screen, within } from "@testing-library/react";
import { Route, Routes, useParams } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { TemplateListContainer } from "@/features/admin";
import type {
    AnnouncementTemplateListResponse,
    AnnouncementTemplateSummary,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequests, renderWithProviders, resetStoresAndMocks, setNarrow } from "@/test";

const EditStub = () => <div>テンプレートの編集 {useParams().id}</div>;

const renderList = (route = "/admin/templates") =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/templates" element={<TemplateListContainer />} />
            <Route path="/admin/templates/new" element={<div>テンプレートの新規作成の画面</div>} />
            <Route path="/admin/templates/:id" element={<EditStub />} />
        </Routes>,
        { route },
    );

const summary = (overrides: Partial<AnnouncementTemplateSummary> = {}): AnnouncementTemplateSummary => ({
    id: "tpl-1",
    name: "バックアップのお願い",
    important: false,
    updatedAt: "2026-12-01T10:00:00+09:00",
    ...overrides,
});

const respondPages = (pages: Record<number, AnnouncementTemplateListResponse>) => {
    vi.mocked(protectedFetch).mockImplementation((async (url: string) => {
        const page = Number(new URL(url, "http://localhost").searchParams.get("page"));
        return createApiResponse(pages[page] ?? { items: [], total: 0 });
    }) as typeof protectedFetch);
};

/** 表の行(見出しの行を除く)の、セルの文の一覧 */
const rowTexts = () =>
    within(screen.getByRole("table", { name: "テンプレート" }))
        .getAllByRole("row")
        .slice(1)
        .map((row) =>
            within(row)
                .getAllByRole("cell")
                .map((cell) => cell.textContent),
        );

/** 狭い画面の一覧の、1件ずつの文の一覧 */
const itemTexts = () =>
    within(screen.getByRole("list", { name: "テンプレート" }))
        .getAllByRole("listitem")
        .map((item) => item.textContent);

describe("TemplateListContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("名前の順に20件ずつ出し、長い名前を省いてマウスを重ねると全文を出す", async () => {
        const longName =
            "非常に長いテンプレートの名前で、一覧の列の幅に収まらないものを省いて出すことを確かめるための名前";
        const firstPage = [
            // 日本の時刻で出す(UTC では前の日)
            summary({ id: "tpl-a", name: "あいさつ", important: true, updatedAt: "2026-11-30T16:00:00Z" }),
            summary({ id: "tpl-b", name: longName }),
            ...Array.from({ length: 18 }, (_, i) => summary({ id: `tpl-${i}`, name: `名前 ${i}` })),
        ];
        respondPages({
            0: { items: firstPage, total: 45 },
            1: { items: [summary({ id: "tpl-next", name: "次のページのテンプレート" })], total: 45 },
        });
        const { user } = renderList();

        expect(await screen.findByText("あいさつ")).toBeInTheDocument();
        expect(
            within(screen.getByRole("table", { name: "テンプレート" }))
                .getAllByRole("columnheader")
                .map((cell) => cell.textContent),
        ).toEqual(["テンプレート名", "重要", "更新日時"]);
        const rows = rowTexts();
        expect(rows).toHaveLength(20);
        expect(rows[0]).toEqual(["あいさつ", "はい", "2026/12/01 01:00"]);
        expect(rows[1]).toEqual([longName, "いいえ", "2026/12/01 10:00"]);
        expect(screen.getByText("全 45 件中 1〜20 件を表示")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "GET").map((request) => request.url)).toEqual([
            "/api/admin/announcement-templates?page=0&size=20",
        ]);

        const name = screen.getByText(longName);
        expect(name).toHaveClass("MuiTypography-noWrap");
        expect(screen.queryByRole("tooltip")).not.toBeInTheDocument();
        await user.hover(name);
        expect(await screen.findByRole("tooltip")).toHaveTextContent(longName);

        await user.click(screen.getByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("次のページのテンプレート")).toBeInTheDocument();
        expect(screen.getByText("全 45 件中 21〜40 件を表示")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "GET").map((request) => request.url)).toEqual([
            "/api/admin/announcement-templates?page=0&size=20",
            "/api/admin/announcement-templates?page=1&size=20",
        ]);
    });

    it("狭い画面では、同じ中身を同じ順番で1件ずつ縦に並べ、次のページを開ける", async () => {
        setNarrow(true);
        respondPages({
            0: {
                items: [
                    summary({ id: "tpl-a", name: "あいさつ", important: true, updatedAt: "2026-11-30T16:00:00Z" }),
                    summary({ id: "tpl-b" }),
                ],
                total: 21,
            },
            1: { items: [summary({ id: "tpl-next", name: "次のページのテンプレート" })], total: 21 },
        });
        const { user } = renderList();

        expect(await screen.findByRole("list", { name: "テンプレート" })).toBeInTheDocument();
        expect(itemTexts()).toEqual([
            "あいさつ重要はい更新日時2026/12/01 01:00",
            "バックアップのお願い重要いいえ更新日時2026/12/01 10:00",
        ]);
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
        expect(screen.getByText("全 21 件中 1〜20 件を表示")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("次のページのテンプレート")).toBeInTheDocument();
        expect(itemTexts()).toEqual(["次のページのテンプレート重要いいえ更新日時2026/12/01 10:00"]);
    });

    it("狭い画面で、名前のほかの場所を押しても、押したテンプレートの編集の画面を開く", async () => {
        setNarrow(true);
        respondPages({
            0: { items: [summary({ id: "tpl-8" }), summary({ id: "tpl-7", important: true })], total: 2 },
        });
        const { user } = renderList();

        await user.click(await screen.findByText("はい"));

        expect(await screen.findByText("テンプレートの編集 tpl-7")).toBeInTheDocument();
    });

    it("行を押すとそのテンプレートの編集の画面を開く", async () => {
        respondPages({ 0: { items: [summary({ id: "tpl-7", name: "開くテンプレート" })], total: 1 } });
        const { user } = renderList();

        await user.click(await screen.findByText("開くテンプレート"));

        expect(await screen.findByText("テンプレートの編集 tpl-7")).toBeInTheDocument();
    });

    it("新規作成を押すとテンプレートの新規作成の画面を開く", async () => {
        respondPages({ 0: { items: [summary()], total: 1 } });
        const { user } = renderList();

        await user.click(await screen.findByRole("button", { name: "新規作成" }));

        expect(await screen.findByText("テンプレートの新規作成の画面")).toBeInTheDocument();
    });

    it("テンプレートが無いときは、無いことを出し、新規作成を押せる", async () => {
        respondPages({ 0: { items: [], total: 0 } });
        renderList();

        expect(await screen.findByText("テンプレートはありません。")).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "新規作成" })).toBeInTheDocument();
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });

    it("URL のページが無くなっていたら最後のページに移る", async () => {
        respondPages({
            0: { items: [summary()], total: 21 },
            1: { items: [summary({ name: "最後のページ" })], total: 21 },
            4: { items: [], total: 21 },
        });
        renderList("/admin/templates?page=5");

        expect(await screen.findByText("最後のページ")).toBeInTheDocument();
        expect(screen.getByText("全 21 件中 21〜21 件を表示")).toBeInTheDocument();
    });
});
