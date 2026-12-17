import { screen, within } from "@testing-library/react";
import { Route, Routes, useParams } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AnnouncementConfirmContainer, useAnnouncementDraftStore } from "@/features/admin";
import { protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { template } from "./composeTestData";
import { createConfirmResponder, editedTemplateDraft, loginAdmin, rejectWith } from "./confirmTestData";

/** 送った記録の中身の画面の代わり */
const DetailStub = () => <div>配信詳細 {useParams().id}</div>;

const renderConfirm = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/announcements/confirm" element={<AnnouncementConfirmContainer />} />
            <Route path="/admin/announcements/:id" element={<DetailStub />} />
        </Routes>,
        { route: "/admin/announcements/confirm" },
    );

/** テンプレートを保存する要求 */
const templateRequests = () =>
    [...readRequests(protectedFetch, "POST"), ...readRequests(protectedFetch, "PUT")].filter((request) =>
        request.url.startsWith("/api/admin/announcement-templates"),
    );

/** テンプレートから入れた文を書き換えた書きかけで、配信するを押して、保存のしかたを尋ねる画面を開く */
const confirmEditedTemplate = async () => {
    useAnnouncementDraftStore.getState().replaceDraft(editedTemplateDraft);
    const rendered = renderConfirm();
    await rendered.user.click(await screen.findByRole("button", { name: "配信する" }));
    return { ...rendered, dialog: await screen.findByRole("dialog", { name: "テンプレートの保存" }) };
};

/** 保存するテンプレートの中身(書き換えたあとの件名と本文と重要な連絡) */
const editedContent = {
    subject: editedTemplateDraft.subject,
    body: editedTemplateDraft.body,
    important: editedTemplateDraft.important,
};

describe("TemplateSaveDialog", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useAnnouncementDraftStore.getState().resetDraft();
        loginAdmin();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(createConfirmResponder() as typeof protectedFetch);
    });

    it.each([
        [
            "上書き保存",
            [
                {
                    url: `/api/admin/announcement-templates/${template.id}`,
                    method: "PUT",
                    body: { name: template.name, ...editedContent },
                },
            ],
        ],
        [
            "新しいテンプレートとして保存",
            [
                {
                    url: "/api/admin/announcement-templates",
                    method: "POST",
                    body: { name: "新しい名前", ...editedContent },
                },
            ],
        ],
        ["保存しない", []],
    ] as const)(
        "テンプレートから入れた文を書き換えて確定すると尋ね、%s を選んでも配信詳細に移る",
        async (choice, expected) => {
            const { user, dialog } = await confirmEditedTemplate();

            // 尋ねる前に送信は確定している
            expect(
                readRequests(protectedFetch, "POST").filter((r) => r.url === "/api/admin/announcements"),
            ).toHaveLength(1);
            expect(
                within(dialog).getByText(/テンプレート「サービス終了のお知らせ\(重要\)」の内容が変更されています。/),
            ).toBeInTheDocument();
            expect(
                within(dialog).getByText("※配信は、保存するかどうかにかかわらず確定しています。"),
            ).toBeInTheDocument();
            expect(within(dialog).getByRole("radio", { name: "上書き保存" })).toBeChecked();

            if (choice === "保存しない") {
                await user.click(within(dialog).getByRole("button", { name: "保存しない" }));
            } else {
                await user.click(within(dialog).getByRole("radio", { name: choice }));
                if (choice === "新しいテンプレートとして保存") {
                    const nameField = within(dialog).getByRole("textbox", { name: "テンプレート名" });
                    // 名前の欄は元の名前で始まる
                    expect(nameField).toHaveValue(template.name);
                    await user.clear(nameField);
                    await user.type(nameField, "新しい名前");
                }
                await user.click(within(dialog).getByRole("button", { name: "保存" }));
            }

            expect(await screen.findByText("配信詳細 ann-9")).toBeInTheDocument();
            expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
            expect(templateRequests().map(({ url, method, body }) => ({ url, method, body }))).toEqual(expected);
        },
    );

    it("同じ名前の 400 では閉じずに欄の下に文を出す", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createConfirmResponder({
                saveTemplate: () =>
                    rejectWith(400, {
                        message: "入力エラーがあります。",
                        errors: { name: ["同じ名前のテンプレートが既に存在します。"] },
                    }),
            }) as typeof protectedFetch,
        );
        const { user, dialog } = await confirmEditedTemplate();

        await user.click(within(dialog).getByRole("radio", { name: "新しいテンプレートとして保存" }));
        await user.click(within(dialog).getByRole("button", { name: "保存" }));

        const nameField = within(dialog).getByRole("textbox", { name: "テンプレート名" });
        expect(await within(dialog).findByText("同じ名前のテンプレートが既に存在します。")).toBeInTheDocument();
        expect(nameField).toHaveAccessibleDescription("同じ名前のテンプレートが既に存在します。");
        expect(screen.getByRole("dialog", { name: "テンプレートの保存" })).toBeInTheDocument();
        expect(screen.queryByText("配信詳細 ann-9")).not.toBeInTheDocument();
    });

    it.each([
        [
            "400",
            () =>
                rejectWith(400, {
                    message: "入力エラーがあります。",
                    errors: { subject: ["件名は100文字以内で入力してください。"] },
                }),
            "件名は100文字以内で入力してください。",
        ],
        [
            "404",
            () => rejectWith(404, { message: "テンプレートが見つかりません。", errors: {} }),
            "テンプレートが見つかりません。",
        ],
        ["500", () => rejectWith(500, {}), "システムエラーが発生しました。時間をおいて再度お試しください。"],
    ] as const)(
        "上書き保存が %s で失敗したときは、保存できなかった理由を知らせて配信詳細に移る",
        async (_, saveTemplate, reason) => {
            vi.mocked(protectedFetch).mockImplementation(
                createConfirmResponder({ saveTemplate }) as typeof protectedFetch,
            );
            const { user, dialog } = await confirmEditedTemplate();

            await user.click(within(dialog).getByRole("button", { name: "保存" }));

            expect(await screen.findByText("配信詳細 ann-9")).toBeInTheDocument();
            expect(useNotificationStore.getState()).toEqual(
                expect.objectContaining({
                    message: `配信は確定しました。テンプレートは保存できませんでした: ${reason}`,
                    type: "error",
                }),
            );
        },
    );
});
