import { screen, waitFor, within } from "@testing-library/react";
import { Link, Route, Routes, useLocation, useNavigate } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { AnnouncementComposeContainer, useAnnouncementDraftStore } from "@/features/admin";
import type { AnnouncementDraft } from "@/features/admin";
import { protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import {
    catalog,
    createComposeResponder,
    isUndeliverableCountRequest,
    previewResponse,
    rejectWith400,
} from "./composeTestData";

const renderCompose = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin/announcements/new" element={<AnnouncementComposeContainer />} />
            <Route path="/admin/announcements/confirm" element={<div>確認する画面</div>} />
        </Routes>,
        { route: "/admin/announcements/new" },
    );

/** 履歴を1つ戻る、確認する画面の代わり */
const BackButton = () => {
    const navigate = useNavigate();
    return <button onClick={() => navigate(-1)}>戻る</button>;
};

/** 書きかけに欄を入れてから画面を開く */
const presetDraft = (partial: Partial<AnnouncementDraft>) => {
    useAnnouncementDraftStore.getState().replaceDraft(partial);
};

/** 確認画面へ進める書きかけ(メールのみ、全ユーザー、今すぐ配信) */
const mailDraft: Partial<AnnouncementDraft> = {
    channel: "mail",
    audienceType: "all",
    purpose: "SERVICE_END",
    subject: "件名",
    body: "本文",
};

/** 「確認画面へ」で送った、送る前の人数の要求。メールを送れない人数を数える要求は除く */
const confirmRequests = () =>
    readRequests(protectedFetch, "POST").filter((request) => !isUndeliverableCountRequest(request.body));

/** 枠の見出しから、その枠を取る */
const section = (title: string) =>
    screen.getByRole("heading", { name: title }).closest(".MuiPaper-root") as HTMLElement;

/** 確認画面へを押す */
const clickConfirm = async (user: ReturnType<typeof renderCompose>["user"]) => {
    await user.click(screen.getByRole("button", { name: "確認画面へ" }));
};

describe("AnnouncementComposeContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useAnnouncementDraftStore.getState().resetDraft();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(createComposeResponder() as typeof protectedFetch);
    });

    it("開いたときに配信方法を選んでいない", async () => {
        renderCompose();

        const channel = await screen.findByRole("radiogroup", { name: "配信方法" });
        for (const label of ["メールのみ", "お知らせのみ", "メールとお知らせ"]) {
            expect(within(channel).getByRole("radio", { name: label })).not.toBeChecked();
        }
        // 送る手段を選んでいないときは、メールとお知らせの両方の枠を出し、お知らせの枠にはどちらの案内も出さない
        expect(screen.getByRole("heading", { name: "メール" })).toBeInTheDocument();
        expect(within(section("メール")).getByText(/差し込み項目:/)).toBeInTheDocument();
        expect(within(section("お知らせ")).queryByText(/差し込み項目:/)).not.toBeInTheDocument();
        expect(within(section("お知らせ")).queryByText(/メールと同じ件名・本文が入ります/)).not.toBeInTheDocument();
        // テンプレートは選んでいない
        expect(screen.getByRole("combobox", { name: "テンプレート" })).toHaveTextContent("選択してください");
        expect(
            screen.getByText("テンプレートを選択すると、件名・本文・重要なお知らせの設定が上書きされます。"),
        ).toBeInTheDocument();
    });

    it("配信方法を選ぶまで確認画面へ進めない", async () => {
        presetDraft({ ...mailDraft, channel: null });
        const { user } = renderCompose();

        const channel = await screen.findByRole("radiogroup", { name: "配信方法" });
        await clickConfirm(user);

        // 文は配信方法の欄の下に出す
        expect(
            within(channel.parentElement as HTMLElement).getByText("配信方法を選択してください。"),
        ).toBeInTheDocument();
        expect(confirmRequests()).toEqual([]);
        expect(screen.queryByText("確認する画面")).not.toBeInTheDocument();

        // 配信方法を選ぶと、送る前の人数を取り、確認画面に移る
        await user.click(screen.getByRole("radio", { name: "メールのみ" }));
        await clickConfirm(user);

        expect(await screen.findByText("確認する画面")).toBeInTheDocument();
        // 前に出した誤りの文は、もう一度確かめたときに消す
        expect(useErrorMessageStore.getState().message).toBeNull();
        expect(useErrorMessageStore.getState().errors).toEqual({});
        expect(confirmRequests()).toEqual([
            expect.objectContaining({
                url: "/api/admin/announcements/preview",
                body: {
                    channel: "mail",
                    purpose: "SERVICE_END",
                    audience: { type: "all" },
                    mail: { subject: "件名", body: "本文", important: false },
                    notifyUndeliverable: false,
                },
            }),
        ]);
    });

    it("種別が1つなら選んだ状態で出す", async () => {
        renderCompose();

        await waitFor(() =>
            expect(screen.getByRole("combobox", { name: "種別" })).toHaveTextContent("サービス終了のお知らせ"),
        );
        expect(useAnnouncementDraftStore.getState().draft.purpose).toBe("SERVICE_END");
    });

    it("お知らせを含むとタイトルと本文と掲載終了日の欄を出す", async () => {
        const { user } = renderCompose();

        // お知らせのみでは、メールの枠を出さず、お知らせの枠に差し込みの案内を出す
        await user.click(await screen.findByRole("radio", { name: "お知らせのみ" }));
        expect(screen.queryByRole("heading", { name: "メール" })).not.toBeInTheDocument();
        const notice = section("お知らせ");
        expect(within(notice).getByRole("textbox", { name: "タイトル" })).toBeInTheDocument();
        expect(within(notice).getByRole("textbox", { name: "本文" })).toBeInTheDocument();
        expect(within(notice).getByRole("group", { name: "掲載終了日" })).toBeInTheDocument();
        expect(within(notice).getByText("※この日の23:59まで掲載されます。")).toBeInTheDocument();
        expect(within(notice).getByText(/差し込み項目:/)).toBeInTheDocument();

        // メールとお知らせでは、差し込みの案内の代わりに、メールに合わせることの案内を出す
        await user.click(screen.getByRole("radio", { name: "メールとお知らせ" }));
        expect(within(section("お知らせ")).getByRole("group", { name: "掲載終了日" })).toBeInTheDocument();
        expect(
            within(section("お知らせ")).getByText(
                "配信方法が「メールとお知らせ」の場合、編集しない限り、メールと同じ件名・本文が入ります。",
            ),
        ).toBeInTheDocument();
        expect(within(section("お知らせ")).queryByText(/差し込み項目:/)).not.toBeInTheDocument();

        // メールのみでは、お知らせの枠を出さない
        await user.click(screen.getByRole("radio", { name: "メールのみ" }));
        expect(screen.queryByRole("heading", { name: "お知らせ" })).not.toBeInTheDocument();

        // 欄が空なら、送る前に欄の下に文を出す
        presetDraft({ ...mailDraft, channel: "notice", subject: "", body: "" });
        await clickConfirm(user);
        const filled = section("お知らせ");
        expect(within(filled).getByText("タイトルは入力必須です。")).toBeInTheDocument();
        expect(within(filled).getByText("本文は入力必須です。")).toBeInTheDocument();
        expect(within(filled).getByText("掲載終了日は入力必須です。")).toBeInTheDocument();
        expect(confirmRequests()).toEqual([]);
    });

    it("掲載終了日は配信日より後の日を求め、入れた欄をお知らせとして送る", async () => {
        vi.useFakeTimers({ shouldAdvanceTime: true, now: new Date("2027-03-30T01:00:00Z") });
        try {
            // 配信日は日本時間の 2027-03-30 なので、同じ日は受け付けない
            presetDraft({
                ...mailDraft,
                channel: "notice",
                noticeTitle: "題名",
                noticeBody: "お知らせの本文",
                displayUntil: "2027-03-30",
            });
            const { user } = renderCompose();

            expect(await screen.findByRole("group", { name: "掲載終了日" })).toHaveTextContent("2027/03/30");
            await clickConfirm(user);
            expect(screen.getByText("掲載終了日は配信日より後の日付を指定してください。")).toBeInTheDocument();
            expect(confirmRequests()).toEqual([]);

            // 掲載終了日の欄で次の日を選ぶと、年月日の形で書きかけに入る
            await user.click(screen.getByRole("group", { name: "掲載終了日" }));
            await user.click(await screen.findByRole("gridcell", { name: "31" }));
            await waitFor(() => expect(useAnnouncementDraftStore.getState().draft.displayUntil).toBe("2027-03-31"));
            await clickConfirm(user);

            expect(await screen.findByText("確認する画面")).toBeInTheDocument();
            expect(confirmRequests()[0].body).toEqual({
                channel: "notice",
                purpose: "SERVICE_END",
                audience: { type: "all" },
                notice: { title: "題名", body: "お知らせの本文", displayUntil: "2027-03-31" },
                notifyUndeliverable: false,
            });
        } finally {
            vi.useRealTimers();
        }
    });

    it("長すぎる件名と 400 の欄の名前ごとの文を欄の下に出す", async () => {
        presetDraft({ ...mailDraft, subject: "あ".repeat(101), body: "" });
        const { user } = renderCompose();

        // 101文字の件名と空の本文は、送らずに欄の下に文を出す
        await screen.findByRole("radiogroup", { name: "配信方法" });
        await clickConfirm(user);
        const mail = section("メール");
        expect(within(mail).getByText("件名は100文字以内で入力してください。")).toBeInTheDocument();
        expect(within(mail).getByText("本文は入力必須です。")).toBeInTheDocument();
        expect(useErrorMessageStore.getState().message).toBe("入力エラーがあります。");
        expect(confirmRequests()).toEqual([]);

        // 100文字なら画面の中の確かめを通り、backend の 400 の文を欄の下に出して、確認画面に移らない
        vi.mocked(protectedFetch).mockImplementation(
            createComposeResponder({
                preview: () => rejectWith400({ "mail.body": ["本文は10000文字以内で入力してください。"] }),
            }) as typeof protectedFetch,
        );
        useAnnouncementDraftStore.getState().setMailSubject("あ".repeat(100));
        useAnnouncementDraftStore.getState().setMailBody("本文");
        await clickConfirm(user);

        expect(
            await within(section("メール")).findByText("本文は10000文字以内で入力してください。"),
        ).toBeInTheDocument();
        expect(within(section("メール")).queryByText("件名は100文字以内で入力してください。")).not.toBeInTheDocument();
        expect(confirmRequests()).toHaveLength(1);
        expect(screen.queryByText("確認する画面")).not.toBeInTheDocument();
    });

    it("メールを含むと重要なお知らせの欄を出す", async () => {
        const { user } = renderCompose();

        await user.click(await screen.findByRole("radio", { name: "メールのみ" }));
        const checkbox = screen.getByRole("checkbox", { name: "重要なお知らせとして配信する" });
        expect(screen.getByText("※メールの受信を停止しているユーザーにも配信されます。")).toBeInTheDocument();
        await user.click(checkbox);
        expect(useAnnouncementDraftStore.getState().draft.important).toBe(true);

        await user.click(screen.getByRole("radio", { name: "メールとお知らせ" }));
        expect(screen.getByRole("checkbox", { name: "重要なお知らせとして配信する" })).toBeChecked();

        // お知らせのみでは、重要なお知らせの欄を出さず、送るときも重要なお知らせを付けない
        await user.click(screen.getByRole("radio", { name: "お知らせのみ" }));
        expect(screen.queryByRole("checkbox", { name: "重要なお知らせとして配信する" })).not.toBeInTheDocument();
    });

    it("今すぐ配信を初期の値にし、日時を指定で日時の欄と停止中の案内を出す", async () => {
        const { user } = renderCompose();

        const sendAt = await screen.findByRole("radiogroup", { name: "配信日時" });
        expect(within(sendAt).getByRole("radio", { name: "今すぐ配信" })).toBeChecked();
        expect(within(sendAt).getByRole("radio", { name: "日時を指定" })).not.toBeChecked();
        expect(
            screen.queryByText("※サービス停止中の日時を指定した場合は、再開後に配信されます。"),
        ).not.toBeInTheDocument();
        // 今すぐ配信のあいだは、日時の欄を押しても選ぶ画面を開かない
        await user.click(screen.getByRole("group", { name: "日時" }));
        expect(screen.queryByRole("dialog")).not.toBeInTheDocument();

        await user.click(within(sendAt).getByRole("radio", { name: "日時を指定" }));

        expect(screen.getByText("※サービス停止中の日時を指定した場合は、再開後に配信されます。")).toBeInTheDocument();
        await user.click(screen.getByRole("group", { name: "日時" }));
        expect(await screen.findByRole("dialog")).toBeInTheDocument();
    });

    it("今より前の日時の文を出す", async () => {
        presetDraft({ ...mailDraft, sendNow: false, scheduledAt: "2020-01-01T10:00:00+09:00" });
        const { user } = renderCompose();

        await screen.findByRole("radiogroup", { name: "配信日時" });
        await clickConfirm(user);

        expect(screen.getByText("配信日時は現在より後の日時を指定してください。")).toBeInTheDocument();
        expect(confirmRequests()).toEqual([]);

        // 日時を選んでいないときも、送らずに文を出す
        useAnnouncementDraftStore.getState().updateDraft({ scheduledAt: null });
        await clickConfirm(user);
        expect(screen.getByText("配信日時を指定してください。")).toBeInTheDocument();
        expect(confirmRequests()).toEqual([]);

        // 今より後の日時なら、その日時で予約する入力を送る
        useAnnouncementDraftStore.getState().updateDraft({ scheduledAt: "2099-01-01T10:00:00+09:00" });
        await clickConfirm(user);
        expect(await screen.findByText("確認する画面")).toBeInTheDocument();
        expect(confirmRequests()[0].body).toMatchObject({
            scheduledAt: "2099-01-01T10:00:00+09:00",
        });
    });

    it("テンプレートを選ぶと件名と本文と重要なお知らせが入る", async () => {
        presetDraft({
            channel: "both",
            subject: "書いた件名",
            noticeTitle: "自分で書いた題名",
            noticeTitleTouched: true,
        });
        const { user } = renderCompose();

        await user.click(await screen.findByRole("combobox", { name: "テンプレート" }));
        await user.click(await screen.findByRole("option", { name: "サービス終了のお知らせ(重要)" }));

        const mail = section("メール");
        await waitFor(() =>
            expect(within(mail).getByRole("textbox", { name: "件名" })).toHaveValue(
                "【KeirekiPro】サービス終了のお知らせ",
            ),
        );
        expect(within(mail).getByRole("textbox", { name: "本文" })).toHaveValue(
            "{{ユーザー名}} 様\nKeirekiPro は2027年6月30日をもってサービスを終了いたします。",
        );
        expect(within(mail).getByRole("checkbox", { name: "重要なお知らせとして配信する" })).toBeChecked();
        // 自分で書いたお知らせの題名も、テンプレートの件名で置き換える
        expect(within(section("お知らせ")).getByRole("textbox", { name: "タイトル" })).toHaveValue(
            "【KeirekiPro】サービス終了のお知らせ",
        );
        expect(screen.getByRole("combobox", { name: "テンプレート" })).toHaveTextContent(
            "サービス終了のお知らせ(重要)",
        );
        expect(vi.mocked(protectedFetch).mock.calls.map(([url]) => url)).toContain(
            "/api/admin/announcement-templates/tpl-1",
        );
    });

    it("メールとお知らせで件名を直すとタイトルも同じ文になり、タイトルを書き換えたあとは合わせない", async () => {
        const { user } = renderCompose();

        await user.click(await screen.findByRole("radio", { name: "メールとお知らせ" }));
        const mail = section("メール");
        await user.type(within(mail).getByRole("textbox", { name: "件名" }), "お知らせ");
        await user.type(within(mail).getByRole("textbox", { name: "本文" }), "本文です");

        const title = within(section("お知らせ")).getByRole("textbox", { name: "タイトル" });
        expect(title).toHaveValue("お知らせ");
        expect(within(section("お知らせ")).getByRole("textbox", { name: "本文" })).toHaveValue("本文です");

        // タイトルを書き換えたあとは、件名を直してもタイトルを合わせない。本文は合わせ続ける
        await user.clear(title);
        await user.type(title, "別の題名");
        await user.type(within(mail).getByRole("textbox", { name: "件名" }), "です");
        await user.type(within(mail).getByRole("textbox", { name: "本文" }), "。");

        expect(within(section("お知らせ")).getByRole("textbox", { name: "タイトル" })).toHaveValue("別の題名");
        expect(within(section("お知らせ")).getByRole("textbox", { name: "本文" })).toHaveValue("本文です。");
    });

    it("カタログの答えにテストのための種別と差し込みの項目を足すと、選択肢と案内に出る", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createComposeResponder({
                catalogResponse: {
                    ...catalog,
                    purposes: [...catalog.purposes, { code: "TEST_PURPOSE", label: "テストのための種別" }],
                    placeholders: [
                        ...catalog.placeholders,
                        { key: "テスト項目", label: "テストの項目", description: "テスト", fallback: "なし" },
                    ],
                },
            }) as typeof protectedFetch,
        );
        const { user } = renderCompose();

        // 種別が2つなら、選んでいない状態で出し、足した種別を選べる
        const purpose = await screen.findByRole("combobox", { name: "種別" });
        expect(useAnnouncementDraftStore.getState().draft.purpose).toBe("");
        await user.click(purpose);
        expect(screen.getByRole("option", { name: "サービス終了のお知らせ" })).toBeInTheDocument();
        await user.click(screen.getByRole("option", { name: "テストのための種別" }));
        expect(useAnnouncementDraftStore.getState().draft.purpose).toBe("TEST_PURPOSE");

        // 差し込みの案内に、足した項目の書き方を出す
        expect(within(section("メール")).getByText("{{テスト項目}}")).toBeInTheDocument();
        expect(within(section("メール")).getByText(/テストの項目\(未設定の場合は「なし」\)/)).toBeInTheDocument();
    });

    it("メールのみで mailUndeliverable が1以上なら注意の枠とチェックを出し、チェックでお知らせの枠と N 人の案内を出す", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createComposeResponder({
                undeliverable: async () => createApiResponse({ ...previewResponse, mailUndeliverable: 160 }),
            }) as typeof protectedFetch,
        );
        presetDraft({ ...mailDraft, channel: "both", important: true });
        const { user } = renderCompose();

        // メールとお知らせでは、メールを送れない人数を数えない
        await screen.findByRole("radiogroup", { name: "配信方法" });
        expect(readRequests(protectedFetch, "POST")).toEqual([]);

        await user.click(screen.getByRole("radio", { name: "メールのみ" }));
        const warning = await screen.findByText(
            /配信対象のうち 160 人は、メールアドレスが未確認か、メールが届かないアドレスのため、メールを配信できません。/,
        );
        expect(readRequests(protectedFetch, "POST")).toEqual([
            expect.objectContaining({
                url: "/api/admin/announcements/preview",
                body: {
                    channel: "mail",
                    purpose: "SERVICE_END",
                    audience: { type: "all" },
                    mail: { subject: "-", body: "-", important: true },
                    notifyUndeliverable: false,
                },
            }),
        ]);
        // 注意の枠は配信設定の枠の中に出す
        expect(within(section("配信設定")).getByRole("alert")).toBe(warning.closest('[role="alert"]'));
        const checkbox = screen.getByRole("checkbox", { name: "この 160 人にはお知らせで配信する" });
        expect(checkbox).not.toBeChecked();
        expect(screen.queryByRole("heading", { name: "お知らせ" })).not.toBeInTheDocument();

        await user.click(checkbox);
        const notice = section("お知らせ");
        expect(within(notice).getByText("メールを配信できない 160 人にだけ表示されます。")).toBeInTheDocument();
        expect(within(notice).queryByText(/差し込み項目:/)).not.toBeInTheDocument();
        // メールの内容をコピーで、メールの件名と本文をお知らせの欄に入れる
        expect(within(notice).getByRole("textbox", { name: "タイトル" })).toHaveValue("");
        await user.click(within(notice).getByRole("button", { name: "メールの内容をコピー" }));
        expect(within(notice).getByRole("textbox", { name: "タイトル" })).toHaveValue("件名");
        expect(within(notice).getByRole("textbox", { name: "本文" })).toHaveValue("本文");
        expect(useAnnouncementDraftStore.getState().draft.notifyUndeliverable).toBe(true);

        // メールを送れない人がいなくなると、注意の枠を消し、お知らせも出すチェックを外す
        vi.mocked(protectedFetch).mockImplementation(createComposeResponder() as typeof protectedFetch);
        await user.click(screen.getByRole("radio", { name: "ユーザーを指定" }));
        await user.type(screen.getByRole("combobox", { name: "ユーザー" }), "山");
        await user.click(await screen.findByRole("option", { name: /山本 直樹/ }));
        await waitFor(() => expect(useAnnouncementDraftStore.getState().draft.notifyUndeliverable).toBe(false));
        // 利用者を選ぶ前の、配信対象を選び終えていないあいだは数えない
        expect(readRequests(protectedFetch, "POST").map((request) => request.body)).not.toContainEqual(
            expect.objectContaining({ audience: { type: "selected", userIds: [] } }),
        );
        expect(screen.queryByText(/メールを配信できません。/)).not.toBeInTheDocument();
        expect(screen.queryByRole("heading", { name: "お知らせ" })).not.toBeInTheDocument();
    });

    it("メールとお知らせではお知らせの枠にメールの内容をコピーを出し、お知らせのみでは出さない", async () => {
        presetDraft({ ...mailDraft, channel: "both", subject: "メールの件名", body: "メールの本文" });
        const { user } = renderCompose();

        await screen.findByRole("heading", { name: "お知らせ" });
        const notice = section("お知らせ");
        await user.clear(within(notice).getByRole("textbox", { name: "タイトル" }));
        await user.type(within(notice).getByRole("textbox", { name: "タイトル" }), "書き換えた題名");
        await user.click(within(notice).getByRole("button", { name: "メールの内容をコピー" }));
        expect(within(notice).getByRole("textbox", { name: "タイトル" })).toHaveValue("メールの件名");

        await user.click(screen.getByRole("radio", { name: "お知らせのみ" }));
        expect(
            within(section("お知らせ")).queryByRole("button", { name: "メールの内容をコピー" }),
        ).not.toBeInTheDocument();
    });

    it("from で開くと文と掲載終了日と重要なお知らせを入れ、配信方法と配信対象とチェックを選ばず、同じ配信対象を選ぶと利用者か条件を入れ、退会した利用者を外して知らせる", async () => {
        vi.mocked(protectedFetch).mockImplementation(
            createComposeResponder({
                undeliverable: async () => createApiResponse({ ...previewResponse, mailUndeliverable: 5 }),
            }) as typeof protectedFetch,
        );
        const { user } = renderWithProviders(
            <Routes>
                <Route path="/admin/announcements/new" element={<AnnouncementComposeContainer />} />
                <Route path="/admin/announcements/confirm" element={<BackButton />} />
            </Routes>,
            { route: "/admin/announcements/new?from=ann-1" },
        );

        expect(await screen.findByRole("textbox", { name: "件名" })).toHaveValue("予約の件名");
        expect(within(section("メール")).getByRole("textbox", { name: "本文" })).toHaveValue("予約の本文");
        expect(screen.getByRole("checkbox", { name: "重要なお知らせとして配信する" })).toBeChecked();
        expect(screen.getByRole("textbox", { name: "タイトル" })).toHaveValue("予約のタイトル");
        expect(within(section("お知らせ")).getByRole("textbox", { name: "本文" })).toHaveValue("予約のお知らせ本文");
        expect(screen.getByRole("group", { name: "掲載終了日" })).toHaveTextContent("2027/06/30");
        expect(screen.getByRole("combobox", { name: "種別" })).toHaveTextContent("サービス終了のお知らせ");
        for (const label of [
            "メールのみ",
            "お知らせのみ",
            "メールとお知らせ",
            "全ユーザー",
            "ユーザーを指定",
            "条件で絞り込み",
        ]) {
            expect(screen.getByRole("radio", { name: label })).not.toBeChecked();
        }
        expect(
            readRequests(protectedFetch, "GET").filter((r) => r.url === "/api/admin/announcements/ann-1"),
        ).toHaveLength(1);

        // 予約と違う決め方では、予約の利用者を入れず、退会の知らせも出さない
        await user.click(screen.getByRole("radio", { name: "全ユーザー" }));
        await user.click(screen.getByRole("radio", { name: "メールのみ" }));
        const checkbox = await screen.findByRole("checkbox", { name: "この 5 人にはお知らせで配信する" });
        expect(checkbox).not.toBeChecked();
        expect(screen.queryByText(/退会したユーザー/)).not.toBeInTheDocument();

        // 予約と同じ決め方を選ぶと、予約の利用者を入れ、退会した人を外したことを知らせる
        await user.click(screen.getByRole("radio", { name: "ユーザーを指定" }));
        expect(screen.getByText("退会したユーザー 2 人を選択から外しました。")).toBeInTheDocument();
        const table = screen.getByRole("table", { name: "選択したユーザー" });
        expect(
            within(table)
                .getAllByRole("row")
                .map((row) => row.textContent),
        ).toEqual(["鈴木 一郎ichiro@example.com"]);
        expect(useAnnouncementDraftStore.getState().draft.selectedUsers).toEqual([
            { id: "u-9", username: "鈴木 一郎", email: "ichiro@example.com" },
        ]);

        // 確認する画面から履歴で戻っても、予約の文を入れ直さず、直した書きかけを残す
        await user.clear(screen.getByRole("textbox", { name: "件名" }));
        await user.type(screen.getByRole("textbox", { name: "件名" }), "直した件名");
        await clickConfirm(user);
        await user.click(await screen.findByRole("button", { name: "戻る" }));
        expect(await screen.findByRole("textbox", { name: "件名" })).toHaveValue("直した件名");
        expect(screen.getByRole("radio", { name: "ユーザーを指定" })).toBeChecked();
    });

    it("入力にエラーがあると、いちばん上のエラーの欄まで画面を移す", async () => {
        const scrollTo = vi.spyOn(window, "scrollTo").mockImplementation(() => {});
        presetDraft({ ...mailDraft, channel: null, body: "" });
        const { user } = renderCompose();
        await screen.findByRole("radiogroup", { name: "配信方法" });
        // 配信方法の欄の見出しが、エラーのときに Mui-error のクラスが付く最初の要素になる
        const channelLabel = document.getElementById("announcement-channel-label") as HTMLElement;
        channelLabel.getBoundingClientRect = () => ({ top: 700 }) as DOMRect;

        await clickConfirm(user);

        expect(screen.getByText("配信方法を選択してください。")).toBeInTheDocument();
        expect(scrollTo).toHaveBeenCalledTimes(1);
        expect(scrollTo).toHaveBeenCalledWith({ top: 620, behavior: "smooth" });
        scrollTo.mockRestore();
    });
});

describe("AnnouncementComposeContainer の確認の画面への移り方", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        useAnnouncementDraftStore.getState().resetDraft();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(createComposeResponder() as typeof protectedFetch);
    });

    /** 受け取った location.state を出す、確認する画面の代わり */
    const ConfirmStub = () => <div>確認する画面 {JSON.stringify(useLocation().state)}</div>;

    it.each([
        {
            title: "URL で直接開いたときは、直接開いたことを確認の画面に渡す",
            route: "/admin/announcements/new",
            direct: true,
        },
        {
            title: "アプリの中で移ってきたときは、直接開いていないことを確認の画面に渡す",
            route: "/admin",
            direct: false,
        },
    ])("$title", async ({ route, direct }) => {
        presetDraft(mailDraft);
        const { user } = renderWithProviders(
            <Routes>
                <Route path="/admin" element={<Link to="/admin/announcements/new">新規配信へ</Link>} />
                <Route path="/admin/announcements/new" element={<AnnouncementComposeContainer />} />
                <Route path="/admin/announcements/confirm" element={<ConfirmStub />} />
            </Routes>,
            { route },
        );
        if (!direct) {
            await user.click(await screen.findByRole("link", { name: "新規配信へ" }));
        }

        await screen.findByRole("radiogroup", { name: "配信方法" });
        await user.click(screen.getByRole("button", { name: "確認画面へ" }));

        expect(
            await screen.findByText(`確認する画面 ${JSON.stringify({ composeOpenedDirectly: direct })}`),
        ).toBeInTheDocument();
    });
});
