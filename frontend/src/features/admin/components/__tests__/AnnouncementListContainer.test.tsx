import { screen, within } from "@testing-library/react";
import { Route, Routes, useParams } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AnnouncementListContainer } from "@/features/admin";
import type { AnnouncementListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequests, renderWithProviders, resetStoresAndMocks, setNarrow } from "@/test";

import { summary } from "./historyTestData";

const DetailStub = () => <div>配信詳細 {useParams().id}</div>;

const renderList = (route = "/admin/announcements") =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/announcements" element={<AnnouncementListContainer />} />
            <Route path="/admin/announcements/new" element={<div>新規配信の画面</div>} />
            <Route path="/admin/announcements/:id" element={<DetailStub />} />
            <Route path="/admin/templates" element={<div>テンプレートの画面</div>} />
        </Routes>,
        { route },
    );

const respondPages = (pages: Record<number, AnnouncementListResponse>) => {
    vi.mocked(protectedFetch).mockImplementation((async (url: string) => {
        const page = Number(new URL(url, "http://localhost").searchParams.get("page"));
        return createApiResponse(pages[page] ?? { items: [], total: 0 });
    }) as typeof protectedFetch);
};

/** 表の行(見出しの行を除く)の、セルの文の一覧 */
const rowTexts = () =>
    within(screen.getByRole("table", { name: "配信履歴" }))
        .getAllByRole("row")
        .slice(1)
        .map((row) =>
            within(row)
                .getAllByRole("cell")
                .map((cell) => cell.textContent),
        );

/** 狭い画面の一覧の、1件ずつの文の一覧 */
const itemTexts = () =>
    within(screen.getByRole("list", { name: "配信履歴" }))
        .getAllByRole("listitem")
        .map((item) => item.textContent);

describe("AnnouncementListContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("新しい順に20件ずつ状態と日時と件名と配信方法と種別と作成者を出す", async () => {
        const firstPage = [
            summary({
                id: "ann-4",
                status: "scheduled",
                scheduledAt: "2027-03-31T01:00:00Z",
                startedAt: null,
                channel: "both",
            }),
            summary({ id: "ann-3", status: "sent", channel: "notice", createdBy: { username: "x", withdrawn: true } }),
            summary({
                id: "ann-2",
                status: "cancelled",
                scheduledAt: "2027-02-01T01:00:00Z",
                startedAt: null,
                channel: "mail",
                createdBy: { username: "管理者 B", withdrawn: false },
            }),
            ...Array.from({ length: 17 }, (_, i) => summary({ id: `ann-old-${i}` })),
        ];
        respondPages({
            0: { items: firstPage, total: 21 },
            1: { items: [summary({ id: "ann-last", title: "一番古い送信" })], total: 21 },
        });
        const { user } = renderList();

        expect(await screen.findByRole("table", { name: "配信履歴" })).toBeInTheDocument();
        expect(rowTexts()).toHaveLength(20);
        // 答えの順(新しい順)のまま出す。日時は送り始めた日時、予約中と取り消した送信は予約の日時
        expect(rowTexts().slice(0, 3)).toEqual([
            [
                "予約中",
                "2027/03/31 10:00",
                "【KeirekiPro】サービス終了のお知らせ",
                "メールとお知らせ",
                "サービス終了のお知らせ",
                "管理者 A",
            ],
            [
                "配信済み",
                "2027/02/10 12:30",
                "【KeirekiPro】サービス終了のお知らせ",
                "お知らせのみ",
                "サービス終了のお知らせ",
                "(退会済み)",
            ],
            [
                "キャンセル済み",
                "2027/02/01 10:00",
                "【KeirekiPro】サービス終了のお知らせ",
                "メールのみ",
                "サービス終了のお知らせ",
                "管理者 B",
            ],
        ]);
        expect(screen.getByText("全 21 件中 1〜20 件を表示")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("一番古い送信")).toBeInTheDocument();
        expect(screen.getByText("全 21 件中 21〜21 件を表示")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "GET").map((request) => request.url)).toEqual([
            "/api/admin/announcements?page=0&size=20",
            "/api/admin/announcements?page=1&size=20",
        ]);
    });

    it("配信中の行に送り終えた数と全体の数を出す", async () => {
        respondPages({
            0: {
                items: [summary({ status: "sending", progress: { done: 820, remaining: 230 } })],
                total: 1,
            },
        });
        renderList();

        expect(await screen.findByText("配信中 820/1,050")).toBeInTheDocument();
    });

    it("長い件名は1行に収め、マウスを重ねると全文を出す", async () => {
        const longTitle =
            "【KeirekiPro】メンテナンスのお詫びと、2027年2月10日に起きた障害の経緯と今後の対策についてのご報告";
        respondPages({ 0: { items: [summary({ title: longTitle })], total: 1 } });
        renderList();

        const title = await screen.findByText(longTitle);
        expect(title).toHaveAttribute("title", longTitle);
        expect(title).toHaveClass("MuiTypography-noWrap");
    });

    it("狭い画面では、同じ中身を同じ順番で1件ずつ縦に並べ、次のページを開ける", async () => {
        setNarrow(true);
        respondPages({
            0: {
                items: [
                    summary({ id: "ann-3", status: "sending", progress: { done: 820, remaining: 230 } }),
                    summary({
                        id: "ann-2",
                        status: "scheduled",
                        scheduledAt: "2027-02-01T01:00:00Z",
                        startedAt: null,
                        title: "予約した件名",
                        channel: "mail",
                        createdBy: { username: "x", withdrawn: true },
                    }),
                ],
                total: 21,
            },
            1: { items: [summary({ id: "ann-1", title: "一番古い送信", channel: "notice" })], total: 21 },
        });
        const { user } = renderList();

        expect(await screen.findByRole("list", { name: "配信履歴" })).toBeInTheDocument();
        expect(itemTexts()).toEqual([
            "配信中 820/1,0502027/02/10 12:30【KeirekiPro】サービス終了のお知らせ配信方法メールとお知らせ種別サービス終了のお知らせ作成者管理者 A",
            "予約中2027/02/01 10:00予約した件名配信方法メールのみ種別サービス終了のお知らせ作成者(退会済み)",
        ]);
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
        expect(screen.getByText("全 21 件中 1〜20 件を表示")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("一番古い送信")).toBeInTheDocument();
        expect(itemTexts()).toEqual([
            "配信済み2027/02/10 12:30一番古い送信配信方法お知らせのみ種別サービス終了のお知らせ作成者管理者 A",
        ]);
    });

    it("狭い画面で、件名のほかの場所を押しても、押した送信の中身の画面を開く", async () => {
        setNarrow(true);
        respondPages({
            0: {
                items: [
                    summary({ id: "ann-8" }),
                    summary({ id: "ann-7", createdBy: { username: "管理者 B", withdrawn: false } }),
                ],
                total: 2,
            },
        });
        const { user } = renderList();

        await user.click(await screen.findByText("管理者 B"));

        expect(await screen.findByText("配信詳細 ann-7")).toBeInTheDocument();
    });

    it("行を押すと送った記録の中身の画面を開く", async () => {
        respondPages({ 0: { items: [summary({ id: "ann-7", title: "開く送信" })], total: 1 } });
        const { user } = renderList();

        await user.click(await screen.findByText("開く送信"));

        expect(await screen.findByText("配信詳細 ann-7")).toBeInTheDocument();
    });

    it.each([
        ["テンプレート", "テンプレートの画面"],
        ["新規配信", "新規配信の画面"],
    ])("右上の %s を押すとその画面に移る", async (button, page) => {
        respondPages({ 0: { items: [summary()], total: 1 } });
        const { user } = renderList();

        await user.click(await screen.findByRole("button", { name: button }));

        expect(await screen.findByText(page)).toBeInTheDocument();
    });

    it("送信が無いときは、無いことを出し、新規配信を押せる", async () => {
        respondPages({ 0: { items: [], total: 0 } });
        renderList();

        expect(await screen.findByText("配信履歴はありません。")).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "新規配信" })).toBeInTheDocument();
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });

    it("URL のページが無くなっていたら最後のページに移る", async () => {
        respondPages({
            0: { items: [summary()], total: 21 },
            1: { items: [summary({ title: "最後のページ" })], total: 21 },
            4: { items: [], total: 21 },
        });
        renderList("/admin/announcements?page=5");

        expect(await screen.findByText("最後のページ")).toBeInTheDocument();
        expect(screen.getByText("全 21 件中 21〜21 件を表示")).toBeInTheDocument();
    });
});
