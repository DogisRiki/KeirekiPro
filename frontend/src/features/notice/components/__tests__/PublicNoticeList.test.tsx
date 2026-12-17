import { screen, waitFor, within } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { PUBLIC_NOTICES_QUERY_KEY, PublicNoticeList } from "@/features/notice";
import type { Notice } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequest, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

const servicePurpose = { code: "SERVICE_END", label: "サービス終了のお知らせ" };

/** 101文字目から先を省く長さの本文。差し込みの箇所は、ログインしていない人には「ご利用者」になる */
const longBody =
    "ご利用者 様\n\nいつも KeirekiPro をご利用いただき、ありがとうございます。\nKeirekiPro は 2027年6月30日をもってサービスを終了いたします。\n職務経歴書はバックアップ画面から保存できます。\nhttps://app.keirekipro.click/backup";

const publicNotices: Notice[] = [
    {
        id: "notice-1",
        title: "【KeirekiPro】サービス終了のお知らせ",
        body: longBody,
        sentAt: "2027-03-31T10:00:00+09:00",
        purpose: servicePurpose,
    },
    {
        // 日本時間の 0 時台なので、協定世界時では前の日になる
        id: "notice-2",
        title: "メンテナンスのお知らせ",
        body: "3月15日の夜に止めます。",
        sentAt: "2027-03-15T00:30:00+09:00",
        purpose: servicePurpose,
    },
];

/** 改行と続く空白を1つの空白にした本文の、始めの100文字 */
const preview = `${Array.from(longBody.replace(/\s+/g, " ")).slice(0, 100).join("")}…`;

const noticeRegion = () => screen.queryByRole("region", { name: "お知らせ" });

describe("PublicNoticeList", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(publicNotices));
    });

    it("題名と送った日と本文の始めの100文字を出し、続きを読むで全体を出す", async () => {
        const { user } = renderWithProviders(<PublicNoticeList />);

        const region = await screen.findByRole("region", { name: "お知らせ" });
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/public/notices",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        // ログインしていない画面で呼ぶので、401 でもトークンを取り直さない
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ skipAuthRefresh: true });

        // 答えの順のまま、1件ずつ出す
        const items = within(region).getAllByRole("listitem");
        expect(items).toHaveLength(2);
        expect(within(items[0]!).getByText("【KeirekiPro】サービス終了のお知らせ")).toBeInTheDocument();
        expect(items[0]).toHaveTextContent("(2027/03/31)");
        expect(items[0]).toHaveTextContent(preview);
        expect(within(items[0]!).queryByRole("link")).not.toBeInTheDocument();

        // 短い本文は、続きを読むを出さずに全体を出す
        expect(items[1]).toHaveTextContent("メンテナンスのお知らせ(2027/03/15)3月15日の夜に止めます。");
        expect(within(items[1]!).queryByRole("button", { name: "続きを読む" })).not.toBeInTheDocument();

        await user.click(within(items[0]!).getByRole("button", { name: "続きを読む" }));

        expect(within(items[0]!).queryByRole("button", { name: "続きを読む" })).not.toBeInTheDocument();
        expect(items[0]).not.toHaveTextContent("…");
        expect(
            within(items[0]!).getByText(/KeirekiPro は 2027年6月30日をもってサービスを終了いたします。/),
        ).toBeInTheDocument();
        expect(within(items[0]!).getByRole("link", { name: "https://app.keirekipro.click/backup" })).toHaveAttribute(
            "href",
            "https://app.keirekipro.click/backup",
        );
    });

    it("答えの「ご利用者」をそのまま出す", async () => {
        renderWithProviders(<PublicNoticeList />);

        const region = await screen.findByRole("region", { name: "お知らせ" });
        expect(region).toHaveTextContent("ご利用者 様 いつも KeirekiPro をご利用いただき");
    });

    it("お知らせが無いときと取れないときは欄を出さない", async () => {
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse([]));
        const empty = renderWithProviders(<PublicNoticeList />);

        await waitFor(() => expect(empty.queryClient.getQueryState(PUBLIC_NOTICES_QUERY_KEY)?.data).toEqual([]));
        expect(noticeRegion()).not.toBeInTheDocument();
        empty.unmount();

        vi.mocked(protectedFetch).mockRejectedValue(new ApiError(500, { message: "error" }, new Headers()));
        const failed = renderWithProviders(<PublicNoticeList />);

        await waitFor(() => expect(failed.queryClient.getQueryState(PUBLIC_NOTICES_QUERY_KEY)?.status).toBe("error"));
        expect(noticeRegion()).not.toBeInTheDocument();
    });

    it("既読の要求を送らない", async () => {
        const { user } = renderWithProviders(<PublicNoticeList />);

        await user.click(await screen.findByRole("button", { name: "続きを読む" }));

        expect(screen.getByRole("link", { name: "https://app.keirekipro.click/backup" })).toBeInTheDocument();
        expect(vi.mocked(protectedFetch)).toHaveBeenCalledTimes(1);
        expect(readRequests(protectedFetch, "POST")).toEqual([]);
    });
});
