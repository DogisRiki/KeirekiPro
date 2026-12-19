import { screen, waitFor } from "@testing-library/react";
import { StrictMode, useState } from "react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { NOTICE_LIST_QUERY_KEY, NoticeDetailContainer } from "@/features/notice";
import { UNREAD_NOTICE_COUNT_QUERY_KEY } from "@/hooks";
import type { ApiRequestInit } from "@/lib/apiClient";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequest, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { notice, noticeList } from "./noticeTestData";

const BODY_LINE = "職務経歴書はバックアップ画面から保存できます。";

const renderDetail = () =>
    renderWithProviders(
        <StrictMode>
            <Routes>
                <Route path="/notices/:id" element={<NoticeDetailContainer />} />
            </Routes>
        </StrictMode>,
        { route: "/notices/notice-1" },
    );

/** 開いた画面を閉じて、もう一度開けるようにする */
const ReopenableDetail = () => {
    const [open, setOpen] = useState(true);
    return (
        <>
            <button type="button" onClick={() => setOpen((current) => !current)}>
                開き直す
            </button>
            {open && <NoticeDetailContainer />}
        </>
    );
};

describe("NoticeDetailContainer", () => {
    // 既読の要求を送った時点で、本文が画面に出ていたか
    let bodyShownAtRead: boolean[];

    beforeEach(() => {
        resetStoresAndMocks([]);
        bodyShownAtRead = [];
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation((_url: string, options: ApiRequestInit) => {
            if (options.method === "POST") {
                bodyShownAtRead.push(screen.queryByText(BODY_LINE, { exact: false }) !== null);
                return Promise.resolve(createApiResponse(undefined, 204));
            }
            return Promise.resolve(createApiResponse(notice));
        });
    });

    it("本文を描いたあとに既読の要求を1回だけ送り、一覧と数を無効にする", async () => {
        const { queryClient } = renderDetail();
        // 先に取ってあった一覧と読んでいない数
        queryClient.setQueryData([...NOTICE_LIST_QUERY_KEY, 0], noticeList);
        queryClient.setQueryData(UNREAD_NOTICE_COUNT_QUERY_KEY, 2);

        expect(await screen.findByRole("heading", { name: notice.title })).toBeInTheDocument();
        expect(screen.getByText("2027/03/15 ・ サービス終了のお知らせ")).toBeInTheDocument();
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/notices/notice-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        await waitFor(() => expect(queryClient.getQueryState(UNREAD_NOTICE_COUNT_QUERY_KEY)?.isInvalidated).toBe(true));
        expect(queryClient.getQueryState([...NOTICE_LIST_QUERY_KEY, 0])?.isInvalidated).toBe(true);

        const reads = readRequests(protectedFetch, "POST");
        expect(reads).toEqual([
            { url: "/api/notices/notice-1/read", method: "POST", body: undefined, accept: DEFAULT_ACCEPT },
        ]);
        expect(bodyShownAtRead).toEqual([true]);
    });

    it("取ってあったお知らせを開き直したときも、既読の要求を1回だけ送る", async () => {
        const { user } = renderWithProviders(
            <StrictMode>
                <Routes>
                    <Route path="/notices/:id" element={<ReopenableDetail />} />
                </Routes>
            </StrictMode>,
            { route: "/notices/notice-1" },
        );

        expect(await screen.findByRole("heading", { name: notice.title })).toBeInTheDocument();
        await waitFor(() => expect(readRequests(protectedFetch, "POST")).toHaveLength(1));

        // 閉じて開き直すと、取ってあった中身を、描いてすぐに出す
        await user.click(screen.getByRole("button", { name: "開き直す" }));
        expect(screen.queryByRole("heading", { name: notice.title })).not.toBeInTheDocument();
        await user.click(screen.getByRole("button", { name: "開き直す" }));

        expect(await screen.findByRole("heading", { name: notice.title })).toBeInTheDocument();
        await waitFor(() => expect(readRequests(protectedFetch, "POST")).toHaveLength(2));
        expect(readRequests(protectedFetch, "POST").map((request) => request.url)).toEqual([
            "/api/notices/notice-1/read",
            "/api/notices/notice-1/read",
        ]);
    });

    it("本文の URL をリンクにする", async () => {
        renderDetail();

        const link = await screen.findByRole("link", { name: "https://app.keirekipro.click/backup" });
        expect(link).toHaveAttribute("href", "https://app.keirekipro.click/backup");
        expect(screen.getByText(/山田 太郎 様/)).toBeInTheDocument();
    });

    it("お知らせを取れないときは、既読の要求を送らない", async () => {
        vi.mocked(protectedFetch).mockRejectedValue(
            new ApiError(404, { message: "お知らせが見つかりません。", errors: {} }, new Headers()),
        );

        renderDetail();

        await waitFor(() => expect(vi.mocked(protectedFetch)).toHaveBeenCalled());
        await waitFor(() => expect(screen.queryByRole("progressbar")).not.toBeInTheDocument());
        expect(readRequests(protectedFetch, "POST")).toEqual([]);
        expect(screen.queryByText(BODY_LINE, { exact: false })).not.toBeInTheDocument();
    });
});
