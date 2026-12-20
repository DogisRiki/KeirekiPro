import { screen, within } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AnnouncementComposeContainer, PlaceholderHint, useAnnouncementDraftStore } from "@/features/admin";
import { protectedFetch } from "@/lib/apiClient";
import { readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { createComposeResponder, rejectWith400 } from "./composeTestData";

describe("PlaceholderHint", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useAnnouncementDraftStore.getState().resetDraft();
        vi.mocked(protectedFetch).mockReset();
    });

    it("カタログの差し込みの項目と書き方を出す", () => {
        renderWithProviders(
            <PlaceholderHint
                placeholders={[
                    { key: "ユーザー名", label: "ユーザー名", description: "名前", fallback: "ご利用者" },
                    { key: "登録日", label: "登録した日", description: "登録日", fallback: "不明" },
                ]}
            />,
        );

        const hint = screen.getByRole("alert");
        expect(hint).toHaveTextContent(
            "差し込み項目: {{ユーザー名}} ユーザー名(未設定の場合は「ご利用者」)、{{登録日}} 登録した日(未設定の場合は「不明」)",
        );
        // 差し込みの文字列の書き方は太字で出す
        expect(within(hint).getByText("{{ユーザー名}}").tagName).toBe("STRONG");
        expect(within(hint).getByText("{{登録日}}").tagName).toBe("STRONG");
    });

    it("差し込める項目が無いときは案内を出さない", () => {
        const { container } = renderWithProviders(<PlaceholderHint placeholders={[]} />);

        expect(container).toBeEmptyDOMElement();
    });

    it("使えない差し込みの文字列の 400 の文を出す", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createComposeResponder({
                preview: () =>
                    rejectWith400({
                        "mail.subject": ["使用できない差し込み項目があります: {{名前}}"],
                        "notice.body": ["使用できない差し込み項目があります: {{会社}}、{{部署}}"],
                    }),
            }) as typeof protectedFetch,
        );
        useAnnouncementDraftStore.getState().replaceDraft({
            channel: "both",
            audienceType: "all",
            purpose: "SERVICE_END",
            subject: "{{名前}} 様へ",
            body: "本文",
            noticeTitle: "題名",
            noticeBody: "{{会社}} {{部署}}",
            noticeTitleTouched: true,
            noticeBodyTouched: true,
            displayUntil: "2099-12-31",
        });
        const { user } = renderWithProviders(
            <Routes>
                <Route path="/new" element={<AnnouncementComposeContainer />} />
            </Routes>,
            { route: "/new" },
        );

        await user.click(await screen.findByRole("button", { name: "確認画面へ" }));

        // 送らずに、使えない差し込みの文字列を、書いた欄の下に出す
        const subject = screen.getByRole("textbox", { name: "件名" });
        expect(await screen.findByText("使用できない差し込み項目があります: {{名前}}")).toBeInTheDocument();
        expect(subject).toHaveAccessibleDescription("使用できない差し込み項目があります: {{名前}}");
        const noticeBody = screen.getAllByRole("textbox", { name: "本文" })[1];
        expect(noticeBody).toHaveAccessibleDescription("使用できない差し込み項目があります: {{会社}}、{{部署}}");
        expect(readRequests(protectedFetch, "POST")).toHaveLength(1);
    });
});
