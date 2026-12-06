import { expect, type Locator, type Page } from "@playwright/test";
import {
    APP_ORIGIN,
    RESUME_NAME,
    emailPasswordUser,
    inOrder,
    noContent,
    ok,
    providerOnlyUser,
    respond,
    resumeListReply,
    unauthenticated,
    unauthorized,
    userReply,
    type ApiFixture,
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

/** 入力に使う決めた値 */
const EMAIL = "user@example.com";
const PASSWORD = "Password123!";
const NEW_PASSWORD = "NewPassword456!";

/** 画面の宛先のパスを開く */
const open = async (page: Page, path: string): Promise<void> => {
    await page.goto(`${APP_ORIGIN}${path}`);
};

/**
 * 入力欄をラベルの文字で探す
 * MUI は、必須の入力欄のラベルの後ろに「 *」を付ける。Playwright はラベルの文字にこれも含めるので、後ろの「 *」を許して比べる
 */
const field = (page: Page, label: string): Locator => {
    const escaped = label.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return page.getByLabel(new RegExp(`^${escaped}(\\s*\\*)?$`));
};

/** 通知の欄に文が出たことを確かめる */
const expectNotification = async (page: Page, text: string): Promise<void> => {
    await expect(page.getByRole("alert").filter({ hasText: text })).toBeVisible();
};

/** 経歴書の一覧の画面が出たことを確かめる */
const expectResumeList = async (page: Page): Promise<void> => {
    await expect(page.getByText(RESUME_NAME, { exact: true })).toBeVisible();
    await expect(page).toHaveURL(`${APP_ORIGIN}/resume/list`);
};

/** ログインの画面でメールアドレスとパスワードを入れてログインのボタンを押す */
const submitLogin = async (page: Page): Promise<void> => {
    await open(page, "/login");
    await field(page, "メールアドレス").fill(EMAIL);
    await field(page, "パスワード").fill(PASSWORD);
    await page.getByRole("button", { name: "ログイン", exact: true }).click();
};

/** ログインの画面が出たことを確かめる */
const expectLoginPage = async (page: Page): Promise<void> => {
    await expect(page.getByRole("button", { name: "ログイン", exact: true })).toBeVisible();
    await expect(page).toHaveURL(`${APP_ORIGIN}/login`);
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
            await field(page, "ユーザー名").fill(emailPasswordUser.username);
            await field(page, "パスワード").fill(PASSWORD);
            await field(page, "パスワード（確認）").fill(PASSWORD);
            await page.getByRole("checkbox", { name: /利用規約/ }).check();
            await page.getByRole("checkbox", { name: /プライバシーポリシー/ }).check();
            await page.getByRole("button", { name: "登録", exact: true }).click();
            await expectNotification(page, "確認のメールを送りました。");
            await expectLoginPage(page);
        },
    },
    {
        name: "メールを確認する",
        fixture: () =>
            respond({
                "POST /api/auth/email-verification/verify": {
                    status: 200,
                    json: { result: "VERIFIED", passwordResetToken: null },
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
                "POST /api/users/me/email-password": {
                    status: 200,
                    json: { ...providerOnlyUser, hasPassword: true, pendingEmail: EMAIL },
                },
            }),
        run: async (page) => {
            await open(page, "/email-password/set");
            await field(page, "メールアドレス").fill(EMAIL);
            await field(page, "パスワード").fill(PASSWORD);
            await field(page, "パスワード（確認）").fill(PASSWORD);
            await page.getByRole("button", { name: "設定", exact: true }).click();
            await expectNotification(page, "確認のメールを送りました。");
            await expect(page).toHaveURL(`${APP_ORIGIN}/user`);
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
                "POST /api/auth/password/reset": noContent,
            }),
        run: async (page) => {
            await open(page, "/password/reset/regression-reset-token");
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
        name: "403 で最初の画面に移る",
        fixture: () =>
            respond({
                // 最初の画面に移ったあとの確認には、ログインしていない答えを返す
                "GET /api/users/me": inOrder(userReply(), unauthorized),
                "GET /api/resumes": { status: 403, json: { message: "Forbidden" } },
            }),
        run: async (page) => {
            await open(page, "/resume/list");
            await expect(page.getByRole("button", { name: "無料で始める", exact: true })).toBeVisible();
            await expect(page).toHaveURL(`${APP_ORIGIN}/`);
        },
    },
];
