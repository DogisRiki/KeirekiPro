import { act, fireEvent, screen, within } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AudienceSelector, useAnnouncementDraftStore } from "@/features/admin";
import { protectedFetch } from "@/lib/apiClient";
import { readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { createComposeResponder } from "./composeTestData";

/** 利用者を探した要求の、探す文字 */
const searchQueries = () =>
    readRequests(protectedFetch, "GET")
        .filter((request) => request.url.startsWith("/api/admin/users?"))
        .map((request) => new URL(request.url, "http://localhost").searchParams.get("query"));

describe("UserSearchField", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useAnnouncementDraftStore.getState().resetDraft();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(createComposeResponder() as typeof protectedFetch);
    });

    it("入れ終えて300ミリ秒後に探し、候補にユーザー名とメールアドレスと登録日を出し、押すと表に足す", async () => {
        // 山口 さくら はもう選んでいるので、候補に出さない
        useAnnouncementDraftStore.getState().replaceDraft({
            audienceType: "selected",
            selectedUsers: [{ id: "u-2", username: "山口 さくら", email: "sakura@example.com" }],
        });
        const { user } = renderWithProviders(<AudienceSelector filters={[]} />);
        const input = screen.getByRole("combobox", { name: "ユーザー" });

        vi.useFakeTimers();
        try {
            const advance = (ms: number) => {
                act(() => {
                    vi.advanceTimersByTime(ms);
                });
            };
            fireEvent.change(input, { target: { value: "山" } });
            advance(299);
            expect(searchQueries()).toEqual([]);

            // 待つ間に入れ直すと待ち直し、最後の文字で探す
            fireEvent.change(input, { target: { value: "山本" } });
            advance(299);
            fireEvent.change(input, { target: { value: "山" } });
            advance(299);
            expect(searchQueries()).toEqual([]);
            advance(1);
            expect(searchQueries()).toEqual(["山"]);
        } finally {
            vi.useRealTimers();
        }

        const option = await screen.findByRole("option", { name: /山本 直樹/ });
        expect(option).toHaveTextContent("naoki@example.com");
        expect(option).toHaveTextContent("登録日 2026/04/12");
        expect(screen.getAllByRole("option")).toHaveLength(1);

        await user.click(option);

        const table = screen.getByRole("table", { name: "選択したユーザー" });
        const rows = within(table).getAllByRole("row");
        expect(rows.map((row) => row.textContent)).toEqual([
            "山口 さくらsakura@example.com",
            "山本 直樹naoki@example.com",
        ]);
        expect(useAnnouncementDraftStore.getState().draft.selectedUsers).toEqual([
            { id: "u-2", username: "山口 さくら", email: "sakura@example.com" },
            { id: "u-1", username: "山本 直樹", email: "naoki@example.com" },
        ]);
        // 押したあとは欄を空にする
        expect(input).toHaveValue("");
    });

    it("空白だけのあいだは探さない", async () => {
        useAnnouncementDraftStore.getState().replaceDraft({ audienceType: "selected" });
        const { user } = renderWithProviders(<AudienceSelector filters={[]} />);

        await user.type(screen.getByRole("combobox", { name: "ユーザー" }), "   ");
        await new Promise((resolve) => setTimeout(resolve, 350));

        expect(searchQueries()).toEqual([]);
        expect(screen.getByText("ユーザー名かメールアドレスを入力してください")).toBeInTheDocument();
    });
});
