import { expect, test, type Page } from "@playwright/test";

/**
 * 認証チェックAPI(GET /users/me)に未認証(401)を返させる
 *
 * バックエンドを起動しないため、モックしないとこのリクエストはネットワークエラーになる。
 * その場合、要求を送る共通の部品(apiClient)のエラーの扱いがサーバーエラー画面へ遷移させてしまい、
 * 目的の画面が描画されない。401であればリクエスト元がスキップ指定付きのため
 * トークンリフレッシュも走らず、未認証としてそのまま画面が描画される。
 */
const mockUnauthenticated = async (page: Page): Promise<void> => {
    await page.route("**/users/me", (route) =>
        route.fulfill({
            status: 401,
            contentType: "application/json",
            body: JSON.stringify({ message: "Unauthorized" }),
        }),
    );
};

/**
 * 読んでいないお知らせの数の API(GET /notices/unread-count)に、数は0と答えさせる
 *
 * ログインした画面は、上部の帯に出す数を取るためにこの要求を送る。
 * バックエンドを起動しないため、答えを決めないとこの要求は失敗し、共通のエラーの扱いが画面を移してしまう。
 */
const mockUnreadNoticeCount = async (page: Page): Promise<void> => {
    await page.route("**/notices/unread-count", (route) =>
        route.fulfill({
            status: 200,
            contentType: "application/json",
            body: JSON.stringify({ count: 0 }),
        }),
    );
};

/**
 * ログインしていない人に出すお知らせの API(GET /public/notices)に、お知らせは無いと答えさせる
 *
 * ランディングページとログインの画面は、「全員」宛てのお知らせを取るためにこの要求を送る。
 * バックエンドを起動しないため、答えを決めないとこの要求は失敗し、共通のエラーの扱いが画面を移してしまう。
 */
const mockPublicNotices = async (page: Page): Promise<void> => {
    await page.route("**/public/notices", (route) =>
        route.fulfill({
            status: 200,
            contentType: "application/json",
            body: JSON.stringify([]),
        }),
    );
};

/**
 * スモークテスト: アプリが起動して主要導線が描画されること
 *
 * バックエンド無しで成立する検証に限定する。
 */
test.describe("スモーク", () => {
    test.beforeEach(async ({ page }) => {
        await mockUnreadNoticeCount(page);
        await mockPublicNotices(page);
    });

    test("ログイン画面が描画され、未捕捉エラーが発生しないこと", async ({ page }) => {
        const pageErrors: Error[] = [];
        page.on("pageerror", (error) => pageErrors.push(error));

        await mockUnauthenticated(page);
        await page.goto("/login");

        await expect(page.getByRole("button", { name: "ログイン", exact: true })).toBeVisible();
        expect(pageErrors).toEqual([]);
    });

    test("利用規約ページが描画されること", async ({ page }) => {
        const pageErrors: Error[] = [];
        page.on("pageerror", (error) => pageErrors.push(error));

        await page.goto("/terms");

        await expect(page.getByText("利用規約").first()).toBeVisible();
        expect(pageErrors).toEqual([]);
    });
});
