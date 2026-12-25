import { expect, type Locator, type Page } from "@playwright/test";
import {
    APP_ORIGIN,
    COMPANY_NAME,
    RESUME_ID,
    RESUME_NAME,
    emailPasswordUser,
    emptyResumeListReply,
    fileReply,
    inOrder,
    noContent,
    ok,
    providerOnlyUser,
    respond,
    resumeDetail,
    resumeListReply,
    resumeReply,
    unauthenticated,
    unauthorized,
    userReply,
    type ApiFixture,
    type ApiReply,
} from "./fixtures";

/**
 * 比べる E2E のテストが動かす操作
 *
 * 操作の名前は、基準のファイル baseline/requests.json の鍵になる。
 * 名前を変えると基準と比べられなくなるので、名前を変えない。
 */
export type Operation = {
    /** 操作の名前。テストの名前と、基準のファイルの鍵に使う */
    name: string;
    /** 操作ごとに新しく作る決めた答え。答えに状態を持たせられるように、テストのたびに作り直す */
    fixture: () => ApiFixture;
    /** 利用者の操作。最後に、操作の結果の画面が出たことを確かめて終える */
    run: (page: Page) => Promise<void>;
};

const EMAIL = "user@example.com";
const PASSWORD = "Password123!";
const NEW_PASSWORD = "NewPassword456!";

const open = async (page: Page, path: string): Promise<void> => {
    await page.goto(`${APP_ORIGIN}${path}`);
};

/**
 * MUI は、必須の入力欄のラベルの後ろに「 *」を付ける。Playwright はラベルの文字にこれも含めるので、後ろの「 *」を許して比べる
 */
const field = (page: Page, label: string): Locator => {
    const escaped = label.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return page.getByLabel(new RegExp(`^${escaped}(\\s*\\*)?$`));
};

const expectNotification = async (page: Page, text: string): Promise<void> => {
    await expect(page.getByRole("alert").filter({ hasText: text })).toBeVisible();
};

const expectResumeList = async (page: Page): Promise<void> => {
    await expect(page.getByText(RESUME_NAME, { exact: true })).toBeVisible();
    await expect(page).toHaveURL(`${APP_ORIGIN}/resume/list`);
};

const submitLogin = async (page: Page): Promise<void> => {
    await open(page, "/login");
    await page.getByRole("button", { name: "パスワードでログイン", exact: true }).click();
    await field(page, "メールアドレス").fill(EMAIL);
    await field(page, "パスワード").fill(PASSWORD);
    await page.getByRole("button", { name: "ログイン", exact: true }).click();
};

const skipPasskeyInvite = async (page: Page): Promise<void> => {
    await expect(page).toHaveURL(`${APP_ORIGIN}/passkey/invite`);
    await page.getByRole("button", { name: "あとで登録する", exact: true }).click();
};

const expectLoginPage = async (page: Page): Promise<void> => {
    await expect(page.getByRole("button", { name: "パスキーでログイン", exact: true })).toBeVisible();
    await expect(page).toHaveURL(`${APP_ORIGIN}/login`);
};

const RESUME_API = `/api/resumes/${RESUME_ID}`;
const EXPORT_API = `${RESUME_API}/export`;
const BACKUP_API = `${RESUME_API}/backup`;

/** 答えのヘッダ Content-Disposition に入れる、日本語の名前 */
const PDF_FILE_NAME = `${RESUME_NAME}.pdf`;
const MARKDOWN_FILE_NAME = `${RESUME_NAME}.md`;
const BACKUP_FILE_NAME = `${RESUME_NAME}_backup.json`;

const PDF_BODY = "%PDF-1.4\n%%EOF\n";
const MARKDOWN_BODY = `# ${RESUME_NAME}\n`;
const BACKUP_BODY = JSON.stringify(resumeDetail);

const editPageReplies = () => ({
    "GET /api/users/me": userReply(),
    [`GET ${RESUME_API}`]: resumeReply(),
});

const listPageReplies = () => ({
    "GET /api/users/me": userReply(),
    "GET /api/resumes": resumeListReply,
});

const openEditPage = async (page: Page): Promise<void> => {
    await open(page, `/resume/${RESUME_ID}`);
    await expect(field(page, "職務経歴書名")).toHaveValue(RESUME_NAME);
};

/**
 * 操作の前に呼ぶ。PDF のプレビューの枠もダウンロードになることがあるので、名前は一覧で集める
 */
const recordDownloads = (page: Page): string[] => {
    const names: string[] = [];
    page.on("download", (download) => {
        names.push(download.suggestedFilename());
    });
    return names;
};

const expectDownloaded = async (names: string[], fileName: string): Promise<void> => {
    await expect.poll(() => names).toContain(fileName);
};

const chooseExport = async (page: Page, item: "PDFでエクスポート" | "Markdownでエクスポート"): Promise<void> => {
    await page.getByRole("button", { name: "エクスポート", exact: true }).click();
    await page.getByRole("menuitem", { name: item, exact: true }).click();
};

const openPdfPreview = async (page: Page): Promise<Locator> => {
    await chooseExport(page, "PDFでエクスポート");
    const dialog = page.getByRole("dialog").filter({ has: page.locator('iframe[title="PDFプレビュー"]') });
    await expect(dialog).toBeVisible();
    return dialog;
};

const exportPdfOperation = (name: string, reply: ApiReply, fileName: string): Operation => ({
    name,
    fixture: () =>
        respond({
            ...editPageReplies(),
            // プレビューを作る要求と、書き出す要求に、同じ答えを返す
            [`POST ${EXPORT_API}`]: reply,
        }),
    run: async (page) => {
        const downloads = recordDownloads(page);
        await openEditPage(page);
        const dialog = await openPdfPreview(page);
        await dialog.getByRole("button", { name: "エクスポート", exact: true }).click();
        await expectDownloaded(downloads, fileName);
    },
});

const openList = async (page: Page): Promise<void> => {
    await open(page, "/resume/list");
    await expectResumeList(page);
};

const backup = async (page: Page): Promise<void> => {
    await open(page, "/backup");
    await page.getByRole("combobox").click();
    await page.getByRole("option", { name: RESUME_NAME, exact: true }).click();
    await page.getByRole("button", { name: "バックアップ", exact: true }).click();
    await page.getByRole("dialog").getByRole("button", { name: "はい", exact: true }).click();
};

const NEW_RESUME_NAME = "比べるテストの新しい経歴書";

const NEW_COMPANY_NAME = "比べるテストの新しい会社";

const RESUME_NAME_ERROR = "職務経歴書名は50文字以内で入力してください。";

const submitCreateResume = async (page: Page): Promise<void> => {
    await open(page, "/resume/new");
    await field(page, "職務経歴書名").fill(NEW_RESUME_NAME);
    await page.getByRole("combobox").click();
    await page.getByRole("option", { name: RESUME_NAME, exact: true }).click();
    await page.getByRole("button", { name: "作成", exact: true }).click();
};

const createPageFixture = (createReply: ApiReply) => () =>
    respond({
        ...listPageReplies(),
        "POST /api/resumes": createReply,
        [`GET ${RESUME_API}`]: resumeReply(),
    });

const NEW_USERNAME = "比べるテストの新しい利用者";

/** 1ピクセルの PNG である */
const PROFILE_IMAGE = {
    name: "profile.png",
    mimeType: "image/png",
    buffer: Buffer.from(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=",
        "base64",
    ),
};

const googleLinkedUser = { ...emailPasswordUser, authProviders: ["google"] };

const RESET_TOKEN = "regression-reset-token";

const PASSKEY_TOKEN = "regression-passkey-token";

const passkeyEnrollmentFixture = () =>
    respond({
        "GET /api/users/me": unauthorized,
        "POST /api/auth/passkey/enrollment/verify": noContent,
    });

const openPasskeyEnrollment = async (page: Page): Promise<void> => {
    await open(page, `/passkey/reset/${PASSKEY_TOKEN}`);
    await expect(page.getByRole("button", { name: "パスキーを登録", exact: true })).toBeVisible();
};

const openUserSettings = async (page: Page): Promise<void> => {
    await open(page, "/user");
    await expect(field(page, "ユーザー名")).toHaveValue(emailPasswordUser.username);
};

/**
 * gtag は呼び出しの引数(arguments)を入れる。日時の値は毎回変わるので除く
 */
const readAnalytics = (page: Page): Promise<unknown[][]> =>
    page.evaluate(() => {
        const layer = (window as unknown as { dataLayer?: unknown[] }).dataLayer ?? [];
        return layer.map((entry) =>
            typeof entry === "object" && entry !== null && "length" in entry
                ? Array.from(entry as ArrayLike<unknown>).filter((value) => !(value instanceof Date))
                : [entry],
        );
    });

/**
 * 測定の仕組みの初期化と、画面の場所の設定と、画面を開いたことの3つを、同じパスで送ったかを見る
 */
const expectAnalyticsPage = async (page: Page, path: string): Promise<void> => {
    const location = `${APP_ORIGIN}${path}`;
    await expect
        .poll(() => readAnalytics(page))
        .toContainEqual(["event", "page_view", { page_path: path, page_location: location }]);
    const sent = await readAnalytics(page);
    expect(sent).toContainEqual(["config", expect.any(String), { send_page_view: false, page_location: location }]);
    expect(sent).toContainEqual(["set", { page_location: location }]);
};

export const operations: Operation[] = [
    {
        name: "最初の画面を開く",
        fixture: () => unauthenticated,
        run: async (page) => {
            await open(page, "/");
            await expect(page.getByRole("button", { name: "無料で始める", exact: true })).toBeVisible();
        },
    },
    {
        name: "ログインする",
        fixture: () =>
            respond({
                "GET /api/users/me": inOrder(unauthorized, userReply()),
                "POST /api/auth/login": ok,
                "GET /api/resumes": resumeListReply,
            }),
        run: async (page) => {
            await submitLogin(page);
            await skipPasskeyInvite(page);
            await expectResumeList(page);
        },
    },
    {
        name: "2段階認証で認証する",
        fixture: () =>
            respond({
                "GET /api/users/me": inOrder(
                    unauthorized,
                    userReply({ ...emailPasswordUser, twoFactorAuthEnabled: true }),
                ),
                "POST /api/auth/login": { status: 202, body: "" },
                "POST /api/auth/2fa/verify": ok,
                "GET /api/resumes": resumeListReply,
            }),
        run: async (page) => {
            await submitLogin(page);
            await expect(page).toHaveURL(`${APP_ORIGIN}/two-factor`);
            await page.locator('input[autocomplete="one-time-code"]').fill("123456");
            await page.getByRole("button", { name: "認証", exact: true }).click();
            await skipPasskeyInvite(page);
            await expectResumeList(page);
        },
    },
    {
        name: "会員を登録する",
        fixture: () =>
            respond({
                "GET /api/users/me": unauthorized,
                "POST /api/auth/register": { status: 202, body: "" },
            }),
        run: async (page) => {
            await open(page, "/register");
            await field(page, "メールアドレス").fill(EMAIL);
            await page.getByRole("checkbox", { name: /利用規約/ }).check();
            await page.getByRole("checkbox", { name: /プライバシーポリシー/ }).check();
            await page.getByRole("button", { name: "登録", exact: true }).click();
            await expectNotification(page, "メールを送りました。");
            await expectLoginPage(page);
        },
    },
    {
        name: "メールを確認する",
        fixture: () =>
            respond({
                "POST /api/auth/email-verification/verify": {
                    status: 200,
                    json: { result: "VERIFIED", passwordResetToken: null, passkeyRegistrationToken: null },
                },
            }),
        run: async (page) => {
            await open(page, "/email/verify#regression-email-token");
            await expect(
                page.getByText("メールアドレスの確認が済み、手続きが完了しました。ログインしてください。"),
            ).toBeVisible();
        },
    },
    {
        name: "メールとパスワードを設定する",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(providerOnlyUser),
                "POST /api/users/me/email": {
                    status: 200,
                    json: { ...providerOnlyUser, pendingEmail: EMAIL },
                },
            }),
        run: async (page) => {
            await open(page, "/email/set");
            await field(page, "メールアドレス").fill(EMAIL);
            await page.getByRole("button", { name: "設定", exact: true }).click();
            await expectNotification(page, "確認のメールを送りました。");
            await expect(page).toHaveURL(`${APP_ORIGIN}/user`);
            // 移った先の画面が答えを受け取って出し終わるまで待つ。待たないと、移った先の画面の要求と page_view を記録に入れるかどうかが毎回変わる
            await expect(field(page, "ユーザー名")).toHaveValue(providerOnlyUser.username);
        },
    },
    {
        name: "パスワードの再設定を依頼する",
        fixture: () =>
            respond({
                "GET /api/users/me": unauthorized,
                "POST /api/auth/password/reset/request": noContent,
            }),
        run: async (page) => {
            await open(page, "/password/reset");
            await field(page, "メールアドレス").fill(EMAIL);
            await page.getByRole("button", { name: "送信", exact: true }).click();
            await expectNotification(page, "パスワードリセット用メールを送信しました。");
        },
    },
    {
        name: "パスワードを再設定する",
        fixture: () =>
            respond({
                "GET /api/users/me": unauthorized,
                "POST /api/auth/password/reset/verify": noContent,
                "POST /api/auth/password/reset": { status: 200, json: { passkeyRegistrationToken: null } },
            }),
        run: async (page) => {
            await open(page, `/password/reset/${RESET_TOKEN}`);
            await field(page, "新しいパスワード").fill(NEW_PASSWORD);
            await field(page, "新しいパスワード(確認)").fill(NEW_PASSWORD);
            await page.getByRole("button", { name: "パスワードを変更", exact: true }).click();
            await expectNotification(page, "パスワードを変更しました。ログインしてください。");
            await expectLoginPage(page);
        },
    },
    {
        name: "パスワードを変更する",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(),
                "PATCH /api/users/me/password": noContent,
            }),
        run: async (page) => {
            await open(page, "/password/change");
            await field(page, "現在のパスワード").fill(PASSWORD);
            await field(page, "新しいパスワード").fill(NEW_PASSWORD);
            await page.getByRole("button", { name: "変更", exact: true }).click();
            await expectNotification(page, "パスワードを変更しました。");
        },
    },
    {
        name: "ログアウトする",
        fixture: () =>
            respond({
                // ログアウトのあとにログインの画面を開くときの確認には、ログインしていない答えを返す
                "GET /api/users/me": inOrder(userReply(), unauthorized),
                "GET /api/resumes": resumeListReply,
                "POST /api/auth/logout": noContent,
            }),
        run: async (page) => {
            await open(page, "/resume/list");
            await expectResumeList(page);
            await page.getByRole("button", { name: emailPasswordUser.username, exact: true }).click();
            await page.getByRole("menuitem", { name: "ログアウト", exact: true }).click();
            await expectLoginPage(page);
        },
    },
    {
        name: "期限切れで取り直して送り直す",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(),
                // 1回目はログインの期限切れを返し、取り直したあとの送り直しには一覧を返す
                "GET /api/resumes": inOrder(unauthorized, resumeListReply),
                "POST /api/auth/token/refresh": ok,
            }),
        run: async (page) => {
            await open(page, "/resume/list");
            await expectResumeList(page);
        },
    },
    {
        name: "期限切れで取り直せずにログインの画面に移る",
        fixture: () =>
            respond({
                // ログインの画面に移ったあとの確認には、ログインしていない答えを返す
                "GET /api/users/me": inOrder(userReply(), unauthorized),
                "GET /api/resumes": unauthorized,
                "POST /api/auth/token/refresh": unauthorized,
            }),
        run: async (page) => {
            await open(page, "/resume/list");
            await expectNotification(page, "ログインセッションの有効期限が切れました。もう一度ログインしてください。");
            await expectLoginPage(page);
        },
    },
    {
        name: "403 で今の画面に残り、通知を出す",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(),
                "GET /api/resumes": { status: 403, json: { message: "Forbidden" } },
            }),
        run: async (page) => {
            await open(page, "/resume/list");
            await expectNotification(page, "操作を受け付けられませんでした。ページを再読み込みして、もう一度お試しください。");
            await expect(page).toHaveURL(`${APP_ORIGIN}/resume/list`);
        },
    },
    {
        name: "経歴書の一覧を検索して並べ替える",
        fixture: () => respond(listPageReplies()),
        run: async (page) => {
            await open(page, "/resume/list");
            await expectResumeList(page);
            await page.getByPlaceholder("職務経歴書名で検索...").fill("一覧に無い経歴書");
            await expect(page.getByText("表示するデータがありません。")).toBeVisible();
            await page.getByPlaceholder("職務経歴書名で検索...").fill("");
            await expect(page.getByText(RESUME_NAME, { exact: true })).toBeVisible();
            await page.getByRole("button", { name: "作成日順", exact: true }).click();
            await page.getByRole("menuitem", { name: "名前順", exact: true }).click();
            await expect(page.getByRole("button", { name: "名前順", exact: true })).toBeVisible();
        },
    },
    {
        name: "経歴書を作成する",
        fixture: createPageFixture(resumeReply()),
        run: async (page) => {
            await submitCreateResume(page);
            await expectNotification(page, "職務経歴書を作成しました。");
            await expect(page).toHaveURL(`${APP_ORIGIN}/resume/${RESUME_ID}`);
            // 移った先の画面が答えを受け取って出し終わるまで待つ。待たないと、移った先の画面の要求と page_view を記録に入れるかどうかが毎回変わる
            await expect(field(page, "職務経歴書名")).toHaveValue(RESUME_NAME);
        },
    },
    {
        name: "経歴書の職歴を編集して保存する",
        fixture: () =>
            respond({
                ...editPageReplies(),
                [`PUT ${RESUME_API}/careers/${resumeDetail.careers[0].id}`]: resumeReply({
                    ...resumeDetail,
                    careers: [{ ...resumeDetail.careers[0], companyName: NEW_COMPANY_NAME }],
                }),
            }),
        run: async (page) => {
            await openEditPage(page);
            await page.getByRole("tab", { name: "職歴", exact: true }).click();
            await page.getByText(COMPANY_NAME, { exact: true }).click();
            await field(page, "会社名").fill(NEW_COMPANY_NAME);
            await page.getByRole("button", { name: "職歴情報を保存", exact: true }).click();
            await expectNotification(page, "職歴を更新しました。");
        },
    },
    {
        name: "経歴書の基本情報を保存する",
        fixture: () =>
            respond({
                ...editPageReplies(),
                [`PUT ${RESUME_API}/basic`]: resumeReply({ ...resumeDetail, resumeName: NEW_RESUME_NAME }),
            }),
        run: async (page) => {
            await openEditPage(page);
            await field(page, "職務経歴書名").fill(NEW_RESUME_NAME);
            // 下のメニューの保存のボタンを押す。区分の見出しの保存のボタンの名前は「基本情報を保存」である
            await page.getByRole("button", { name: "保存", exact: true }).click();
            await expectNotification(page, "基本情報を保存しました。");
        },
    },
    {
        name: "経歴書の基本情報を自動で保存する",
        fixture: () =>
            respond({
                ...editPageReplies(),
                [`PUT ${RESUME_API}/basic`]: resumeReply({ ...resumeDetail, lastName: "佐藤" }),
            }),
        run: async (page) => {
            await openEditPage(page);
            await expect(page.getByRole("switch", { name: "自動保存", exact: true })).toBeChecked();
            const saveStatus = page.getByRole("status");
            await expect(saveStatus).toContainText("保存済み");
            await field(page, "姓").fill("佐藤");
            await expect(saveStatus).toContainText("未保存の変更があります");
            // 画面は、最後に打ってから5秒たつと保存する
            await expect(saveStatus).toContainText("保存済み", { timeout: 15_000 });
            await expect(page.getByRole("alert")).toHaveCount(0);
        },
    },
    {
        name: "一覧から経歴書を削除する",
        fixture: () =>
            respond({
                ...listPageReplies(),
                // 削除したあとに取り直す一覧には、経歴書が無い答えを返す
                "GET /api/resumes": inOrder(resumeListReply, emptyResumeListReply),
                [`DELETE ${RESUME_API}`]: noContent,
            }),
        run: async (page) => {
            await openList(page);
            await page.getByText(RESUME_NAME, { exact: true }).hover();
            await page.getByRole("button", { name: "削除", exact: true }).click();
            await page.getByRole("dialog").getByRole("button", { name: "はい", exact: true }).click();
            await expectNotification(page, "職務経歴書を削除しました。");
            await expect(page.getByText(RESUME_NAME, { exact: true })).toBeHidden();
        },
    },
    {
        name: "編集の画面から経歴書を削除する",
        fixture: () =>
            respond({
                ...editPageReplies(),
                [`DELETE ${RESUME_API}`]: noContent,
                "GET /api/resumes": emptyResumeListReply,
            }),
        run: async (page) => {
            await openEditPage(page);
            await page.getByRole("button", { name: "職務経歴書を削除", exact: true }).click();
            await page.getByRole("dialog").getByRole("button", { name: "はい", exact: true }).click();
            await expectNotification(page, "職務経歴書を削除しました。");
            await expect(page).toHaveURL(`${APP_ORIGIN}/resume/list`);
            // 移った先の画面が答えを受け取って出し終わるまで待つ。待たないと、移った先の画面の要求と page_view を記録に入れるかどうかが毎回変わる
            await expect(page.getByText("表示するデータがありません。", { exact: true })).toBeVisible();
        },
    },
    {
        name: "PDF のプレビューを作り直して閉じる",
        fixture: () =>
            respond({
                ...editPageReplies(),
                [`POST ${EXPORT_API}`]: fileReply("application/pdf", PDF_BODY),
            }),
        run: async (page) => {
            await openEditPage(page);
            const dialog = await openPdfPreview(page);
            // 窓を閉じると作り直しの要求が取り消されるので、答えが届くのを待ってから閉じる
            const refreshed = page.waitForResponse(
                (response) => new URL(response.url()).pathname === EXPORT_API && response.request().method() === "POST",
            );
            await dialog.getByRole("button", { name: "プレビュー更新", exact: true }).click();
            await refreshed;
            await dialog.getByRole("button", { name: "とじる", exact: true }).click();
            await expect(dialog).toBeHidden();
        },
    },
    exportPdfOperation(
        "PDF を書き出し、ヘッダの名前で保存させる",
        fileReply("application/pdf", PDF_BODY, PDF_FILE_NAME),
        PDF_FILE_NAME,
    ),
    exportPdfOperation(
        "PDF を書き出し、ヘッダが無ければ既定の名前で保存させる",
        fileReply("application/pdf", PDF_BODY),
        "resume.pdf",
    ),
    {
        name: "Markdown を書き出し、ヘッダの名前で保存させる",
        fixture: () =>
            respond({
                ...editPageReplies(),
                [`GET ${EXPORT_API}`]: fileReply("text/markdown; charset=UTF-8", MARKDOWN_BODY, MARKDOWN_FILE_NAME),
            }),
        run: async (page) => {
            const downloads = recordDownloads(page);
            await openEditPage(page);
            await chooseExport(page, "Markdownでエクスポート");
            await expectDownloaded(downloads, MARKDOWN_FILE_NAME);
        },
    },
    {
        name: "一覧から Markdown を書き出し、ヘッダが無ければ既定の名前で保存させる",
        fixture: () =>
            respond({
                ...listPageReplies(),
                [`GET ${EXPORT_API}`]: fileReply("text/markdown; charset=UTF-8", MARKDOWN_BODY),
            }),
        run: async (page) => {
            const downloads = recordDownloads(page);
            // スマートフォンの幅では、操作の列の代わりに「…」のメニューが出る
            await page.setViewportSize({ width: 390, height: 844 });
            await openList(page);
            await page.getByRole("button", { name: "職務経歴書メニューを開く", exact: true }).click();
            await page.getByRole("menuitem", { name: "Markdownでエクスポート", exact: true }).click();
            await expectDownloaded(downloads, "resume.md");
        },
    },
    {
        name: "バックアップし、ヘッダの名前で保存させる",
        fixture: () =>
            respond({
                ...listPageReplies(),
                [`GET ${BACKUP_API}`]: fileReply("application/json", BACKUP_BODY, BACKUP_FILE_NAME),
            }),
        run: async (page) => {
            const downloads = recordDownloads(page);
            await backup(page);
            await expectDownloaded(downloads, BACKUP_FILE_NAME);
        },
    },
    {
        name: "バックアップし、ヘッダが無ければ既定の名前で保存させる",
        fixture: () =>
            respond({
                ...listPageReplies(),
                [`GET ${BACKUP_API}`]: fileReply("application/json", BACKUP_BODY),
            }),
        run: async (page) => {
            const downloads = recordDownloads(page);
            await backup(page);
            await expectDownloaded(downloads, "resume_backup.json");
        },
    },
    {
        name: "バックアップから戻す",
        fixture: () =>
            respond({
                ...listPageReplies(),
                "POST /api/resumes/restore": resumeReply(),
                [`GET ${RESUME_API}`]: resumeReply(),
            }),
        run: async (page) => {
            await open(page, "/backup");
            await page.locator('input[type="file"]').setInputFiles({
                name: "backup.json",
                mimeType: "application/json",
                buffer: Buffer.from(BACKUP_BODY),
            });
            await page.getByRole("button", { name: "リストア", exact: true }).click();
            await expectNotification(page, "職務経歴書をリストアしました。");
            await expect(page).toHaveURL(`${APP_ORIGIN}/resume/${RESUME_ID}`);
            // 移った先の画面が答えを受け取って出し終わるまで待つ。待たないと、移った先の画面の要求と page_view を記録に入れるかどうかが毎回変わる
            await expect(field(page, "職務経歴書名")).toHaveValue(RESUME_NAME);
        },
    },
    {
        name: "400 の文を入力欄のそばに出す",
        fixture: createPageFixture({
            status: 400,
            json: { message: "入力内容に誤りがあります。", errors: { resumeName: [RESUME_NAME_ERROR] } },
        }),
        run: async (page) => {
            await submitCreateResume(page);
            await expect(field(page, "職務経歴書名")).toHaveAccessibleDescription(new RegExp(RESUME_NAME_ERROR));
            await expect(page).toHaveURL(`${APP_ORIGIN}/resume/new`);
        },
    },
    {
        name: "500 で通知を出す",
        fixture: createPageFixture({ status: 500, json: { message: "Internal Server Error" } }),
        run: async (page) => {
            await submitCreateResume(page);
            await expectNotification(page, "システムエラーが発生しました。時間をおいて再度お試しください。");
        },
    },
    {
        name: "503 でメンテナンスの画面に移る",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(),
                "GET /api/resumes": { status: 503, json: { message: "Service Unavailable" } },
            }),
        run: async (page) => {
            await open(page, "/resume/list");
            await expect(page).toHaveURL(`${APP_ORIGIN}/maintenance`);
            // 見出しは、開いた時刻が営業時間かどうかで変わる
            await expect(
                page.getByRole("heading", { name: /^(ただいまご利用いただけません|メンテナンス中)$/ }),
            ).toBeVisible();
        },
    },
    {
        name: "利用者の情報を更新する",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(),
                "PUT /api/users/me": userReply({ ...emailPasswordUser, username: NEW_USERNAME }),
            }),
        run: async (page) => {
            await openUserSettings(page);
            await field(page, "ユーザー名").fill(NEW_USERNAME);
            // 利用者と同じく、カメラのボタンを押してファイルを選ぶ
            const chooser = page.waitForEvent("filechooser");
            await page.getByRole("button", { name: "プロフィール画像を変更", exact: true }).click();
            await (await chooser).setFiles(PROFILE_IMAGE);
            await page.getByRole("button", { name: "保存", exact: true }).click();
            await expectNotification(page, "ユーザー情報を更新しました。");
            // 画面の上の利用者のメニューは、答えに入った利用者の名前に変わる
            await expect(page.getByRole("button", { name: NEW_USERNAME, exact: true })).toBeVisible();
        },
    },
    {
        name: "二段階認証とお知らせメールのスイッチを切り替える",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(),
                "PUT /api/users/me": userReply({
                    ...emailPasswordUser,
                    twoFactorAuthEnabled: true,
                    adminMailOptIn: false,
                }),
            }),
        run: async (page) => {
            await openUserSettings(page);
            await page.getByRole("tab", { name: "ログイン方法", exact: true }).click();
            await page.getByRole("switch", { name: "二段階認証", exact: true }).click();
            await expectNotification(page, "二段階認証を有効にしました。");
            await page.getByRole("tab", { name: "お知らせと退会", exact: true }).click();
            // 1つ目の答えで受信も無効になっているので、押すと有効にする要求を送る
            await page.getByRole("switch", { name: "お知らせメール", exact: true }).click();
            await expectNotification(page, "お知らせメールの受信を有効にしました。");
        },
    },
    {
        name: "認証の方法の連携を解除する",
        fixture: () =>
            respond({
                "GET /api/users/me": userReply(googleLinkedUser),
                "DELETE /api/users/me/auth-provider/google": noContent,
            }),
        run: async (page) => {
            await openUserSettings(page);
            await page.getByRole("tab", { name: "ログイン方法", exact: true }).click();
            const removeButton = page.getByRole("button", { name: "Googleの連携を解除する", exact: true });
            await removeButton.click();
            await expectNotification(page, "連携を解除しました。");
            await expect(removeButton).toHaveCount(0);
        },
    },
    {
        name: "問い合わせの画面を開くと準備中と知らせて前の画面に戻る",
        fixture: () => respond(listPageReplies()),
        run: async (page) => {
            // 今の問い合わせの画面は、開いたときに準備中の知らせを出し、前の画面に戻る
            await open(page, "/resume/list");
            await expectResumeList(page);
            const alert = page.waitForEvent("dialog");
            await page.getByRole("button", { name: "menu", exact: true }).click();
            await page.getByRole("menuitem", { name: "お問い合わせ", exact: true }).click();
            const shown = await alert;
            expect(shown.message()).toBe("現在、この機能は準備中です。");
            await shown.accept();
            await expectResumeList(page);
        },
    },
    {
        name: "問い合わせの文字列と # のあとを送らない",
        fixture: () => unauthenticated,
        run: async (page) => {
            await open(page, "/login?error=unverified_email#form");
            await expect(page.getByRole("button", { name: "パスキーでログイン", exact: true })).toBeVisible();
            await expectAnalyticsPage(page, "/login");
            const sent = JSON.stringify(await readAnalytics(page));
            expect(sent).not.toContain("unverified_email");
            expect(sent).not.toContain("#form");
        },
    },
    {
        name: "再設定の画面では /password/reset/:token を送る",
        fixture: () =>
            respond({
                "GET /api/users/me": unauthorized,
                "POST /api/auth/password/reset/verify": noContent,
            }),
        run: async (page) => {
            await open(page, `/password/reset/${RESET_TOKEN}`);
            await expect(field(page, "新しいパスワード")).toBeVisible();
            await expectAnalyticsPage(page, "/password/reset/:token");
            expect(JSON.stringify(await readAnalytics(page))).not.toContain(RESET_TOKEN);
        },
    },
    {
        name: "パスキーの再登録の画面では /passkey/reset/:token を送る",
        fixture: passkeyEnrollmentFixture,
        run: async (page) => {
            await openPasskeyEnrollment(page);
            await expectAnalyticsPage(page, "/passkey/reset/:token");
            expect(JSON.stringify(await readAnalytics(page))).not.toContain(PASSKEY_TOKEN);
        },
    },
];

export type Screen = {
    /** `frontend/src/config/paths.ts` の行き先 */
    path: string;
    /** 写真のファイルの名前に使う、行き先の短い名前 */
    id: string;
    fixture: () => ApiFixture;
    /** 画面を開き、画面の中身が出るまで待つ */
    open: (page: Page) => Promise<void>;
};

const expectHeading = async (page: Page, name: string): Promise<void> => {
    await expect(page.getByRole("heading", { name, exact: true })).toBeVisible();
};

const signedInReplies = () => ({ "GET /api/users/me": userReply() });

/** `frontend/src/config/paths.ts` の行き先のうち、管理の画面とお知らせの画面を除く行き先の画面 */
export const screens: Screen[] = [
    {
        path: "/",
        id: "top",
        fixture: () => unauthenticated,
        open: async (page) => {
            await open(page, "/");
            await expect(page.getByRole("button", { name: "無料で始める", exact: true })).toBeVisible();
        },
    },
    {
        path: "/login",
        id: "login",
        fixture: () => unauthenticated,
        open: async (page) => {
            await open(page, "/login");
            await expectLoginPage(page);
        },
    },
    {
        path: "/register",
        id: "register",
        fixture: () => unauthenticated,
        open: async (page) => {
            await open(page, "/register");
            await expect(page.getByRole("button", { name: "登録", exact: true })).toBeVisible();
        },
    },
    {
        path: "/password/reset",
        id: "password-reset-request",
        fixture: () => unauthenticated,
        open: async (page) => {
            await open(page, "/password/reset");
            await expect(page.getByRole("button", { name: "送信", exact: true })).toBeVisible();
        },
    },
    {
        path: "/password/reset/:token",
        id: "password-reset",
        fixture: () =>
            respond({
                "GET /api/users/me": unauthorized,
                "POST /api/auth/password/reset/verify": noContent,
            }),
        open: async (page) => {
            await open(page, `/password/reset/${RESET_TOKEN}`);
            await expect(field(page, "新しいパスワード")).toBeVisible();
        },
    },
    {
        path: "/password/change",
        id: "password-change",
        fixture: () => respond(signedInReplies()),
        open: async (page) => {
            await open(page, "/password/change");
            await expect(field(page, "現在のパスワード")).toBeVisible();
        },
    },
    {
        path: "/email/verify",
        id: "email-verify",
        fixture: () =>
            respond({
                "POST /api/auth/email-verification/verify": {
                    status: 200,
                    json: { result: "VERIFIED", passwordResetToken: null, passkeyRegistrationToken: null },
                },
            }),
        open: async (page) => {
            await open(page, "/email/verify#regression-email-token");
            await expect(
                page.getByText("メールアドレスの確認が済み、手続きが完了しました。ログインしてください。"),
            ).toBeVisible();
        },
    },
    {
        path: "/email/set",
        id: "email-set",
        fixture: () => respond({ "GET /api/users/me": userReply(providerOnlyUser) }),
        open: async (page) => {
            await open(page, "/email/set");
            await expect(page.getByRole("button", { name: "設定", exact: true })).toBeVisible();
        },
    },
    {
        path: "/passkey/reset",
        id: "passkey-reset-request",
        fixture: () => unauthenticated,
        open: async (page) => {
            await open(page, "/passkey/reset");
            await expect(page.getByRole("button", { name: "送信", exact: true })).toBeVisible();
        },
    },
    {
        path: "/passkey/reset/:token",
        id: "passkey-reset",
        fixture: passkeyEnrollmentFixture,
        open: openPasskeyEnrollment,
    },
    {
        path: "/passkey/invite",
        id: "passkey-invite",
        fixture: () => respond(signedInReplies()),
        open: async (page) => {
            await open(page, "/passkey/invite");
            await expect(page.getByRole("button", { name: "あとで登録する", exact: true })).toBeVisible();
        },
    },
    {
        path: "/passkey/register",
        id: "passkey-register",
        fixture: () =>
            respond({
                "GET /api/users/me": unauthorized,
                "POST /api/auth/2fa/verify": { status: 202, json: { passkeyRegistrationToken: PASSKEY_TOKEN } },
            }),
        open: async (page) => {
            // 登録に使う値は2段階認証の答えで受け取るので、URL を直に開くとログイン画面に戻される
            await open(page, "/two-factor");
            await page.locator('input[autocomplete="one-time-code"]').fill("123456");
            await page.getByRole("button", { name: "認証", exact: true }).click();
            await expect(page).toHaveURL(`${APP_ORIGIN}/passkey/register`);
            await expect(page.getByRole("button", { name: "パスキーを登録", exact: true })).toBeVisible();
        },
    },
    {
        path: "/two-factor",
        id: "two-factor",
        fixture: () => unauthenticated,
        open: async (page) => {
            await open(page, "/two-factor");
            await expectHeading(page, "2段階認証");
            await expect(page.getByLabel("verification input", { exact: true })).toBeAttached();
        },
    },
    {
        path: "/resume/list",
        id: "resume-list",
        fixture: () => respond(listPageReplies()),
        open: async (page) => {
            await open(page, "/resume/list");
            await expectResumeList(page);
        },
    },
    {
        path: "/resume/new",
        id: "resume-new",
        fixture: () => respond(listPageReplies()),
        open: async (page) => {
            await open(page, "/resume/new");
            await expectHeading(page, "職務経歴書の新規作成");
        },
    },
    {
        path: "/resume/:id",
        id: "resume-edit",
        fixture: () => respond(editPageReplies()),
        open: openEditPage,
    },
    {
        path: "/backup",
        id: "backup",
        fixture: () => respond(listPageReplies()),
        open: async (page) => {
            await open(page, "/backup");
            // 画面の見出しのほかに、バックアップの欄にも同じ名前の見出しがあるので、欄の見出しは「リストア」で待つ
            await expect(page.getByRole("heading", { name: "バックアップ", exact: true, level: 4 })).toBeVisible();
            await expectHeading(page, "リストア");
        },
    },
    {
        path: "/user",
        id: "user",
        fixture: () => respond(signedInReplies()),
        open: openUserSettings,
    },
    {
        path: "/contact",
        id: "contact",
        fixture: () => respond(signedInReplies()),
        open: async (page) => {
            // 今の問い合わせの画面は、開くと準備中の知らせを出し、前の画面に戻る。
            // 問い合わせの画面の見た目を撮るため、知らせを閉じ、前の画面に戻る処理だけを止める。
            // 知らせと前の画面に戻る動きは、操作「問い合わせの画面を開くと準備中と知らせて前の画面に戻る」が確かめる
            await page.addInitScript(() => {
                window.history.back = () => undefined;
            });
            // 知らせが画面の読み込みの途中に出ても止まらないように、画面を開く前から閉じる用意をする
            const accepted = page.waitForEvent("dialog").then((dialog) => dialog.accept());
            await open(page, "/contact");
            await accepted;
            await expectHeading(page, "お問い合わせ");
        },
    },
    {
        path: "/terms",
        id: "terms",
        fixture: () => respond({}),
        open: async (page) => {
            await open(page, "/terms");
            await expectHeading(page, "利用規約");
        },
    },
    {
        path: "/privacy",
        id: "privacy",
        fixture: () => respond({}),
        open: async (page) => {
            await open(page, "/privacy");
            await expectHeading(page, "プライバシーポリシー");
        },
    },
    {
        path: "/500",
        id: "server-error",
        fixture: () => respond({}),
        open: async (page) => {
            await open(page, "/500");
            await expectHeading(page, "サーバーで問題が発生しました");
        },
    },
    {
        path: "/maintenance",
        id: "maintenance",
        fixture: () => respond({}),
        open: async (page) => {
            await open(page, "/maintenance");
            await expect(
                page.getByRole("heading", { name: /^(ただいまご利用いただけません|メンテナンス中)$/ }),
            ).toBeVisible();
        },
    },
];
