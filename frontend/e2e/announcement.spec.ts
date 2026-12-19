import { expect, test, type Page, type Request } from "@playwright/test";

/**
 * 管理者がメールとお知らせを送る画面と、利用者がお知らせを読む画面を、通しで操作して確かめる
 *
 * スモークテストと同じく、バックエンドを起動せず、page.route で API の答えを作る。
 */

/** 答えの本文と状態の番号 */
type Reply = { status?: number; json?: unknown };

/** 「メソッド パス」ごとの答えを作る関数。パスは `/api/` から始まる URL のパスで、問い合わせの文字列は含めない */
type Handlers = Record<string, (request: Request) => Reply>;

/** ログインしている利用者 */
const baseUser = {
    id: "11111111-1111-1111-1111-111111111111",
    email: "user@example.com",
    username: "テスト利用者",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
};

/** 役割 ADMIN を持たない利用者 */
const generalUser = { ...baseUser, roles: ["USER"] };

/** 役割 ADMIN を持つ利用者 */
const adminUser = { ...baseUser, email: "admin@example.com", username: "管理者", roles: ["ADMIN", "USER"] };

/** 本番と同じ、用途が1つのカタログ */
const catalog = {
    purposes: [{ code: "SERVICE_END", label: "サービス終了のお知らせ" }],
    placeholders: [
        { key: "ユーザー名", label: "ユーザー名", description: "宛先の利用者の名前を入れます。", fallback: "ご利用者" },
    ],
    filters: [],
};

const templateOptions = [{ id: "tpl-1", name: "サービス終了のお知らせ(重要)" }];

const template = {
    id: "tpl-1",
    name: "サービス終了のお知らせ(重要)",
    subject: "【KeirekiPro】サービス終了のお知らせ",
    body: "{{ユーザー名}} 様\nKeirekiPro は2027年6月30日をもってサービスを終了いたします。",
    important: true,
    updatedAt: "2026-12-01T10:00:00+09:00",
};

/** 送る前の人数 */
const preview = {
    total: 1240,
    mailSend: 1200,
    mailUndeliverable: 25,
    mailOptedOut: 15,
    mayChange: false,
    recipients: [{ userId: "user-1", username: "山田 太郎", email: "taro@example.com" }],
};

/** 宛先1人から見た見え方 */
const rendered = {
    mail: { subject: "山田 太郎 様へのお知らせ", body: "山田 太郎 様\nメールの本文" },
    notice: { title: "山田 太郎 様向けのお知らせ", body: "山田 太郎 様\nお知らせの本文" },
};

/** 送った記録の中身(全員に送り終えた、メールとお知らせの送信)を作る */
const detail = (overrides: Record<string, unknown> = {}) => ({
    id: "ann-1",
    status: "sent",
    channel: "both",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
    audience: {
        type: "all",
        filterKey: "",
        filterLabel: "",
        filterValue: "",
        filterValueLabel: "",
        selectedUsers: [],
        withdrawnSelectedCount: 0,
    },
    mail: { subject: "メールの件名", body: "{{ユーザー名}} 様\nメールの本文", important: true },
    notice: { title: "お知らせのタイトル", body: "{{ユーザー名}} 様\nお知らせの本文", displayUntil: "2027-06-30" },
    notifyUndeliverable: false,
    scheduledAt: "2027-03-31T01:00:00Z",
    createdAt: "2027-03-20T06:02:00Z",
    createdBy: { username: "管理者 A", withdrawn: false },
    startedAt: "2027-03-31T01:01:00Z",
    finishedAt: "2027-03-31T01:30:00Z",
    cancelledAt: null,
    cancelledBy: null,
    noticeWithdrawnAt: null,
    noticeWithdrawnBy: null,
    noticeSkippedExpired: false,
    mailCounts: { delivered: 1012, failed: 31, pending: 5, unknown: 2, notSent: 190 },
    progress: { done: 1240, remaining: 0 },
    readCount: 684,
    ...overrides,
});

/** 送った記録の一覧の1行を作る */
const summary = (overrides: Record<string, unknown> = {}) => ({
    id: "ann-1",
    status: "sent",
    scheduledAt: "2027-02-10T03:00:00Z",
    startedAt: "2027-02-10T03:30:00Z",
    title: "【KeirekiPro】サービス終了のお知らせ",
    channel: "both",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
    createdBy: { username: "管理者 A", withdrawn: false },
    progress: null,
    ...overrides,
});

/** 宛先の表 */
const recipients = {
    items: [
        {
            username: "山田 太郎",
            email: "taro@example.com",
            withdrawn: false,
            mailStatus: "delivered",
            notSentReason: null,
        },
    ],
    total: 1,
};

/** 利用者を探したときの答え */
const searchResult = {
    items: [
        { id: "u-1", username: "山本 直樹", email: "naoki@example.com", createdAt: "2026-04-12T10:00:00+09:00" },
        { id: "u-2", username: "山口 さくら", email: "sakura@example.com", createdAt: "2026-05-03T10:00:00+09:00" },
    ],
};

/** 「全員」宛てのお知らせ */
const publicNotice = {
    id: "notice-1",
    title: "サービス終了のお知らせ",
    body: "KeirekiPro は2027年6月30日をもってサービスを終了いたします。",
    sentAt: "2027-03-31T10:01:00+09:00",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
};

/** 本文に URL を含む、利用者宛てのお知らせ */
const userNotice = {
    id: "notice-2",
    title: "バックアップのお願い",
    body: "テスト利用者 様\n手順は https://example.com/backup-guide をご覧ください。",
    sentAt: "2027-03-31T10:01:00+09:00",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
};

/**
 * `/api/` への要求に、決めた答えを返す
 * 決めていない要求には 500 を返し、その要求を unexpected に残す。テストの最後に unexpected が空であることを確かめる
 * @param page 画面
 * @param handlers 「メソッド パス」ごとの答え
 * @returns 届いた要求の「メソッド パス」と、決めていない要求の「メソッド パス」
 */
const mockApi = async (page: Page, handlers: Handlers): Promise<{ requests: string[]; unexpected: string[] }> => {
    const requests: string[] = [];
    const unexpected: string[] = [];
    await page.route("**/api/**", async (route) => {
        const request = route.request();
        const key = `${request.method()} ${new URL(request.url()).pathname}`;
        requests.push(key);
        const handler = handlers[key];
        if (handler === undefined) {
            unexpected.push(key);
            await route.fulfill({ status: 500, contentType: "application/json", body: "{}" });
            return;
        }
        const { status = 200, json } = handler(request);
        await route.fulfill({
            status,
            contentType: "application/json",
            body: json === undefined ? "" : JSON.stringify(json),
        });
    });
    return { requests, unexpected };
};

/** ログインした利用者が、どの画面でも送る要求への答え */
const signedInHandlers = (user: Record<string, unknown>, unreadCount = 0): Handlers => ({
    "GET /api/users/me": () => ({ json: user }),
    "GET /api/notices/unread-count": () => ({ json: { count: unreadCount } }),
});

/** 管理者が送る画面と確認する画面で送る要求への答え */
const composeHandlers = (): Handlers => ({
    ...signedInHandlers(adminUser),
    "GET /api/admin/announcement-catalog": () => ({ json: catalog }),
    "GET /api/admin/announcement-templates/options": () => ({ json: templateOptions }),
    "GET /api/admin/announcement-templates/tpl-1": () => ({ json: template }),
    "GET /api/admin/users": () => ({ json: searchResult }),
    "POST /api/admin/announcements/preview": () => ({ json: preview }),
    "POST /api/admin/announcements/preview/render": () => ({ json: rendered }),
    "POST /api/admin/announcements": () => ({ status: 201, json: detail({ id: "ann-9" }) }),
    "GET /api/admin/announcements/ann-9": () => ({ json: detail({ id: "ann-9" }) }),
    "GET /api/admin/announcements/ann-9/recipients": () => ({ json: recipients }),
});

test.describe("管理者のメールとお知らせ", () => {
    test("管理者でない利用者のメニューに管理が出ず、管理の画面の URL でページが見つからない画面が出る", async ({
        page,
    }) => {
        const api = await mockApi(page, signedInHandlers(generalUser));

        await page.goto("/user");
        await page.getByRole("button", { name: "menu", exact: true }).click();
        await expect(page.getByRole("menuitem", { name: "お問い合わせ" })).toBeVisible();
        await expect(page.getByRole("menuitem", { name: "管理" })).toHaveCount(0);

        await page.goto("/admin/announcements");
        await expect(page.getByText("404")).toBeVisible();
        await expect(page.getByRole("button", { name: "トップページへ戻るX" })).toBeVisible();
        expect(api.requests.filter((request) => request.includes("/api/admin/"))).toEqual([]);
        expect(api.unexpected).toEqual([]);
    });

    test("送る手段と配信対象を選ぶまで確認画面に進めず、選ぶと人数が出て、確定で配信詳細に移る", async ({ page }) => {
        const api = await mockApi(page, composeHandlers());

        await page.goto("/admin/announcements/new");
        for (const name of ["メールのみ", "お知らせのみ", "メールとお知らせ", "全ユーザー", "ユーザーを指定"]) {
            await expect(page.getByRole("radio", { name })).not.toBeChecked();
        }

        await page.getByRole("button", { name: "確認画面へ" }).click();
        await expect(page.getByText("配信方法を選択してください。")).toBeVisible();
        await expect(page.getByText("配信先を選択してください。")).toBeVisible();
        await expect(page).toHaveURL(/\/admin\/announcements\/new$/);

        await page.getByRole("radio", { name: "メールのみ" }).check();
        await page.getByRole("radio", { name: "全ユーザー" }).check();
        await page.getByRole("textbox", { name: "件名" }).fill("メンテナンスのお知らせ");
        await page.getByRole("textbox", { name: "本文" }).fill("{{ユーザー名}} 様\nメンテナンスを行います。");
        await page.getByRole("button", { name: "確認画面へ" }).click();

        await expect(page).toHaveURL(/\/admin\/announcements\/confirm$/);
        await expect(page.getByText("対象ユーザー").locator("..")).toContainText("1,241 人");
        await expect(page.getByText("メール配信", { exact: true }).locator("..")).toContainText("1,200 人");
        await expect(page.getByText("配信不可", { exact: true }).locator("..")).toContainText("25 人");
        await expect(page.getByText("メール受信停止中", { exact: true }).locator("..")).toContainText("15 人");
        expect(api.requests).not.toContain("POST /api/admin/announcements");

        await page.getByRole("button", { name: "配信する" }).click();
        await expect(page).toHaveURL(/\/admin\/announcements\/ann-9$/);
        await expect(page.getByRole("heading", { name: "配信内容" })).toBeVisible();
        expect(api.requests).toContain("POST /api/admin/announcements");
        expect(api.unexpected).toEqual([]);
    });

    test("テンプレートから入れた本文を書き換えて確定すると保存のしかたを尋ねる", async ({ page }) => {
        const api = await mockApi(page, composeHandlers());

        await page.goto("/admin/announcements/new");
        await page.getByRole("radio", { name: "メールのみ" }).check();
        await page.getByRole("combobox", { name: "テンプレート" }).click();
        await page.getByRole("option", { name: "サービス終了のお知らせ(重要)" }).click();
        const body = page.getByRole("textbox", { name: "本文" });
        await expect(body).toHaveValue(template.body);

        await body.fill(`${template.body}\n書き足した文`);
        await page.getByRole("radio", { name: "全ユーザー" }).check();
        await page.getByRole("button", { name: "確認画面へ" }).click();
        await expect(page).toHaveURL(/\/admin\/announcements\/confirm$/);
        await page.getByRole("button", { name: "配信する" }).click();

        const dialog = page.getByRole("dialog", { name: "テンプレートの保存" });
        await expect(dialog).toBeVisible();
        await expect(dialog.getByRole("radio", { name: "上書き保存X" })).toBeVisible();
        await expect(dialog.getByRole("radio", { name: "新しいテンプレートとして保存" })).toBeVisible();
        await expect(dialog.getByRole("button", { name: "保存しない" })).toBeVisible();
        expect(api.unexpected).toEqual([]);
    });

    test("配信詳細にメールとお知らせの文が出て、配信中の一覧の行に送り終えた数と全体の数が出る", async ({ page }) => {
        const api = await mockApi(page, {
            ...signedInHandlers(adminUser),
            "GET /api/admin/announcements": () => ({
                json: {
                    items: [
                        summary({
                            id: "ann-2",
                            status: "sending",
                            title: "メンテナンスのお知らせ",
                            progress: { done: 820, remaining: 230 },
                        }),
                        summary(),
                    ],
                    total: 2,
                },
            }),
            "GET /api/admin/announcements/ann-1": () => ({ json: detail() }),
            "GET /api/admin/announcements/ann-1/recipients": () => ({ json: recipients }),
        });

        await page.goto("/admin/announcements");
        await expect(page.getByRole("row", { name: /メンテナンスのお知らせ/ })).toContainText("配信中 821/1,050");

        await page.goto("/admin/announcements/ann-1");
        const mail = page.getByRole("table", { name: "メール", exact: true });
        await expect(mail).toContainText("メールの件名");
        await expect(mail).toContainText("メールの本文");
        const notice = page.getByRole("table", { name: "お知らせ", exact: true });
        await expect(notice).toContainText("お知らせのタイトル");
        await expect(notice).toContainText("お知らせの本文");
        expect(api.unexpected).toEqual([]);
    });

    test("候補にユーザー名とメールアドレスと登録日が出て、押すと表に足す", async ({ page }) => {
        const api = await mockApi(page, composeHandlers());

        await page.goto("/admin/announcements/new");
        await page.getByRole("radio", { name: "ユーザーを指定" }).check();
        await page.getByRole("combobox", { name: "ユーザー" }).fill("山");

        const option = page.getByRole("option", { name: /山本 直樹/ });
        await expect(option).toContainText("naoki@example.com");
        await expect(option).toContainText("登録日 2026/04/13");
        await option.click();

        const selected = page.getByRole("table", { name: "選択したユーザー" });
        await expect(selected).toContainText("山本 直樹");
        await expect(selected).toContainText("naoki@example.com");
        expect(api.requests).toContain("GET /api/admin/users");
        expect(api.unexpected).toEqual([]);
    });

    test("noticeSkippedExpired の配信詳細に案内が出て、掲載を終了するが出ない", async ({ page }) => {
        const api = await mockApi(page, {
            ...signedInHandlers(adminUser),
            "GET /api/admin/announcements/ann-1": () => ({ json: detail({ noticeSkippedExpired: true }) }),
            "GET /api/admin/announcements/ann-1/recipients": () => ({ json: recipients }),
        });

        await page.goto("/admin/announcements/ann-1");
        await expect(page.getByText("掲載終了日を過ぎていたため、お知らせは表示していません。X")).toBeVisible();
        await expect(page.getByRole("button", { name: "掲載を終了する" })).toHaveCount(0);
        expect(api.unexpected).toEqual([]);
    });

    test("読んでいないお知らせの数が出て、開くと既読の要求が送られ、URL がリンクになる", async ({ page }) => {
        let read = false;
        const api = await mockApi(page, {
            "GET /api/users/me": () => ({ json: generalUser }),
            "GET /api/notices/unread-count": () => ({ json: { count: read ? 0 : 1 } }),
            "GET /api/notices": () => ({
                json: {
                    items: [
                        {
                            id: userNotice.id,
                            title: userNotice.title,
                            sentAt: userNotice.sentAt,
                            purpose: userNotice.purpose,
                            read,
                        },
                    ],
                    total: 1,
                },
            }),
            "GET /api/notices/notice-2": () => ({ json: userNotice }),
            "POST /api/notices/notice-2/read": () => {
                read = true;
                return { status: 204 };
            },
        });

        await page.goto("/user");
        await page.getByRole("button", { name: "お知らせ(未読 1 件)" }).click();
        await expect(page).toHaveURL(/\/notices$/);
        await expect(page.getByRole("link", { name: userNotice.title })).toBeVisible();
        expect(api.requests).not.toContain("POST /api/notices/notice-2/read");

        const readRequest = page.waitForRequest(
            (request) => request.method() === "POST" && request.url().endsWith("/api/notices/notice-2/read"),
        );
        await page.getByRole("link", { name: userNotice.title }).click();
        await readRequest;

        const link = page.getByRole("link", { name: "https://example.com/backup-guide" });
        await expect(link).toHaveAttribute("href", "https://example.com/backup-guideX");
        await expect(link).toHaveAttribute("rel", "noopener noreferrer");
        await expect(page.getByRole("button", { name: "お知らせ", exact: true })).toBeVisible();
        expect(api.unexpected).toEqual([]);
    });

    test("ランディングページとログインの画面に全員宛てのお知らせが出る", async ({ page }) => {
        const api = await mockApi(page, {
            "GET /api/users/me": () => ({ status: 401, json: { message: "Unauthorized" } }),
            "GET /api/public/notices": () => ({ json: [publicNotice] }),
        });

        await page.goto("/");
        await expect(page.getByText(publicNotice.title, { exact: true })).toBeVisible();
        await expect(page.getByText(`${publicNotice.body}X`)).toBeVisible();

        await page.goto("/login");
        await expect(page.getByText(publicNotice.title, { exact: true })).toBeVisible();
        await expect(page.getByText(publicNotice.body)).toBeVisible();
        expect(api.requests).not.toContain("POST /api/notices/notice-1/read");
        expect(api.unexpected).toEqual([]);
    });
});
