import { screen, waitFor, within } from "@testing-library/react";
import { Link, Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AnnouncementComposeContainer, useAnnouncementDraftStore } from "@/features/admin";
import type { AnnouncementDraft } from "@/features/admin";
import type { AnnouncementCatalogResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { catalog, createComposeResponder, filterCatalog, isUndeliverableCountRequest } from "./composeTestData";

const renderCompose = (catalogResponse: AnnouncementCatalogResponse = catalog) => {
    vi.mocked(protectedFetch).mockImplementation(createComposeResponder({ catalogResponse }) as typeof protectedFetch);
    return renderWithProviders(
        <Routes>
            <Route path="/admin/announcements/new" element={<AnnouncementComposeContainer />} />
            <Route
                path="/admin/announcements/confirm"
                element={
                    <div>
                        確認する画面
                        <Link to="/admin/announcements/new">戻る</Link>
                    </div>
                }
            />
        </Routes>,
        { route: "/admin/announcements/new" },
    );
};

/** 確認画面へ進める書きかけ(メールのみ、配信対象は未選択) */
const mailDraft: Partial<AnnouncementDraft> = {
    channel: "mail",
    purpose: "SERVICE_END",
    subject: "件名",
    body: "本文",
};

/** 「確認画面へ」で送った、送る前の人数の要求。メールを送れない人数を数える要求は除く */
const confirmRequests = () =>
    readRequests(protectedFetch, "POST").filter((request) => !isUndeliverableCountRequest(request.body));

const clickConfirm = async (user: ReturnType<typeof renderCompose>["user"]) => {
    await user.click(screen.getByRole("button", { name: "確認画面へ" }));
};

const choose = async (user: ReturnType<typeof renderCompose>["user"], field: string, option: string) => {
    await user.click(screen.getByRole("combobox", { name: field }));
    await user.click(await screen.findByRole("option", { name: option }));
};

describe("AudienceSelector", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useAnnouncementDraftStore.getState().resetDraft();
        vi.mocked(protectedFetch).mockReset();
    });

    it("開いたときに配信対象を選んでいない", async () => {
        renderCompose(filterCatalog);

        const audience = await screen.findByRole("radiogroup", { name: "配信対象" });
        for (const label of ["全ユーザー", "ユーザーを指定", "条件で絞り込み"]) {
            expect(within(audience).getByRole("radio", { name: label })).not.toBeChecked();
        }
        expect(screen.queryByRole("combobox", { name: "ユーザー" })).not.toBeInTheDocument();
        expect(screen.queryByRole("combobox", { name: "絞り込み条件" })).not.toBeInTheDocument();
    });

    it("配信対象を選ぶまで確認画面へ進めない", async () => {
        useAnnouncementDraftStore.getState().replaceDraft(mailDraft);
        const { user } = renderCompose(filterCatalog);

        const audience = await screen.findByRole("radiogroup", { name: "配信対象" });
        await clickConfirm(user);
        expect(
            within(audience.parentElement as HTMLElement).getByText("配信先を選択してください。"),
        ).toBeInTheDocument();

        await user.click(screen.getByRole("radio", { name: "ユーザーを指定" }));
        await clickConfirm(user);
        expect(screen.getByText("配信するユーザーを1人以上選択してください。")).toBeInTheDocument();
        expect(screen.queryByText("配信先を選択してください。")).not.toBeInTheDocument();

        await user.click(screen.getByRole("radio", { name: "条件で絞り込み" }));
        await clickConfirm(user);
        expect(screen.getByText("絞り込み条件を選択してください。")).toBeInTheDocument();
        await choose(user, "絞り込み条件", "職務経歴書");
        await clickConfirm(user);
        expect(screen.getByText("絞り込み条件の値を選択してください。")).toBeInTheDocument();
        expect(confirmRequests()).toEqual([]);
        expect(screen.queryByText("確認する画面")).not.toBeInTheDocument();

        await choose(user, "条件の値", "1件以上持っている");
        await clickConfirm(user);

        expect(await screen.findByText("確認する画面")).toBeInTheDocument();
        expect(confirmRequests()).toEqual([
            expect.objectContaining({
                url: "/api/admin/announcements/preview",
                body: expect.objectContaining({
                    audience: { type: "filter", filterKey: "resume_count", filterValue: "has" },
                }),
            }),
        ]);
    });

    it("確認画面から戻ると選んだ配信方法と配信対象と利用者と条件を残す", async () => {
        useAnnouncementDraftStore.getState().replaceDraft({ ...mailDraft, channel: null });
        const { user } = renderCompose(filterCatalog);

        await user.click(await screen.findByRole("radio", { name: "メールのみ" }));
        await user.click(screen.getByRole("radio", { name: "ユーザーを指定" }));
        await user.type(screen.getByRole("combobox", { name: "ユーザー" }), "山");
        await user.click(await screen.findByRole("option", { name: /山本 直樹/ }));
        await user.click(screen.getByRole("radio", { name: "条件で絞り込み" }));
        await choose(user, "絞り込み条件", "職務経歴書");
        await choose(user, "条件の値", "1件も持っていない");
        await clickConfirm(user);

        await user.click(await screen.findByRole("link", { name: "戻る" }));

        expect(await screen.findByRole("radio", { name: "メールのみ" })).toBeChecked();
        expect(screen.getByRole("radio", { name: "条件で絞り込み" })).toBeChecked();
        expect(screen.getByRole("combobox", { name: "絞り込み条件" })).toHaveTextContent("職務経歴書");
        expect(screen.getByRole("combobox", { name: "条件の値" })).toHaveTextContent("1件も持っていない");
        await user.click(screen.getByRole("radio", { name: "ユーザーを指定" }));
        expect(screen.getByRole("table", { name: "選択したユーザー" })).toHaveTextContent("山本 直樹");
    });

    it("表の × で選んだ利用者を外し、すべて外すで表を消す", async () => {
        useAnnouncementDraftStore.getState().replaceDraft(mailDraft);
        const { user } = renderCompose();

        await user.click(await screen.findByRole("radio", { name: "ユーザーを指定" }));
        await user.type(screen.getByRole("combobox", { name: "ユーザー" }), "山");
        await user.click(await screen.findByRole("option", { name: /山本 直樹/ }));
        await user.type(screen.getByRole("combobox", { name: "ユーザー" }), "山");
        await user.click(await screen.findByRole("option", { name: /山口 さくら/ }));
        expect(screen.getByText("2 人を選択中")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "山本 直樹 を外す" }));
        const table = screen.getByRole("table", { name: "選択したユーザー" });
        expect(table).not.toHaveTextContent("山本 直樹");
        expect(table).toHaveTextContent("山口 さくら");
        expect(useAnnouncementDraftStore.getState().draft.selectedUsers.map((u) => u.id)).toEqual(["u-2"]);

        await user.click(screen.getByRole("button", { name: "すべて外す" }));
        expect(screen.queryByRole("table", { name: "選択したユーザー" })).not.toBeInTheDocument();
        expect(useAnnouncementDraftStore.getState().draft.selectedUsers).toEqual([]);
    });

    it("カタログの条件を選択肢に出す", async () => {
        useAnnouncementDraftStore.getState().replaceDraft({ audienceType: "filter" });
        const { user } = renderCompose(filterCatalog);

        await user.click(await screen.findByRole("combobox", { name: "絞り込み条件" }));
        const options = await screen.findAllByRole("option");
        expect(options.map((option) => option.textContent)).toEqual([
            "職務経歴書",
            "登録日がこの日より前",
            "メールアドレス未確認",
        ]);
    });

    describe("条件の値", () => {
        beforeEach(() => {
            useAnnouncementDraftStore.getState().replaceDraft({ ...mailDraft, audienceType: "filter" });
        });

        it("選択肢の条件では選択肢から選ばせ、別の条件に替えると選んだ値を消す", async () => {
            const { user } = renderCompose(filterCatalog);

            await screen.findByRole("combobox", { name: "絞り込み条件" });
            await choose(user, "絞り込み条件", "職務経歴書");
            await user.click(screen.getByRole("combobox", { name: "条件の値" }));
            const choices = await screen.findAllByRole("option");
            expect(choices.map((option) => option.textContent)).toEqual(["1件以上持っている", "1件も持っていない"]);
            await user.click(choices[0]);
            expect(useAnnouncementDraftStore.getState().draft.filterValue).toBe("has");

            await choose(user, "絞り込み条件", "登録日がこの日より前");
            expect(useAnnouncementDraftStore.getState().draft.filterValue).toBe("");
            expect(screen.queryByRole("combobox", { name: "条件の値" })).not.toBeInTheDocument();
            expect(screen.getByRole("group", { name: "条件の値" })).toBeInTheDocument();
        });

        it("日付の条件では選んだ日付を送り、確認画面から戻って値のない条件に替えると欄を出さない", async () => {
            // タイマーも差し替えると、画面の操作のたびに待ちが増え、全体のテストの中で時間の上限を超えることがある
            vi.useFakeTimers({ toFake: ["Date"], now: new Date("2027-03-10T01:00:00Z") });
            try {
                useAnnouncementDraftStore.getState().updateDraft({ filterKey: "registered_before" });
                const { user } = renderCompose(filterCatalog);

                await user.click(await screen.findByRole("group", { name: "条件の値" }));
                await user.click(await screen.findByRole("gridcell", { name: "5" }));
                await waitFor(() => expect(useAnnouncementDraftStore.getState().draft.filterValue).toBe("2027-03-05"));
                await clickConfirm(user);
                expect(await screen.findByText("確認する画面")).toBeInTheDocument();
                expect(confirmRequests()[0].body).toMatchObject({
                    audience: { type: "filter", filterKey: "registered_before", filterValue: "2027-03-05" },
                });

                await user.click(screen.getByRole("link", { name: "戻る" }));
                await choose(user, "絞り込み条件", "メールアドレス未確認");
                expect(screen.queryByRole("combobox", { name: "条件の値" })).not.toBeInTheDocument();
                expect(screen.queryByRole("group", { name: "条件の値" })).not.toBeInTheDocument();
            } finally {
                vi.useRealTimers();
            }
        });
    });
});
