import { act, screen, within } from "@testing-library/react";
import { Route, Routes, useLocation } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { ANNOUNCEMENT_LIST_QUERY_KEY, AnnouncementDetailContainer } from "@/features/admin";
import type { AnnouncementDetail } from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { setNarrow } from "./adminRoleTestData";
import { rejectWith } from "./confirmTestData";
import { detail, recipient, scheduledDetail } from "./historyTestData";

const DETAIL_URL = "/api/admin/announcements/ann-1";

const ComposeStub = () => {
    const location = useLocation();
    return <div>新規配信の画面 {`${location.pathname}${location.search}`}</div>;
};

const renderDetail = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/announcements/:id" element={<AnnouncementDetailContainer />} />
            <Route path="/admin/announcements/new" element={<ComposeStub />} />
        </Routes>,
        { route: "/admin/announcements/ann-1" },
    );

/**
 * 中身は、読み直すたびに details を順に返し、最後のものを返し続ける
 */
const respond = ({
    details,
    cancel = async () => createApiResponse(details[0]),
    withdraw = async () => createApiResponse(details[0]),
}: {
    details: AnnouncementDetail[];
    cancel?: () => Promise<unknown>;
    withdraw?: () => Promise<unknown>;
}) => {
    let reads = 0;
    vi.mocked(protectedFetch).mockImplementation((async (url: string, options: ApiClient.ApiRequestInit) => {
        const method = options.method ?? "GET";
        switch (`${method} ${url.split("?")[0]}`) {
            case `GET ${DETAIL_URL}`: {
                const answer = details[Math.min(reads, details.length - 1)];
                reads += 1;
                return createApiResponse(answer);
            }
            case `GET ${DETAIL_URL}/recipients`:
                return createApiResponse({ items: [recipient()], total: 1 });
            case `POST ${DETAIL_URL}/cancel`:
                return cancel();
            case `POST ${DETAIL_URL}/withdraw-notice`:
                return withdraw();
            default:
                throw new Error(`想定していない要求: ${method} ${url}`);
        }
    }) as typeof protectedFetch);
};

const detailReads = () => readRequests(protectedFetch, "GET").filter((request) => request.url === DETAIL_URL).length;

const postUrls = () => readRequests(protectedFetch, "POST").map((request) => request.url);

const infoRows = async () => {
    const table = await screen.findByRole("table", { name: "配信情報" });
    return Object.fromEntries(
        within(table)
            .getAllByRole("row")
            .flatMap((row) => {
                const values = within(row).getAllByRole("cell");
                return within(row)
                    .getAllByRole("rowheader")
                    .map((name, index) => [name.textContent, values[index].textContent]);
            }),
    );
};

const infoLayout = async () => {
    const table = await screen.findByRole("table", { name: "配信情報" });
    return within(table)
        .getAllByRole("row")
        .map((row) =>
            within(row)
                .getAllByRole("rowheader")
                .map((name) => name.textContent),
        );
};

describe("AnnouncementDetailContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    it("中身の枠に作成者と日時と状態と配信対象と条件の値と掲載終了日時と取り下げた日時と管理者を出す", async () => {
        respond({
            details: [
                detail({
                    createdBy: { username: "x", withdrawn: true },
                    noticeWithdrawnAt: "2027-04-02T02:00:00Z",
                    noticeWithdrawnBy: { username: "管理者 B", withdrawn: false },
                }),
            ],
        });
        renderDetail();

        expect(await infoRows()).toEqual({
            ステータス: "配信済み",
            作成者: "(退会済み)",
            作成日時: "2027/03/20 15:02",
            配信開始日時: "2027/03/31 10:01",
            配信方法: "メールとお知らせ",
            種別: "サービス終了のお知らせ",
            配信対象: "条件で絞り込み: 登録日(2027/01/01 より前)",
            重要なお知らせ: "はい",
            掲載終了日時: "2027/06/30 11:15 ・ 2027/04/02 11:00 に 管理者 B が掲載を終了しました",
        });
        // 画面案で決めた並びである
        expect(await infoLayout()).toEqual([
            ["ステータス", "作成者"],
            ["作成日時", "配信開始日時"],
            ["配信方法", "種別"],
            ["配信対象", "重要なお知らせ"],
            ["掲載終了日時"],
        ]);
        const lastRow = within(screen.getByRole("table", { name: "配信情報" }))
            .getAllByRole("row")
            .slice(-1)[0];
        expect(within(lastRow).getByRole("cell")).toHaveAttribute("colspan", "3");
        expect(screen.queryByRole("button", { name: "掲載を終了する" })).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "予約をキャンセル" })).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "この内容で新規作成" })).not.toBeInTheDocument();
    });

    it("狭い画面では、配信情報の同じ中身を同じ順番で1行に1項目ずつ並べる", async () => {
        setNarrow(true);
        respond({ details: [detail()] });
        renderDetail();

        expect(await infoLayout()).toEqual([
            ["ステータス"],
            ["作成者"],
            ["作成日時"],
            ["配信開始日時"],
            ["配信方法"],
            ["種別"],
            ["配信対象"],
            ["重要なお知らせ"],
            ["掲載終了日時"],
        ]);
        expect(await infoRows()).toEqual({
            ステータス: "配信済み",
            作成者: "管理者 A",
            作成日時: "2027/03/20 15:02",
            配信開始日時: "2027/03/31 10:01",
            配信方法: "メールとお知らせ",
            種別: "サービス終了のお知らせ",
            配信対象: "条件で絞り込み: 登録日(2027/01/01 より前)",
            重要なお知らせ: "はい",
            掲載終了日時: "2027/06/30 11:15",
        });
    });

    it.each([
        [
            "予約中で、選んだ利用者に送る送信は、予約日時と退会した人数を出す",
            scheduledDetail({
                audience: {
                    ...detail().audience,
                    type: "selected",
                    selectedUsers: [
                        { id: "u-1", username: "山田 太郎", email: "taro@example.com" },
                        { id: "u-2", username: "佐藤 花子", email: "hanako@example.com" },
                    ],
                    withdrawnSelectedCount: 1,
                },
                mail: { subject: "件名", body: "本文", important: false },
            }),
            {
                ステータス: "予約中",
                予約日時: "2027/03/31 10:00",
                配信対象: "ユーザーを指定: 3 人(うち退会済み 1 人)",
                重要なお知らせ: "いいえ",
            },
        ],
        [
            "全員に送る送信は、全ユーザーを出す",
            detail({ audience: { ...detail().audience, type: "all" } }),
            { 配信対象: "全ユーザー" },
        ],
        [
            "値を持たない条件で絞った送信は、条件の名前だけを出す",
            detail({
                audience: {
                    ...detail().audience,
                    filterKey: "has_resume",
                    filterLabel: "職務経歴書あり",
                    filterValue: "",
                    filterValueLabel: "",
                },
            }),
            { 配信対象: "条件で絞り込み: 職務経歴書あり" },
        ],
    ])("%s", async (_, announcement, expected) => {
        respond({ details: [announcement] });
        renderDetail();

        expect(await infoRows()).toEqual(expect.objectContaining(expected));
    });

    it.each([
        ["メールのみ", detail({ channel: "mail", notice: null }), true, false],
        ["お知らせのみ", detail({ channel: "notice", mail: null }), false, true],
        ["メールとお知らせ", detail(), true, true],
    ])("配信内容の枠に送る手段にある文だけを出す(%s)", async (_, announcement, withMail, withNotice) => {
        respond({ details: [announcement] });
        renderDetail();

        const content = within(await screen.findByRole("heading", { name: "配信内容" }).then((h) => h.parentElement!));
        if (withMail) {
            const mail = content.getByRole("table", { name: "メール" });
            expect(within(mail).getByText("メールの件名")).toBeInTheDocument();
            expect(within(mail).getByText(/メールの本文/)).toBeInTheDocument();
        } else {
            expect(content.queryByRole("table", { name: "メール" })).not.toBeInTheDocument();
        }
        if (withNotice) {
            const notice = content.getByRole("table", { name: "お知らせ" });
            expect(within(notice).getByText("お知らせのタイトル")).toBeInTheDocument();
            expect(within(notice).getByText(/お知らせの本文/)).toBeInTheDocument();
        } else {
            expect(content.queryByRole("table", { name: "お知らせ" })).not.toBeInTheDocument();
        }
        const rows = await infoRows();
        expect("重要なお知らせ" in rows).toBe(withMail);
        expect("掲載終了日時" in rows).toBe(withNotice);
        // 項目が減っても、前から2項目ずつ並べる
        const layout = await infoLayout();
        expect(layout.slice(0, 3)).toEqual([
            ["ステータス", "作成者"],
            ["作成日時", "配信開始日時"],
            ["配信方法", "種別"],
        ]);
        expect(layout.slice(3)).toEqual(
            withMail && withNotice
                ? [["配信対象", "重要なお知らせ"], ["掲載終了日時"]]
                : [["配信対象", withMail ? "重要なお知らせ" : "掲載終了日時"]],
        );
    });

    it("配信成功と配信失敗と確認中と不明と対象外を出す", async () => {
        respond({ details: [detail()] });
        renderDetail();

        const result = within((await screen.findByRole("heading", { name: "配信結果" })).parentElement!);
        const counts = ["配信成功", "配信失敗", "確認中", "不明", "対象外"].map(
            (label) => result.getByText(label).parentElement?.textContent,
        );
        expect(counts).toEqual(["配信成功1,012", "配信失敗31", "確認中5", "不明2", "対象外190"]);
    });

    it("既読の数を出す", async () => {
        respond({ details: [detail()] });
        renderDetail();

        const result = within((await screen.findByRole("heading", { name: "配信結果" })).parentElement!);
        expect(result.getByText("既読").parentElement).toHaveTextContent("既読684");
    });

    it("メールのみの送信の配信結果には既読の数を出さず、お知らせのみの送信にはメールの数を出さない", async () => {
        respond({ details: [detail({ channel: "mail", notice: null })] });
        const { unmount } = renderDetail();
        let result = within((await screen.findByRole("heading", { name: "配信結果" })).parentElement!);
        expect(result.getByText("配信成功")).toBeInTheDocument();
        expect(result.queryByText("既読")).not.toBeInTheDocument();
        unmount();

        respond({ details: [detail({ channel: "notice", mail: null })] });
        renderDetail();
        result = within((await screen.findByRole("heading", { name: "配信結果" })).parentElement!);
        expect(result.getByText("既読")).toBeInTheDocument();
        expect(result.queryByText("配信成功")).not.toBeInTheDocument();
    });

    it("noticeSkippedExpired が真なら案内を出し、掲載を終了するを出さない", async () => {
        respond({ details: [detail({ noticeSkippedExpired: true })] });
        renderDetail();

        expect(
            await screen.findByText("掲載終了日時を過ぎていたため、お知らせは表示していません。"),
        ).toBeInTheDocument();
        const result = within(screen.getByRole("heading", { name: "配信結果" }).parentElement!);
        expect(result.getByText("表示していません")).toBeInTheDocument();
        expect(result.queryByText("既読")).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "掲載を終了する" })).not.toBeInTheDocument();
    });

    it("予約中に予約をキャンセルを出し、尋ねてから取り消し、409 では読み直した状態で文を出し分ける", async () => {
        const cancelled = scheduledDetail({ status: "cancelled", cancelledAt: "2027-03-21T00:00:00Z" });
        respond({ details: [scheduledDetail()], cancel: async () => createApiResponse(cancelled) });
        const { user, queryClient } = renderDetail();
        queryClient.setQueryData([...ANNOUNCEMENT_LIST_QUERY_KEY, 0], { items: [], total: 0 });

        const cancelButton = await screen.findByRole("button", { name: "予約をキャンセル" });
        expect(screen.queryByRole("button", { name: "掲載を終了する" })).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "この内容で新規作成" })).not.toBeInTheDocument();
        await user.click(cancelButton);

        const dialog = await screen.findByRole("dialog");
        expect(within(dialog).getByText("この予約をキャンセルしますか?")).toBeInTheDocument();
        await user.click(within(dialog).getByRole("button", { name: "いいえ" }));
        expect(postUrls()).toEqual([]);

        await user.click(screen.getByRole("button", { name: "予約をキャンセル" }));
        await user.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "はい" }));

        expect(await screen.findByRole("button", { name: "この内容で新規作成" })).toBeInTheDocument();
        expect(postUrls()).toEqual([`${DETAIL_URL}/cancel`]);
        expect((await infoRows())["ステータス"]).toBe("キャンセル済み");
        expect(screen.queryByRole("button", { name: "予約をキャンセル" })).not.toBeInTheDocument();
        expect(useNotificationStore.getState()).toEqual(
            expect.objectContaining({ message: "予約をキャンセルしました。", type: "success" }),
        );
        expect(queryClient.getQueryState([...ANNOUNCEMENT_LIST_QUERY_KEY, 0])?.isInvalidated).toBe(true);
    });

    it.each([
        ["キャンセル済み", "cancelled", "この予約は既にキャンセルされています。"],
        ["配信中", "sending", "この配信は既に開始されているため、キャンセルできません。"],
        ["配信済み", "sent", "この配信は既に開始されているため、キャンセルできません。"],
    ] as const)(
        "予約中に予約をキャンセルを出し、尋ねてから取り消し、409 では読み直した状態で文を出し分ける(読み直すと%s)",
        async (label, status, message) => {
            const reloaded =
                status === "cancelled"
                    ? scheduledDetail({ status })
                    : detail({ status, progress: { done: 1, remaining: 2 } });
            respond({
                details: [scheduledDetail(), reloaded],
                cancel: () => rejectWith(409, { message: "conflict" }),
            });
            const { user } = renderDetail();

            await user.click(await screen.findByRole("button", { name: "予約をキャンセル" }));
            await user.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "はい" }));

            expect(await screen.findByText(message)).toBeInTheDocument();
            expect(detailReads()).toBe(2);
            expect((await infoRows())["ステータス"]).toContain(label);
        },
    );

    it("キャンセル済みにこの内容で新規作成を出し、from 付きの経路に移る", async () => {
        respond({ details: [scheduledDetail({ status: "cancelled" })] });
        const { user } = renderDetail();

        await user.click(await screen.findByRole("button", { name: "この内容で新規作成" }));

        expect(await screen.findByText("新規配信の画面 /admin/announcements/new?from=ann-1")).toBeInTheDocument();
    });

    it("配信中は配信済み N / 残り N を出し、10秒ごとに読み直す", async () => {
        vi.useFakeTimers({ shouldAdvanceTime: true });
        respond({
            details: [
                detail({ status: "sending", finishedAt: null, progress: { done: 820, remaining: 1230 } }),
                detail({ status: "sending", finishedAt: null, progress: { done: 1500, remaining: 550 } }),
                detail(),
            ],
        });
        renderDetail();

        expect(await screen.findByText("配信済み 820 / 残り 1,230")).toBeInTheDocument();
        expect(detailReads()).toBe(1);

        await act(() => vi.advanceTimersByTimeAsync(9_000));
        expect(detailReads()).toBe(1);
        await act(() => vi.advanceTimersByTimeAsync(1_000));
        expect(await screen.findByText("配信済み 1,500 / 残り 550")).toBeInTheDocument();
        expect(detailReads()).toBe(2);

        // 送り終えたら、読み直すのをやめる
        await act(() => vi.advanceTimersByTimeAsync(10_000));
        expect(await screen.findByText("配信済み")).toBeInTheDocument();
        expect(screen.queryByText(/残り/)).not.toBeInTheDocument();
        await act(() => vi.advanceTimersByTimeAsync(30_000));
        expect(detailReads()).toBe(3);
    });

    it("尋ねてから掲載を終了し、409 で文を出して読み直す", async () => {
        const withdrawn = detail({
            noticeWithdrawnAt: "2027-04-02T02:00:00Z",
            noticeWithdrawnBy: { username: "管理者 B", withdrawn: false },
        });
        respond({ details: [detail()], withdraw: async () => createApiResponse(withdrawn) });
        const { user } = renderDetail();

        await user.click(await screen.findByRole("button", { name: "掲載を終了する" }));
        const dialog = await screen.findByRole("dialog");
        await user.click(within(dialog).getByRole("button", { name: "いいえ" }));
        expect(postUrls()).toEqual([]);

        await user.click(screen.getByRole("button", { name: "掲載を終了する" }));
        await user.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "はい" }));

        expect(await screen.findByText(/2027\/04\/02 11:00 に 管理者 B が掲載を終了しました/)).toBeInTheDocument();
        expect(postUrls()).toEqual([`${DETAIL_URL}/withdraw-notice`]);
        expect(screen.queryByRole("button", { name: "掲載を終了する" })).not.toBeInTheDocument();
        expect(useNotificationStore.getState()).toEqual(
            expect.objectContaining({ message: "お知らせの掲載を終了しました。", type: "success" }),
        );
    });

    it("尋ねてから掲載を終了し、409 で文を出して読み直す(409 のとき)", async () => {
        const withdrawn = detail({
            noticeWithdrawnAt: "2027-04-02T02:00:00Z",
            noticeWithdrawnBy: { username: "管理者 C", withdrawn: true },
        });
        respond({ details: [detail(), withdrawn], withdraw: () => rejectWith(409, { message: "conflict" }) });
        const { user } = renderDetail();

        await user.click(await screen.findByRole("button", { name: "掲載を終了する" }));
        await user.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "はい" }));

        expect(await screen.findByText("このお知らせは既に掲載を終了しています。")).toBeInTheDocument();
        expect(await screen.findByText(/2027\/04\/02 11:00 に \(退会済み\) が掲載を終了しました/)).toBeInTheDocument();
        expect(detailReads()).toBe(2);
        expect(screen.queryByRole("button", { name: "掲載を終了する" })).not.toBeInTheDocument();
    });

    it("配信先の枠に宛先の表を出す", async () => {
        respond({ details: [detail()] });
        renderDetail();

        const table = await screen.findByRole("table", { name: "配信先" });
        expect(within(table).getByText("山田 太郎")).toBeInTheDocument();
    });

    it("お知らせを出していない予約中と配信前の送信には、掲載を終了するを出さない", async () => {
        respond({ details: [scheduledDetail()] });
        renderDetail();

        expect(await screen.findByRole("button", { name: "予約をキャンセル" })).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "掲載を終了する" })).not.toBeInTheDocument();
    });
});
