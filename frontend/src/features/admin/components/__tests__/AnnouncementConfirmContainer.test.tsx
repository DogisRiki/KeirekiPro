import { act, screen, waitFor, within } from "@testing-library/react";
import { Link, Route, Routes, useLocation, useNavigate, useParams } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { BackButton } from "@/components/ui";
import {
    ANNOUNCEMENT_CATALOG_QUERY_KEY,
    ANNOUNCEMENT_LIST_QUERY_KEY,
    AnnouncementConfirmContainer,
    initialAnnouncementDraft,
    isReadyDraft,
    toAnnouncementInput,
    useAnnouncementDraftStore,
} from "@/features/admin";
import type { AnnouncementDraft } from "@/features/admin";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { catalog, filterCatalog } from "./composeTestData";
import {
    confirmPreview,
    createConfirmResponder,
    editedTemplateDraft,
    hanako,
    loginAdmin,
    readyDraft,
    rejectWith,
    taro,
} from "./confirmTestData";

const DetailStub = () => <div>配信詳細 {useParams().id}</div>;

const DetailStateView = () => <div>配信詳細の state {JSON.stringify(useLocation().state)}</div>;

const renderConfirm = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/announcements/new" element={<div>新規配信の画面</div>} />
            <Route path="/admin/announcements/confirm" element={<AnnouncementConfirmContainer />} />
            <Route path="/admin/announcements/:id" element={<DetailStub />} />
        </Routes>,
        { route: "/admin/announcements/confirm" },
    );

/** ブラウザの戻るの代わり */
const HistoryBack = () => {
    const navigate = useNavigate();
    return <button onClick={() => navigate(-1)}>履歴を戻る</button>;
};

/**
 * 配信履歴の画面から新規配信の画面を開き、確認の画面へ移れるようにして描く
 * composeOpenedDirectly を真にすると、新規配信の画面を URL で直接開いた形にする
 */
const renderFromCompose = (composeOpenedDirectly = false) =>
    renderWithProviders(
        <Routes>
            <Route
                path="/admin/announcements"
                element={
                    <>
                        <div>配信履歴の画面</div>
                        <Link to="/admin/announcements/new">新規配信へ</Link>
                    </>
                }
            />
            <Route
                path="/admin/announcements/new"
                element={
                    <>
                        <div>新規配信の画面</div>
                        <Link to="/admin/announcements/confirm" state={{ composeOpenedDirectly }}>
                            確認画面へ
                        </Link>
                        <HistoryBack />
                    </>
                }
            />
            <Route path="/admin/announcements/confirm" element={<AnnouncementConfirmContainer />} />
            <Route
                path="/admin/announcements/:id"
                element={
                    <>
                        <DetailStub />
                        <DetailStateView />
                        <BackButton fallbackPath="/admin" />
                    </>
                }
            />
        </Routes>,
        { route: composeOpenedDirectly ? "/admin/announcements/new" : "/admin/announcements" },
    );

const presetDraft = (partial: Partial<AnnouncementDraft>) => {
    useAnnouncementDraftStore.getState().replaceDraft(partial);
};

const section = (title: string) =>
    screen.getByRole("heading", { name: title, level: 2 }).closest(".MuiPaper-root") as HTMLElement;

const countText = (label: string) => within(section("配信対象数")).getByText(label).parentElement?.textContent;

const rowValue = (tableName: string, name: string) =>
    within(screen.getByRole("table", { name: tableName }))
        .getByRole("rowheader", { name })
        .closest("tr")
        ?.querySelector("td")?.textContent;

const previewBodies = () =>
    readRequests(protectedFetch, "POST")
        .filter((request) => request.url === "/api/admin/announcements/preview")
        .map((request) => request.body as Record<string, unknown>);

const createRequests = () =>
    readRequests(protectedFetch, "POST").filter((request) => request.url === "/api/admin/announcements");

const expectedInput = () => {
    const draft = useAnnouncementDraftStore.getState().draft;
    if (!isReadyDraft(draft)) throw new Error("書きかけが送れる形になっていません");
    return toAnnouncementInput(draft);
};

describe("AnnouncementConfirmContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useAnnouncementDraftStore.getState().resetDraft();
        loginAdmin();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(createConfirmResponder() as typeof protectedFetch);
    });

    it.each([
        ["今すぐ配信", { sendNow: true, scheduledAt: null }, "配信する"],
        ["予約", { sendNow: false, scheduledAt: "2027-03-31T01:00:00Z" }, "予約する"],
    ] as const)("%s のとき、配信するか予約するを押したときだけ送信の要求を送る", async (_, sendAt, buttonName) => {
        presetDraft({ ...readyDraft, ...sendAt });
        const input = expectedInput();
        const { user } = renderConfirm();

        expect(await screen.findByText("山田 太郎 様へのお知らせ")).toBeInTheDocument();
        expect(createRequests()).toHaveLength(0);

        await user.click(screen.getByRole("button", { name: buttonName }));

        expect(await screen.findByText("配信詳細 ann-9")).toBeInTheDocument();
        expect(createRequests()).toEqual([expect.objectContaining({ body: input })]);
        expect(useAnnouncementDraftStore.getState().draft).toEqual(initialAnnouncementDraft);
    });

    it("人数とメールを送れない人数と受信停止の人数を出し、予約の全員と条件では変わりうることを添える", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createConfirmResponder({
                preview: async () => createApiResponse({ ...confirmPreview, mayChange: true }),
            }) as typeof protectedFetch,
        );
        presetDraft({ ...readyDraft, sendNow: false, scheduledAt: "2027-03-31T01:00:00Z" });
        renderConfirm();

        expect(await screen.findByText("対象ユーザー")).toBeInTheDocument();
        expect(countText("対象ユーザー")).toBe("対象ユーザー1,240 人");
        expect(countText("メール配信")).toBe("メール配信1,200 人");
        expect(countText("配信不可")).toBe("配信不可25 人");
        expect(countText("メール受信停止中")).toBe("メール受信停止中15 人");
        expect(
            screen.getByText("予約配信のため、実際の配信数は配信開始時点で変わる場合があります。"),
        ).toBeInTheDocument();
        expect(previewBodies()[0]).toEqual(expectedInput());
        expect(rowValue("配信内容", "配信方法")).toBe("メールとお知らせ");
        expect(rowValue("配信内容", "種別")).toBe("サービス終了のお知らせ");
        expect(rowValue("配信内容", "配信対象")).toBe("全ユーザー");
        expect(rowValue("配信内容", "配信日時")).toBe("2027/03/31 10:00(予約)");
        expect(rowValue("配信内容", "重要なお知らせ")).toBe("いいえ");
        expect(screen.getByRole("button", { name: "予約する" })).toBeInTheDocument();
    });

    it("人数が変わりえないときは注意を出さず、お知らせだけのときはメールの人数を出さない", async () => {
        presetDraft({ ...readyDraft, channel: "notice", displayUntil: "2027-06-30T11:15:00+09:00" });
        renderConfirm();

        expect(await screen.findByText("対象ユーザー")).toBeInTheDocument();
        expect(countText("対象ユーザー")).toBe("対象ユーザー1,240 人");
        expect(within(section("配信対象数")).queryByText("メール配信")).not.toBeInTheDocument();
        expect(within(section("配信対象数")).queryByText("配信不可")).not.toBeInTheDocument();
        expect(screen.queryByText(/予約配信のため/)).not.toBeInTheDocument();
        expect(rowValue("配信内容", "掲載終了日時")).toBe("2027/06/30 11:15");
        expect(
            within(screen.getByRole("table", { name: "配信内容" })).queryByText("重要なお知らせ"),
        ).not.toBeInTheDocument();
        // メールを送らないので、テスト送信の枠とメールの見本を出さない
        expect(screen.queryByRole("heading", { name: "テスト送信" })).not.toBeInTheDocument();
        expect(screen.queryByRole("table", { name: "メールのプレビュー" })).not.toBeInTheDocument();
        expect(screen.getByRole("button", { name: "配信する" })).toBeInTheDocument();
    });

    it("メールを送れない人数を出す", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createConfirmResponder({
                preview: async () => createApiResponse({ ...confirmPreview, mailUndeliverable: 7 }),
            }) as typeof protectedFetch,
        );
        presetDraft({ ...readyDraft, channel: "mail" });
        renderConfirm();

        expect(await screen.findByText("配信不可")).toBeInTheDocument();
        expect(countText("配信不可")).toBe("配信不可7 人");
    });

    it("宛先を選ぶと差し込んだあとのメールとお知らせを出す", async () => {
        presetDraft(readyDraft);
        const { user } = renderConfirm();

        // 初めは見本の先頭の宛先で出す
        const field = await screen.findByRole("combobox", { name: "表示するユーザー" });
        expect(field).toHaveValue("山田 太郎(taro@example.com)");
        expect(await screen.findByText("山田 太郎 様へのお知らせ")).toBeInTheDocument();

        await user.click(field);
        await user.click(await screen.findByRole("option", { name: "山田 花子(hanako@example.com)" }));

        expect(await screen.findByText("山田 花子 様へのお知らせ")).toBeInTheDocument();
        expect(rowValue("メールのプレビュー", "件名")).toBe("山田 花子 様へのお知らせ");
        expect(rowValue("メールのプレビュー", "本文")).toBe("山田 花子 様\nメールの本文");
        expect(rowValue("お知らせのプレビュー", "タイトル")).toBe("山田 花子 様向けのお知らせ");
        expect(rowValue("お知らせのプレビュー", "本文")).toBe("山田 花子 様\nお知らせの本文");
        const renderBodies = readRequests(protectedFetch, "POST")
            .filter((request) => request.url === "/api/admin/announcements/preview/render")
            .map((request) => request.body);
        expect(renderBodies).toEqual([
            { ...expectedInput(), userId: taro.userId },
            { ...expectedInput(), userId: hanako.userId },
        ]);
    });

    it("宛先の欄に入れた文字で、宛先の見本を絞って取り直す", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createConfirmResponder({
                preview: async (options) => {
                    const { recipientQuery } = JSON.parse(String(options.body)) as { recipientQuery?: string };
                    return createApiResponse({
                        ...confirmPreview,
                        recipients: recipientQuery === undefined ? [taro] : [hanako],
                    });
                },
            }) as typeof protectedFetch,
        );
        presetDraft(readyDraft);
        const { user } = renderConfirm();

        const field = await screen.findByRole("combobox", { name: "表示するユーザー" });
        await user.clear(field);
        await user.type(field, "hanako");

        expect(await screen.findByRole("option", { name: "山田 花子(hanako@example.com)" })).toBeInTheDocument();
        expect(previewBodies().slice(-1)[0]).toEqual({ ...expectedInput(), recipientQuery: "hanako" });
        // 人数は絞らない答えのまま出す
        expect(countText("対象ユーザー")).toBe("対象ユーザー1,240 人");
    });

    it.each([
        ["204", async () => createApiResponse(undefined, 204), "テストメールを送信しました。"],
        [
            "400",
            () =>
                rejectWith(400, {
                    message: "入力エラーがあります。",
                    errors: { testMail: ["メールアドレスが確認されていないため、テストメールを送信できません。"] },
                }),
            "メールアドレスが確認されていないため、テストメールを送信できません。",
        ],
    ] as const)("テストメールの %s の文を出す", async (_, testMail, message) => {
        vi.mocked(protectedFetch).mockImplementation(createConfirmResponder({ testMail }) as typeof protectedFetch);
        presetDraft({ ...readyDraft, important: true });
        const { user } = renderConfirm();

        const testSection = await screen.findByRole("heading", { name: "テスト送信" });
        expect(
            within(section("テスト送信")).getByText(
                "ログイン中の管理者のメールアドレス(admin@example.com)に、件名に【テスト】を付けて送信します。",
            ),
        ).toBeInTheDocument();
        expect(testSection).toBeInTheDocument();
        await user.click(screen.getByRole("button", { name: "テスト送信" }));

        expect(await within(section("テスト送信")).findByText(message)).toBeInTheDocument();
        const requests = readRequests(protectedFetch, "POST").filter(
            (request) => request.url === "/api/admin/announcements/test-mail",
        );
        expect(requests).toEqual([
            expect.objectContaining({
                body: { purpose: "SERVICE_END", mail: { subject: "件名", body: "本文", important: true } },
            }),
        ]);
        expect(createRequests()).toHaveLength(0);
    });

    it("送信を作ったら、送った記録の一覧を取り直す", async () => {
        presetDraft(readyDraft);
        const { user, queryClient } = renderConfirm();
        queryClient.setQueryData([...ANNOUNCEMENT_LIST_QUERY_KEY, 0], { items: [], total: 0 });

        await user.click(await screen.findByRole("button", { name: "配信する" }));

        expect(await screen.findByText("配信詳細 ann-9")).toBeInTheDocument();
        expect(queryClient.getQueryState([...ANNOUNCEMENT_LIST_QUERY_KEY, 0])?.isInvalidated).toBe(true);
    });

    it("人数を数えられなかったときは、配信するを押せない", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createConfirmResponder({ preview: () => rejectWith(500, {}) }) as typeof protectedFetch,
        );
        presetDraft(readyDraft);
        renderConfirm();

        expect(await screen.findByRole("button", { name: "配信する" })).toBeDisabled();
        expect(createRequests()).toHaveLength(0);
    });

    it("送信の要求が 400 のときは画面に留まり、文をボタンの上に出す", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createConfirmResponder({
                create: () =>
                    rejectWith(400, {
                        message: "入力エラーがあります。",
                        errors: { scheduledAt: ["配信日時は現在より後の日時を指定してください。"] },
                    }),
            }) as typeof protectedFetch,
        );
        presetDraft(readyDraft);
        const { user } = renderConfirm();

        await user.click(await screen.findByRole("button", { name: "配信する" }));

        expect(await screen.findByText("配信日時は現在より後の日時を指定してください。")).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "配信する" })).toBeEnabled();
        expect(useAnnouncementDraftStore.getState().draft.subject).toBe("件名");
    });

    it("書きかけが空のまま開くと新規配信の画面に移る", async () => {
        renderConfirm();

        expect(await screen.findByText("新規配信の画面")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "POST")).toHaveLength(0);
    });

    it("戻るを押すと、書きかけを残して新規配信の画面に移る", async () => {
        presetDraft(readyDraft);
        const { user } = renderConfirm();

        await user.click(await screen.findByRole("button", { name: "戻る" }));

        expect(await screen.findByText("新規配信の画面")).toBeInTheDocument();
        expect(useAnnouncementDraftStore.getState().draft.subject).toBe("件名");
        expect(createRequests()).toHaveLength(0);
    });

    it("テンプレートから入れた文を書き換えていなければ、尋ねずに配信詳細に移る", async () => {
        presetDraft({
            ...readyDraft,
            templateId: "tpl-1",
            templateSnapshot: { subject: "件名", body: "本文", important: false },
        });
        const { user } = renderConfirm();

        await user.click(await screen.findByRole("button", { name: "配信する" }));

        expect(await screen.findByText("配信詳細 ann-9")).toBeInTheDocument();
        expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    });

    it("送る前の人数の要求が終わるまでは、配信するを出さない", async () => {
        let resolvePreview: (value: unknown) => void = () => {};
        vi.mocked(protectedFetch).mockImplementation(
            createConfirmResponder({
                preview: () =>
                    new Promise((resolve) => {
                        resolvePreview = resolve;
                    }),
            }) as typeof protectedFetch,
        );
        presetDraft(readyDraft);
        const { queryClient } = renderConfirm();

        // カタログが届き、人数の要求だけを待っている間は、配信するを出さない
        await waitFor(() => expect(previewBodies()).toHaveLength(1));
        await waitFor(() => expect(queryClient.getQueryState(ANNOUNCEMENT_CATALOG_QUERY_KEY)?.status).toBe("success"));
        // カタログが届いたあとの描き直しを済ませる
        await act(async () => {
            await new Promise((resolve) => setTimeout(resolve, 20));
        });
        expect(screen.queryByRole("button", { name: "配信する" })).not.toBeInTheDocument();

        resolvePreview(createApiResponse(confirmPreview));
        expect(await screen.findByRole("button", { name: "配信する" })).toBeInTheDocument();
    });

    it("新規配信の画面から来たときは、戻るで履歴を1つ戻り、配信したあとの配信詳細から戻ると確認の画面と新規配信の画面を飛ばす", async () => {
        presetDraft(readyDraft);
        const { user } = renderFromCompose();

        await user.click(await screen.findByRole("link", { name: "新規配信へ" }));
        await user.click(await screen.findByRole("link", { name: "確認画面へ" }));
        await user.click(await screen.findByRole("button", { name: "戻る" }));
        expect(await screen.findByText("新規配信の画面")).toBeInTheDocument();

        // 新規配信の画面で履歴を戻ると、確認の画面ではなく、その前の画面に戻る
        await user.click(screen.getByRole("button", { name: "履歴を戻る" }));
        expect(await screen.findByText("配信履歴の画面")).toBeInTheDocument();

        await user.click(screen.getByRole("link", { name: "新規配信へ" }));
        await user.click(await screen.findByRole("link", { name: "確認画面へ" }));
        await user.click(await screen.findByRole("button", { name: "配信する" }));
        expect(await screen.findByText("配信詳細 ann-9")).toBeInTheDocument();
        await user.click(screen.getByRole("button", { name: "戻る" }));
        expect(await screen.findByText("配信履歴の画面")).toBeInTheDocument();
    });

    it("新規配信の画面を URL で直接開いたときは、配信詳細の戻るで新規配信の画面に戻る", async () => {
        presetDraft(readyDraft);
        const { user } = renderFromCompose(true);

        await user.click(await screen.findByRole("link", { name: "確認画面へ" }));
        await user.click(await screen.findByRole("button", { name: "配信する" }));
        expect(await screen.findByText("配信詳細 ann-9")).toBeInTheDocument();

        // 新規配信の画面の前にアプリの画面が無いので、アプリの外に出ないよう、戻る数を渡さない
        expect(screen.getByText("配信詳細の state null")).toBeInTheDocument();
        // 新規配信の画面の前にアプリの画面が無いので、履歴を1つだけ戻る
        await user.click(screen.getByRole("button", { name: "戻る" }));
        expect(await screen.findByText("新規配信の画面")).toBeInTheDocument();
    });

    describe("確認の画面の補足", () => {
        const testMailSentText = "テストメールを送信しました。";
        const testMailErrorText = "メールアドレスが確認されていないため、テストメールを送信できません。";
        const testMailFailure = () =>
            rejectWith(400, { message: "入力エラーがあります。", errors: { testMail: [testMailErrorText] } });

        const respondWithCatalog = (body: unknown) => {
            const base = createConfirmResponder();
            return (async (url: string, options: ApiClient.ApiRequestInit) =>
                url === "/api/admin/announcement-catalog"
                    ? body === undefined
                        ? rejectWith(500, {})
                        : createApiResponse(body)
                    : base(url, options)) as typeof protectedFetch;
        };

        const optionNames = () => screen.getAllByRole("option").map((option) => option.textContent);

        it("テストメールを送り直すたびに、前の結果の文を消し、失敗の文は1か所だけに出す", async () => {
            const results = [
                async () => createApiResponse(undefined, 204),
                testMailFailure,
                async () => createApiResponse(undefined, 204),
            ];
            let calls = 0;
            vi.mocked(protectedFetch).mockImplementation(
                createConfirmResponder({ testMail: async () => results[calls++]?.() }) as typeof protectedFetch,
            );
            presetDraft(readyDraft);
            const { user } = renderConfirm();

            await screen.findByRole("heading", { name: "テスト送信" });
            expect(screen.queryByText(testMailSentText)).not.toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "テスト送信" }));
            expect(await screen.findByText(testMailSentText)).toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "テスト送信" }));
            expect(await screen.findByText(testMailErrorText)).toBeInTheDocument();
            expect(screen.getAllByText(testMailErrorText)).toHaveLength(1);
            expect(screen.queryByText(testMailSentText)).not.toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "テスト送信" }));
            expect(await screen.findByText(testMailSentText)).toBeInTheDocument();
            expect(screen.queryByText(testMailErrorText)).not.toBeInTheDocument();
        });

        it("テストメールの失敗の文が出ていても、配信を作ったときに消す", async () => {
            vi.mocked(protectedFetch).mockImplementation(
                createConfirmResponder({ testMail: testMailFailure }) as typeof protectedFetch,
            );
            presetDraft(editedTemplateDraft);
            const { user } = renderConfirm();

            await user.click(await screen.findByRole("button", { name: "テスト送信" }));
            expect(await screen.findByText(testMailErrorText)).toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "配信する" }));

            expect(await screen.findByRole("dialog", { name: "テンプレートの保存" })).toBeInTheDocument();
            expect(screen.queryByText(testMailErrorText)).not.toBeInTheDocument();
        });

        it("カタログにある種別の名前と絞り込み条件の名前で、配信の内容を出す", async () => {
            vi.mocked(protectedFetch).mockImplementation(
                respondWithCatalog({
                    ...filterCatalog,
                    purposes: [
                        { code: "OTHER", label: "その他のお知らせ" },
                        { code: "SERVICE_END", label: "サービス終了のお知らせ" },
                    ],
                }),
            );
            presetDraft({ ...readyDraft, audienceType: "filter", filterKey: "resume_count", filterValue: "has" });
            renderConfirm();

            expect(await screen.findByRole("table", { name: "配信内容" })).toBeInTheDocument();
            expect(rowValue("配信内容", "種別")).toBe("サービス終了のお知らせ");
            expect(rowValue("配信内容", "配信対象")).toBe("条件で絞り込み: 職務経歴書(1件以上持っている)");
        });

        it("カタログを取れなかったときも、種別の記号と絞り込み条件の記号で配信の内容を出す", async () => {
            vi.mocked(protectedFetch).mockImplementation(respondWithCatalog(undefined));
            presetDraft({ ...readyDraft, audienceType: "filter", filterKey: "resume_count", filterValue: "has" });
            renderConfirm();

            expect(await screen.findByRole("table", { name: "配信内容" })).toBeInTheDocument();
            expect(rowValue("配信内容", "種別")).toBe("SERVICE_END");
            expect(rowValue("配信内容", "配信対象")).toBe("条件で絞り込み: resume_count");
        });

        it("カタログを取れたときの種別は、カタログの先頭ではなく選んだ種別の名前を出す", async () => {
            vi.mocked(protectedFetch).mockImplementation(
                respondWithCatalog({
                    ...catalog,
                    purposes: [{ code: "OTHER", label: "その他のお知らせ" }, ...catalog.purposes],
                }),
            );
            presetDraft(readyDraft);
            renderConfirm();

            expect(await screen.findByRole("table", { name: "配信内容" })).toBeInTheDocument();
            expect(rowValue("配信内容", "種別")).toBe("サービス終了のお知らせ");
        });

        it("カタログを取れても選んだ種別が載っていないときは、種別の記号で配信の内容を出す", async () => {
            vi.mocked(protectedFetch).mockImplementation(
                respondWithCatalog({
                    ...catalog,
                    purposes: [{ code: "OTHER", label: "その他のお知らせ" }],
                }),
            );
            presetDraft(readyDraft);
            renderConfirm();

            expect(await screen.findByRole("table", { name: "配信内容" })).toBeInTheDocument();
            expect(rowValue("配信内容", "種別")).toBe("SERVICE_END");
        });

        it.each([
            [
                "メールだけの配信では、掲載終了日時が書きかけに残っていても出さない",
                { channel: "mail", displayUntil: "2027-06-30T11:15:00+09:00" },
            ],
            ["お知らせを出す配信でも、掲載終了日時が無いときは行を出さない", { channel: "notice", displayUntil: null }],
        ] as const)("%s", async (_, partial) => {
            presetDraft({ ...readyDraft, ...partial });
            renderConfirm();

            const table = await screen.findByRole("table", { name: "配信内容" });
            expect(within(table).getByRole("rowheader", { name: "配信方法" })).toBeInTheDocument();
            expect(within(table).queryByRole("rowheader", { name: "掲載終了日時" })).not.toBeInTheDocument();
        });

        it("宛先の候補は、選んでいる宛先だけに印を付け、宛先を選んでも欄の文字では絞らない", async () => {
            presetDraft(readyDraft);
            const { user } = renderConfirm();

            const field = await screen.findByRole("combobox", { name: "表示するユーザー" });
            await waitFor(() => expect(field).toHaveValue("山田 太郎(taro@example.com)"));
            await user.click(field);

            expect(optionNames()).toEqual(["山田 太郎(taro@example.com)", "山田 花子(hanako@example.com)"]);
            const [selected, other] = screen.getAllByRole("option");
            expect(selected).toHaveAttribute("aria-selected", "true");
            expect(other).toHaveAttribute("aria-selected", "false");

            await user.click(other as HTMLElement);
            expect(await screen.findByText("山田 花子 様へのお知らせ")).toBeInTheDocument();
            // 欄の文字で絞り直す待ち時間より長く待つ
            await act(async () => {
                await new Promise((resolve) => setTimeout(resolve, 500));
            });
            expect(previewBodies().every((body) => !("recipientQuery" in body))).toBe(true);
        });

        it("宛先の欄で絞った結果に、選んでいる宛先が無くても、選んでいる宛先を先頭に残す", async () => {
            vi.mocked(protectedFetch).mockImplementation(
                createConfirmResponder({
                    preview: async (options) => {
                        const { recipientQuery } = JSON.parse(String(options.body)) as { recipientQuery?: string };
                        return createApiResponse({
                            ...confirmPreview,
                            recipients: recipientQuery === undefined ? [taro] : [hanako],
                        });
                    },
                }) as typeof protectedFetch,
            );
            presetDraft(readyDraft);
            const { user } = renderConfirm();

            const field = await screen.findByRole("combobox", { name: "表示するユーザー" });
            await user.clear(field);
            await user.type(field, "hanako");

            expect(await screen.findByRole("option", { name: "山田 花子(hanako@example.com)" })).toBeInTheDocument();
            expect(optionNames()).toEqual(["山田 太郎(taro@example.com)", "山田 花子(hanako@example.com)"]);
        });

        it("宛先の見本が1人もいないときは、空の候補を出さず、該当するユーザーがいないと出す", async () => {
            vi.mocked(protectedFetch).mockImplementation(
                createConfirmResponder({
                    preview: async () => createApiResponse({ ...confirmPreview, recipients: [] }),
                }) as typeof protectedFetch,
            );
            presetDraft(readyDraft);
            const { user } = renderConfirm();

            await user.click(await screen.findByRole("combobox", { name: "表示するユーザー" }));

            expect(await screen.findByText("該当するユーザーがいません")).toBeInTheDocument();
            expect(screen.queryAllByRole("option")).toHaveLength(0);
        });
    });
});
