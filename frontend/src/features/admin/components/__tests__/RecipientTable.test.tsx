import { screen, within } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { RecipientTable } from "@/features/admin";
import type { AnnouncementRecipientListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { setNarrow } from "./adminRoleTestData";
import { recipient } from "./historyTestData";

const respondPages = (pages: Record<number, AnnouncementRecipientListResponse>) => {
    vi.mocked(protectedFetch).mockImplementation((async (url: string) => {
        const page = Number(new URL(url, "http://localhost").searchParams.get("page"));
        return createApiResponse(pages[page] ?? { items: [], total: 0 });
    }) as typeof protectedFetch);
};

/** 表の行(見出しの行を除く)の、セルの文の一覧 */
const rowTexts = () =>
    within(screen.getByRole("table", { name: "配信先" }))
        .getAllByRole("row")
        .slice(1)
        .map((row) =>
            within(row)
                .getAllByRole("cell")
                .map((cell) => cell.textContent),
        );

describe("RecipientTable", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("ユーザー名とメールアドレスと配信結果と対象外の理由を20件ずつ出し、退会した宛先は(退会済み)と - を出す", async () => {
        const firstPage = [
            recipient(),
            recipient({ username: "佐藤 花子", email: "hanako@example.com", mailStatus: "failed" }),
            recipient({
                username: "鈴木 一郎",
                email: null,
                mailStatus: "not_sent",
                notSentReason: "no_verified_email",
            }),
            recipient({
                username: "高橋 次郎",
                email: "jiro@example.com",
                mailStatus: "not_sent",
                notSentReason: "opted_out",
            }),
            recipient({ username: "伊藤 三郎", mailStatus: "not_sent", notSentReason: "suppressed" }),
            recipient({ username: null, email: null, withdrawn: true, mailStatus: "unknown" }),
            recipient({
                username: null,
                email: null,
                withdrawn: true,
                mailStatus: "not_sent",
                notSentReason: "withdrawn",
            }),
            recipient({ username: "渡辺 四郎", mailStatus: "queued" }),
            recipient({ username: "山本 五郎", mailStatus: "sending" }),
            recipient({ username: "中村 六郎", mailStatus: "pending" }),
            ...Array.from({ length: 10 }, (_, i) => recipient({ username: `利用者 ${i}` })),
        ];
        respondPages({
            0: { items: firstPage, total: 21 },
            1: { items: [recipient({ username: "最後の宛先" })], total: 21 },
        });
        const { user } = renderWithProviders(<RecipientTable announcementId="ann-1" />);

        expect(await screen.findByRole("table", { name: "配信先" })).toBeInTheDocument();
        expect(rowTexts()).toHaveLength(20);
        expect(rowTexts().slice(0, 10)).toEqual([
            ["山田 太郎", "taro@example.com", "配信成功", ""],
            ["佐藤 花子", "hanako@example.com", "配信失敗", ""],
            ["鈴木 一郎", "-", "対象外", "メールアドレス未確認"],
            ["高橋 次郎", "jiro@example.com", "対象外", "メール受信停止中"],
            ["伊藤 三郎", "taro@example.com", "対象外", "配信不可アドレス"],
            ["(退会済み)", "-", "不明", ""],
            ["(退会済み)", "-", "対象外", "退会済み"],
            ["渡辺 四郎", "taro@example.com", "確認中", ""],
            ["山本 五郎", "taro@example.com", "確認中", ""],
            ["中村 六郎", "taro@example.com", "確認中", ""],
        ]);
        expect(screen.getByText("全 21 件中 1〜20 件を表示")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("最後の宛先")).toBeInTheDocument();
        expect(rowTexts()).toHaveLength(1);
        expect(readRequests(protectedFetch, "GET").map((request) => request.url)).toEqual([
            "/api/admin/announcements/ann-1/recipients?page=0&size=20",
            "/api/admin/announcements/ann-1/recipients?page=1&size=20",
        ]);
    });

    it("狭い画面では、同じ中身を1件ずつ縦に並べ、対象外の理由は理由がある宛先にだけ出し、次のページを開ける", async () => {
        setNarrow(true);
        respondPages({
            0: {
                items: [
                    recipient(),
                    recipient({
                        username: "鈴木 一郎",
                        email: null,
                        mailStatus: "not_sent",
                        notSentReason: "no_verified_email",
                    }),
                    recipient({ username: null, email: null, withdrawn: true, mailStatus: "unknown" }),
                    recipient({ username: "佐藤 花子", email: "hanako@example.com", mailStatus: null }),
                ],
                total: 21,
            },
            1: { items: [recipient({ username: "最後の宛先" })], total: 21 },
        });
        const { user } = renderWithProviders(<RecipientTable announcementId="ann-1" />);

        const itemTexts = async () =>
            within(await screen.findByRole("list", { name: "配信先" }))
                .getAllByRole("listitem")
                .map((item) => item.textContent);
        expect(await itemTexts()).toEqual([
            "山田 太郎taro@example.com配信結果配信成功",
            "鈴木 一郎-配信結果対象外対象外の理由メールアドレス未確認",
            "(退会済み)-配信結果不明",
            "佐藤 花子hanako@example.com配信結果-",
        ]);
        expect(screen.queryByRole("table")).not.toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "2ページ目へ" }));

        expect(await screen.findByText("最後の宛先")).toBeInTheDocument();
        expect(await itemTexts()).toEqual(["最後の宛先taro@example.com配信結果配信成功"]);
    });

    it("お知らせだけの送信では、配信結果に - を出す", async () => {
        respondPages({ 0: { items: [recipient({ mailStatus: null })], total: 1 } });
        renderWithProviders(<RecipientTable announcementId="ann-1" />);

        expect(await screen.findByRole("table", { name: "配信先" })).toBeInTheDocument();
        expect(rowTexts()).toEqual([["山田 太郎", "taro@example.com", "-", ""]]);
        expect(screen.queryByRole("navigation")).not.toBeInTheDocument();
    });
});
