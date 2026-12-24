import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { screen, waitFor } from "@testing-library/react";
import type { ReactNode } from "react";
import { Link, Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { NoticeBell } from "@/components/ui";
import { NoticeDetailContainer, NoticeListContainer, PublicNoticeList } from "@/features/notice";
import { queryConfig } from "@/lib";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";

import { notice, noticeList } from "./noticeTestData";

/** 掲載の期間の外か。期間の外では、backend はお知らせを返さない */
let expired: boolean;

/** 取ったデータを1分間使い回す、アプリと同じ設定で描く */
const renderScreen = (element: ReactNode, header?: ReactNode, route = "/notices/notice-1") =>
    renderWithProviders(
        <QueryClientProvider client={new QueryClient({ defaultOptions: queryConfig })}>
            {header}
            <Link to="/other">別の画面へ</Link>
            <Link to="/notices/notice-1">お知らせの画面へ</Link>
            <Routes>
                <Route path="/notices" element={element} />
                <Route path="/notices/:id" element={element} />
                <Route path="/other" element={<div>別の画面</div>} />
            </Routes>
        </QueryClientProvider>,
        { route },
    );

beforeEach(() => {
    resetStoresAndMocks([]);
    expired = false;
    vi.mocked(protectedFetch).mockReset();
    vi.mocked(protectedFetch).mockImplementation((url: string, options) => {
        if (options.method === "POST") return Promise.resolve(createApiResponse(undefined, 204));
        if (url.endsWith("/unread-count")) return Promise.resolve(createApiResponse({ count: expired ? 0 : 2 }));
        if (url.startsWith("/api/public/")) return Promise.resolve(createApiResponse(expired ? [] : [notice]));
        if (url.includes("?"))
            return Promise.resolve(createApiResponse(expired ? { items: [], total: 0 } : noticeList));
        return expired
            ? Promise.reject(new ApiError(404, { message: "お知らせが見つかりません。", errors: {} }, new Headers()))
            : Promise.resolve(createApiResponse(notice));
    });
});

describe("掲載終了日時を過ぎてから、1分たたないうちに画面を移って戻ったとき", () => {
    it.each([
        ["一覧", <NoticeListContainer key="list" />],
        ["中身", <NoticeDetailContainer key="detail" />],
        ["ログインしていない人のお知らせ", <PublicNoticeList key="public" />],
    ])("%sに、掲載を終えたお知らせを出さない", async (_name, element) => {
        const { user } = renderScreen(element);
        expect(await screen.findByText(notice.title)).toBeInTheDocument();

        await user.click(screen.getByRole("link", { name: "別の画面へ" }));
        expect(screen.getByText("別の画面")).toBeInTheDocument();
        expired = true;
        const requestCount = vi.mocked(protectedFetch).mock.calls.length;
        await user.click(screen.getByRole("link", { name: "お知らせの画面へ" }));

        expect(screen.queryByText(notice.title)).not.toBeInTheDocument();
        await waitFor(() => expect(vi.mocked(protectedFetch).mock.calls.length).toBeGreaterThan(requestCount));
        await waitFor(() => expect(screen.queryByRole("progressbar")).not.toBeInTheDocument());
        expect(screen.queryByText(notice.title)).not.toBeInTheDocument();
    });

    it("未読の数に、掲載を終えたお知らせを数えない", async () => {
        useUserAuthStore.setState({ isAuthenticated: true });
        const { user } = renderScreen(<div>お知らせの画面</div>, <NoticeBell />);
        expect(await screen.findByRole("button", { name: "お知らせ(未読 2 件)" })).toBeInTheDocument();

        expired = true;
        await user.click(screen.getByRole("link", { name: "別の画面へ" }));

        expect(await screen.findByRole("button", { name: "お知らせ" })).toBeInTheDocument();
    });
});

describe("お知らせの一覧を開いたまま、鈴を押したとき", () => {
    beforeEach(() => {
        useUserAuthStore.setState({ isAuthenticated: true });
    });

    it("掲載を終えたお知らせを、一覧にも未読の数にも出さない", async () => {
        const { user } = renderScreen(<NoticeListContainer />, <NoticeBell />, "/notices");
        const bell = await screen.findByRole("button", { name: "お知らせ(未読 2 件)" });
        expect(await screen.findByText(notice.title)).toBeInTheDocument();

        expired = true;
        await user.click(bell);

        expect(await screen.findByText("お知らせはありません。")).toBeInTheDocument();
        expect(await screen.findByRole("button", { name: "お知らせ" })).toBeInTheDocument();
    });

    it("新しく届いたお知らせを、一覧と未読の数に出す", async () => {
        expired = true;
        const { user } = renderScreen(<NoticeListContainer />, <NoticeBell />, "/notices");
        expect(await screen.findByText("お知らせはありません。")).toBeInTheDocument();

        expired = false;
        await user.click(screen.getByRole("button", { name: "お知らせ" }));

        expect(await screen.findByText(notice.title)).toBeInTheDocument();
        expect(await screen.findByRole("button", { name: "お知らせ(未読 2 件)" })).toBeInTheDocument();
    });
});
