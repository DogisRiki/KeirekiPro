import { screen, waitFor, within } from "@testing-library/react";
import { Link, Route, Routes, useNavigate } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import {
    ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY,
    ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY,
    TemplateEditContainer,
    announcementTemplateQueryKey,
} from "@/features/admin";
import type { ApiRequestInit } from "@/lib/apiClient";
import { protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { catalog, template } from "./composeTestData";
import { rejectWith } from "./confirmTestData";

const renderEdit = (route: string) =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/templates" element={<div>テンプレートの一覧の画面</div>} />
            <Route path="/admin/templates/new" element={<TemplateEditContainer />} />
            <Route path="/admin/templates/:id" element={<TemplateEditContainer />} />
        </Routes>,
        { route },
    );

/** 履歴を1つ戻るボタン。ブラウザの戻るの代わり */
const HistoryBack = () => {
    const navigate = useNavigate();
    return <button onClick={() => navigate(-1)}>履歴を戻る</button>;
};

/** 管理の画面から一覧を開き、一覧から編集の画面へ移れるようにして描く */
const renderFromList = () =>
    renderWithProviders(
        <Routes>
            <Route
                path="/admin"
                element={
                    <>
                        <div>管理の画面</div>
                        <Link to="/admin/templates">一覧へ</Link>
                    </>
                }
            />
            <Route
                path="/admin/templates"
                element={
                    <>
                        <div>テンプレートの一覧の画面</div>
                        <Link to={`/admin/templates/${template.id}`}>編集へ</Link>
                        <HistoryBack />
                    </>
                }
            />
            <Route path="/admin/templates/:id" element={<TemplateEditContainer />} />
        </Routes>,
        { route: "/admin" },
    );

type Handler = () => Promise<unknown>;

/** 編集の画面が送る要求に、宛先ごとの答えを返す。保存と削除の答えは差し替えられるようにする */
const respond = ({
    save = async () => createApiResponse(template),
    remove = async () => createApiResponse(undefined, 204),
}: { save?: Handler; remove?: Handler } = {}) => {
    vi.mocked(protectedFetch).mockImplementation((async (url: string, options: ApiRequestInit) => {
        const method = options.method ?? "GET";
        switch (`${method} ${url}`) {
            case "GET /api/admin/announcement-catalog":
                return createApiResponse(catalog);
            case `GET /api/admin/announcement-templates/${template.id}`:
                return createApiResponse(template);
            case "POST /api/admin/announcement-templates":
            case `PUT /api/admin/announcement-templates/${template.id}`:
                return save();
            case `DELETE /api/admin/announcement-templates/${template.id}`:
                return remove();
            default:
                throw new Error(`想定していない要求: ${method} ${url}`);
        }
    }) as typeof protectedFetch);
};

/** テンプレートを変える要求(読むほかの要求) */
const changeRequests = () =>
    ["POST", "PUT", "DELETE"]
        .flatMap((method) => readRequests(protectedFetch, method))
        .map(({ url, method, body }) => ({ url, method, body }));

const nameField = () => screen.getByRole("textbox", { name: "テンプレート名" });

describe("TemplateEditContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        respond();
    });

    it("作り、直し、名前の文字数と上限の50を出す", async () => {
        // 新しく作る
        const created = renderEdit("/admin/templates/new");
        expect(await screen.findByText("テンプレートの新規作成")).toBeInTheDocument();
        expect(nameField()).toHaveValue("");
        // 新しく作るときは、テンプレートの中身を読まない
        expect(readRequests(protectedFetch, "GET").map((request) => request.url)).toEqual([
            "/api/admin/announcement-catalog",
        ]);
        expect(screen.getByText("0 / 50")).toBeInTheDocument();
        // 消すものが無いので、削除は出さない
        expect(screen.queryByRole("button", { name: "削除" })).not.toBeInTheDocument();

        // 名前の文字数は、絵文字も1文字と数える。Enter を押しても名前に改行は入らない
        await created.user.type(nameField(), "お知らせ{Enter}😀");
        expect(screen.getByText("5 / 50")).toBeInTheDocument();
        expect(nameField()).not.toHaveAttribute("aria-invalid", "true");
        await created.user.type(screen.getByRole("textbox", { name: "件名" }), "件名です");
        await created.user.type(screen.getByRole("textbox", { name: "本文" }), "本文です");
        await created.user.click(screen.getByRole("checkbox", { name: "重要なお知らせとして配信する" }));
        expect(screen.getByText("※メールの受信を停止しているユーザーにも配信されます。")).toBeInTheDocument();
        await created.user.click(screen.getByRole("button", { name: "保存" }));

        expect(await screen.findByText("テンプレートの一覧の画面")).toBeInTheDocument();
        expect(changeRequests()).toEqual([
            {
                url: "/api/admin/announcement-templates",
                method: "POST",
                body: { name: "お知らせ😀", subject: "件名です", body: "本文です", important: true },
            },
        ]);
        expect(useNotificationStore.getState()).toMatchObject({
            message: "テンプレートを保存しました。",
            type: "success",
        });
        created.unmount();
        vi.mocked(protectedFetch).mockClear();

        // 直す
        const edited = renderEdit(`/admin/templates/${template.id}`);
        // 中身を読み終えるまでは、欄を出さずに読み込み中を出す
        expect(screen.getByRole("progressbar")).toBeInTheDocument();
        expect(screen.queryByRole("textbox")).not.toBeInTheDocument();
        edited.queryClient.setQueryData([...ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY, 0], { items: [], total: 0 });
        edited.queryClient.setQueryData(ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY, []);
        expect(await screen.findByText("テンプレートの編集")).toBeInTheDocument();
        expect(nameField()).toHaveValue(template.name);
        expect(screen.getByRole("textbox", { name: "件名" })).toHaveValue(template.subject);
        expect(screen.getByRole("textbox", { name: "本文" })).toHaveValue(template.body);
        expect(screen.getByRole("checkbox", { name: "重要なお知らせとして配信する" })).toBeChecked();
        expect(screen.getByText(`${Array.from(template.name).length} / 50`)).toBeInTheDocument();

        // 50文字までは誤りにせず、51文字で誤りの色にする
        await edited.user.clear(nameField());
        await edited.user.type(nameField(), "あ".repeat(50));
        expect(screen.getByText("50 / 50")).toBeInTheDocument();
        expect(nameField()).not.toHaveAttribute("aria-invalid", "true");
        await edited.user.type(nameField(), "い");
        expect(screen.getByText("51 / 50")).toBeInTheDocument();
        expect(nameField()).toHaveAttribute("aria-invalid", "true");
        await edited.user.clear(nameField());
        await edited.user.type(nameField(), "直した名前");
        await edited.user.click(screen.getByRole("checkbox", { name: "重要なお知らせとして配信する" }));
        await edited.user.click(screen.getByRole("button", { name: "保存" }));

        expect(await screen.findByText("テンプレートの一覧の画面")).toBeInTheDocument();
        expect(changeRequests()).toEqual([
            {
                url: `/api/admin/announcement-templates/${template.id}`,
                method: "PUT",
                body: { name: "直した名前", subject: template.subject, body: template.body, important: false },
            },
        ]);
        // 一覧と送る画面の選択肢は古いものとして扱い、開いていたこのテンプレートの中身は読み直す
        expect(edited.queryClient.getQueryState([...ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY, 0])?.isInvalidated).toBe(
            true,
        );
        expect(edited.queryClient.getQueryState(ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY)?.isInvalidated).toBe(true);
        expect(
            readRequests(protectedFetch, "GET").filter(
                (request) => request.url === `/api/admin/announcement-templates/${template.id}`,
            ),
        ).toHaveLength(2);
    });

    it("同じ名前の 400 の文を名前の欄の下に出す", async () => {
        respond({
            save: () =>
                rejectWith(400, {
                    message: "入力内容に誤りがあります。",
                    errors: { name: ["同じ名前のテンプレートが既に存在します。"] },
                }),
        });
        const { user } = renderEdit(`/admin/templates/${template.id}`);
        await screen.findByText("テンプレートの編集");

        await user.click(screen.getByRole("button", { name: "保存" }));

        expect(await screen.findByText("同じ名前のテンプレートが既に存在します。")).toBeInTheDocument();
        expect(nameField()).toHaveAttribute("aria-invalid", "true");
        expect(nameField()).toHaveAccessibleDescription(
            expect.stringContaining("同じ名前のテンプレートが既に存在します。"),
        );
        // 画面を移らず、成功の通知も出さない
        expect(screen.queryByText("テンプレートの一覧の画面")).not.toBeInTheDocument();
        expect(useNotificationStore.getState().type).not.toBe("success");

        // もう一度保存するときは、前の文を消してから送る
        respond({ save: () => rejectWith(500, { message: "サーバーエラー", errors: {} }) });
        await user.click(screen.getByRole("button", { name: "保存" }));
        await waitFor(() =>
            expect(screen.queryByText("同じ名前のテンプレートが既に存在します。")).not.toBeInTheDocument(),
        );
        expect(nameField()).not.toHaveAttribute("aria-invalid", "true");
        expect(screen.queryByText("テンプレートの一覧の画面")).not.toBeInTheDocument();
    });

    it("使用できない差し込み項目と件名の 400 の文を、本文と件名の欄の下に出す", async () => {
        respond({
            save: () =>
                rejectWith(400, {
                    message: "入力内容に誤りがあります。",
                    errors: {
                        subject: ["件名は100文字以内で入力してください。"],
                        body: ["使用できない差し込み項目があります: {{会社名}}"],
                    },
                }),
        });
        const { user } = renderEdit(`/admin/templates/${template.id}`);
        await screen.findByText("テンプレートの編集");

        await user.click(screen.getByRole("button", { name: "保存" }));

        const body = screen.getByRole("textbox", { name: "本文" });
        const subject = screen.getByRole("textbox", { name: "件名" });
        expect(await screen.findByText("使用できない差し込み項目があります: {{会社名}}")).toBeInTheDocument();
        expect(body).toHaveAttribute("aria-invalid", "true");
        expect(body).toHaveAccessibleDescription("使用できない差し込み項目があります: {{会社名}}");
        expect(subject).toHaveAttribute("aria-invalid", "true");
        expect(subject).toHaveAccessibleDescription("件名は100文字以内で入力してください。");
        expect(nameField()).not.toHaveAttribute("aria-invalid", "true");
    });

    it("削除を押すと尋ね、はいのときだけ削除の要求を送る", async () => {
        const { user, queryClient } = renderEdit(`/admin/templates/${template.id}`);
        queryClient.setQueryData([...ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY, 0], { items: [], total: 0 });
        queryClient.setQueryData(ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY, []);
        await screen.findByText("テンプレートの編集");

        await user.click(screen.getByRole("button", { name: "削除" }));
        const first = await screen.findByRole("dialog", { name: "テンプレートを削除" });
        expect(within(first).getByText("このテンプレートを削除しますか?")).toBeInTheDocument();
        await user.click(within(first).getByRole("button", { name: "いいえ" }));
        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());

        expect(changeRequests()).toEqual([]);
        expect(screen.getByText("テンプレートの編集")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "削除" }));
        const second = await screen.findByRole("dialog", { name: "テンプレートを削除" });
        await user.click(within(second).getByRole("button", { name: "はい" }));

        expect(await screen.findByText("テンプレートの一覧の画面")).toBeInTheDocument();
        expect(changeRequests()).toEqual([
            { url: `/api/admin/announcement-templates/${template.id}`, method: "DELETE", body: undefined },
        ]);
        expect(useNotificationStore.getState()).toMatchObject({
            message: "テンプレートを削除しました。",
            type: "success",
        });
        // 一覧と送る画面の選択肢を取り直し、消したテンプレートの中身は捨てる
        expect(queryClient.getQueryState([...ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY, 0])?.isInvalidated).toBe(true);
        expect(queryClient.getQueryState(ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY)?.isInvalidated).toBe(true);
        expect(queryClient.getQueryState(announcementTemplateQueryKey(template.id))).toBeUndefined();
    });

    it("削除に失敗したときは画面を移らない", async () => {
        respond({ remove: () => rejectWith(404, { message: "テンプレートが見つかりません。", errors: {} }) });
        const { user } = renderEdit(`/admin/templates/${template.id}`);
        await screen.findByText("テンプレートの編集");

        await user.click(screen.getByRole("button", { name: "削除" }));
        await user.click(
            within(await screen.findByRole("dialog", { name: "テンプレートを削除" })).getByRole("button", {
                name: "はい",
            }),
        );

        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(await screen.findByRole("button", { name: "削除" })).toBeEnabled();
        expect(screen.queryByText("テンプレートの一覧の画面")).not.toBeInTheDocument();
        expect(useNotificationStore.getState().type).not.toBe("success");
    });

    it("保存の要求を送っているあいだは、保存と削除を押せない", async () => {
        let finish: (value: unknown) => void = () => undefined;
        respond({ save: () => new Promise((resolve) => (finish = resolve)) });
        const { user } = renderEdit(`/admin/templates/${template.id}`);
        await screen.findByText("テンプレートの編集");

        await user.click(screen.getByRole("button", { name: "保存" }));

        expect(screen.getByRole("button", { name: "保存" })).toBeDisabled();
        expect(screen.getByRole("button", { name: "削除" })).toBeDisabled();
        finish(createApiResponse(template));
        expect(await screen.findByText("テンプレートの一覧の画面")).toBeInTheDocument();
    });

    it("削除の要求を送っているあいだは、保存と削除を押せない", async () => {
        let finish: (value: unknown) => void = () => undefined;
        respond({ remove: () => new Promise((resolve) => (finish = resolve)) });
        const { user } = renderEdit(`/admin/templates/${template.id}`);
        await screen.findByText("テンプレートの編集");

        await user.click(screen.getByRole("button", { name: "削除" }));
        await user.click(
            within(await screen.findByRole("dialog", { name: "テンプレートを削除" })).getByRole("button", {
                name: "はい",
            }),
        );
        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());

        expect(screen.getByRole("button", { name: "保存" })).toBeDisabled();
        expect(screen.getByRole("button", { name: "削除" })).toBeDisabled();
        finish(createApiResponse(undefined, 204));
        expect(await screen.findByText("テンプレートの一覧の画面")).toBeInTheDocument();
    });

    it("差し込みの案内を出す", async () => {
        renderEdit("/admin/templates/new");

        const hint = await screen.findByRole("alert");
        expect(within(hint).getByText("{{ユーザー名}}")).toBeInTheDocument();
        expect(hint).toHaveTextContent("ご利用者");
    });

    it("一覧から開いたときは、保存したあとに履歴を1つ戻って一覧に移る", async () => {
        const { user } = renderFromList();
        await user.click(screen.getByRole("link", { name: "一覧へ" }));
        await user.click(screen.getByRole("link", { name: "編集へ" }));
        await screen.findByText("テンプレートの編集");

        await user.click(screen.getByRole("button", { name: "保存" }));
        expect(await screen.findByText("テンプレートの一覧の画面")).toBeInTheDocument();

        // 一覧で履歴を戻ると、編集の画面ではなく、一覧の前の画面に戻る
        await user.click(screen.getByRole("button", { name: "履歴を戻る" }));
        expect(await screen.findByText("管理の画面")).toBeInTheDocument();
    });

    it("保存の 400 で欄に文を出すと、いちばん上のエラーの欄まで画面を移す", async () => {
        const scrollTo = vi.spyOn(window, "scrollTo").mockImplementation(() => {});
        respond({
            save: () =>
                rejectWith(400, {
                    message: "入力内容に誤りがあります。",
                    errors: { subject: ["件名は入力必須です。"], body: ["本文は入力必須です。"] },
                }),
        });
        const { user } = renderEdit(`/admin/templates/${template.id}`);
        await screen.findByText("テンプレートの編集");
        const subject = screen.getByRole("textbox", { name: "件名" }).closest(".MuiFormControl-root") as HTMLElement;
        subject.getBoundingClientRect = () => ({ top: 600 }) as DOMRect;
        const label = subject.querySelector("label") as HTMLElement;
        label.getBoundingClientRect = () => ({ top: 600 }) as DOMRect;

        await user.click(screen.getByRole("button", { name: "保存" }));

        expect(await screen.findByText("件名は入力必須です。")).toBeInTheDocument();
        expect(scrollTo).toHaveBeenCalledWith({ top: 520, behavior: "smooth" });
        scrollTo.mockRestore();
    });
});
