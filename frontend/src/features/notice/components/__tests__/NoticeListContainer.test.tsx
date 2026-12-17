import { screen, waitFor, within } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { NoticeListContainer } from "@/features/notice";
import type { NoticeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequest, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { noticeList } from "./noticeTestData";

const renderList = (route = "/notices") =>
    renderWithProviders(
        <Routes>
            <Route path="/notices" element={<NoticeListContainer />} />
            <Route path="/notices/:id" element={<div>開いた画面</div>} />
        </Routes>,
        { route },
    );

/** 見出しの行を除いた、表の行 */
const bodyRows = () => screen.getAllByRole("row").slice(1);

describe("NoticeListContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(noticeList));
    });

    it("新しい順に20件ずつ、未読か既読と題名と送った日と用途を出す", async () => {
        const { user } = renderList();

        expect(await screen.findByText("バックアップのお願い")).toBeInTheDocument();
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/notices?page=0&size=20",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        // 答えの順のまま、未読か既読、題名、送った日(日本時間)、用途を1行ずつ出す
        const rows = bodyRows();
        expect(rows).toHaveLength(3);
        expect(
            rows.map((row) =>
                within(row)
                    .getAllByRole("cell")
                    .map((cell) => cell.textContent),
            ),
        ).toEqual([
            ["未読", "【KeirekiPro】サービス終了のお知らせ", "2027/03/31", "サービス終了のお知らせ"],
            ["未読", "バックアップのお願い", "2027/03/15", "サービス終了のお知らせ"],
            ["既読", "サービス終了の予告", "2027/03/01", "サービス終了のお知らせ"],
        ]);
        expect(screen.getByText("全 45 件中 1〜20 件を表示")).toBeInTheDocument();

        // 次のページは、2ページ目の20件を取る
        await user.click(screen.getByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("全 45 件中 21〜40 件を表示")).toBeInTheDocument();
        expect(readRequest(protectedFetch, 1).url).toBe("/api/notices?page=1&size=20");

        // 最後のページは、残りの件数まで出す
        await user.click(screen.getByRole("button", { name: "3ページ目へ" }));

        expect(await screen.findByText("全 45 件中 41〜45 件を表示")).toBeInTheDocument();
        expect(readRequest(protectedFetch, 2).url).toBe("/api/notices?page=2&size=20");
    });

    it("URL のページの番号のページを出す", async () => {
        renderList("/notices?page=2");

        expect(await screen.findByText("全 45 件中 21〜40 件を表示")).toBeInTheDocument();
        expect(readRequest(protectedFetch).url).toBe("/api/notices?page=1&size=20");
    });

    it("ページの数を超える番号のときは、最後のページを出す", async () => {
        // 表示を終える日を過ぎたお知らせがあると、開いていたページが無くなることがある
        vi.mocked(protectedFetch).mockImplementation((url: string) =>
            Promise.resolve(
                createApiResponse(url.includes("page=3") ? { items: [], total: noticeList.total } : noticeList),
            ),
        );

        renderList("/notices?page=4");

        expect(await screen.findByText("全 45 件中 41〜45 件を表示")).toBeInTheDocument();
        const urls = readRequests(protectedFetch, "GET").map((request) => request.url);
        expect(urls[0]).toBe("/api/notices?page=3&size=20");
        expect(urls[urls.length - 1]).toBe("/api/notices?page=2&size=20");
        expect(screen.getByRole("button", { name: "3ページ目へ" })).toHaveAttribute("aria-current", "page");
    });

    it("題名を押すと、そのお知らせを開く", async () => {
        const { user } = renderList();

        await user.click(await screen.findByRole("link", { name: "バックアップのお願い" }));

        expect(await screen.findByText("開いた画面")).toBeInTheDocument();
    });

    it("一覧を出しても既読の要求を送らない", async () => {
        renderList();

        expect(await screen.findByText("サービス終了の予告")).toBeInTheDocument();
        await waitFor(() => expect(vi.mocked(protectedFetch)).toHaveBeenCalledTimes(1));
        expect(readRequests(protectedFetch, "POST")).toEqual([]);
    });

    it("お知らせが無いときは、無いことを出す", async () => {
        const empty: NoticeListResponse = { items: [], total: 0 };
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(empty));

        renderList();

        expect(await screen.findByText("お知らせはありません。")).toBeInTheDocument();
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });
});
