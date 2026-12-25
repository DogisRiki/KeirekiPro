import { expect, test, type Page } from "@playwright/test";

import { addAuthenticator, CHALLENGE, creationOptions, readClientData } from "./passkeys";

/**
 * 確認のリンクの画面、ログインの画面、ユーザー設定の画面で、メールアドレスの確認の文とボタンが出ることを確かめる
 *
 * スモークテストと同じく、バックエンドを起動せず、page.route で API の応答を作る。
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

const mockAuthenticated = async (
    page: Page,
    user: { email: string | null; emailVerified: boolean; pendingEmail: string | null; authProviders?: string[] },
): Promise<void> => {
    await page.route("**/users/me", (route) =>
        route.fulfill({
            status: 200,
            contentType: "application/json",
            body: JSON.stringify({
                id: "11111111-1111-1111-1111-111111111111",
                username: "テスト利用者",
                profileImage: null,
                twoFactorAuthEnabled: false,
                hasPassword: true,
                authProviders: [],
                roles: ["USER"],
                passkeys: [],
                ...user,
            }),
        }),
    );
};

/**
 * ログインした画面は、ヘッダーに出す数を取るためにこのリクエストを送る。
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

const verificationCases = [
    {
        result: "VERIFIED",
        passwordResetToken: null,
        message: "メールアドレスの確認が済み、手続きが完了しました。ログインしてください。",
        button: "ログイン画面へ",
    },
    {
        result: "REGISTRATION_READY",
        passwordResetToken: null,
        message:
            "ユーザー名を決めて、パスキーを登録してください。パスキーを登録すると、指紋認証や顔認証、端末のPINでログインできます。",
        button: "パスキーを登録",
    },
    {
        result: "PASSWORD_RESET_READY",
        passwordResetToken: "reset-token",
        message: "メールアドレスの確認が済みました。続けて新しいパスワードを設定してください。",
        button: "パスワードを変更",
    },
    {
        result: "ALREADY_VERIFIED",
        passwordResetToken: null,
        message: "メールアドレスの確認はすでに済んでいます。ログインしてください。",
        button: "ログイン画面へ",
    },
    {
        result: "EXPIRED",
        passwordResetToken: null,
        message: "このリンクは使えなくなっています。確認のメールを送り直してください。",
        button: "確認のメールを送り直す",
    },
    {
        result: "REGISTRATION_GONE",
        passwordResetToken: null,
        message: "このリンクは使えなくなっています。お手数ですが、もう一度登録してください。",
        link: "登録の画面へ",
    },
    {
        result: "EMAIL_TAKEN",
        passwordResetToken: null,
        message: "このメールアドレスは、すでにほかのアカウントが使っているため、使えません。",
    },
    {
        result: "INVALID",
        passwordResetToken: null,
        message: "このリンクは正しくありません。",
    },
] as const;

test.describe("メールアドレスの確認", () => {
    test.beforeEach(async ({ page }) => {
        await mockUnreadNoticeCount(page);
        await mockPublicNotices(page);
    });

    test.describe("確認のリンクの画面が result ごとに決まった文とボタンを出す", () => {
        for (const c of verificationCases) {
            test(`${c.result} の文とボタンを出し、リンクのトークンを API に送ること`, async ({ page }) => {
                const pageErrors: Error[] = [];
                page.on("pageerror", (error) => pageErrors.push(error));

                const sentTokens: string[] = [];
                await page.route("**/auth/email-verification/verify", (route) => {
                    sentTokens.push((route.request().postDataJSON() as { token: string }).token);
                    return route.fulfill({
                        status: 200,
                        contentType: "application/json",
                        body: JSON.stringify({
                            result: c.result,
                            passwordResetToken: c.passwordResetToken,
                            passkeyRegistrationToken: null,
                        }),
                    });
                });

                await page.goto("/email/verify#link-token");

                await expect(page.getByText(c.message)).toBeVisible();
                if ("button" in c) {
                    await expect(page.getByRole("button", { name: c.button, exact: true })).toBeVisible();
                }
                if ("link" in c) {
                    await expect(page.getByRole("link", { name: c.link, exact: true })).toBeVisible();
                }
                expect(sentTokens).toEqual(["link-token"]);
                // トークンをアドレスバーに残さない
                expect(new URL(page.url()).hash).toBe("");
                expect(pageErrors).toEqual([]);
            });
        }
    });

    test("パスキーの登録し直しの確認のリンクなら、登録し直しの画面に移ること", async ({ page }) => {
        const pageErrors: Error[] = [];
        page.on("pageerror", (error) => pageErrors.push(error));

        await mockUnauthenticated(page);
        await page.route("**/auth/email-verification/verify", (route) =>
            route.fulfill({
                status: 200,
                contentType: "application/json",
                body: JSON.stringify({
                    result: "PASSKEY_ENROLLMENT_READY",
                    passwordResetToken: null,
                    passkeyRegistrationToken: "enrollment-token",
                }),
            }),
        );
        const sentTokens: string[] = [];
        await page.route("**/auth/passkey/enrollment/verify", (route) => {
            sentTokens.push((route.request().postDataJSON() as { token: string }).token);
            return route.fulfill({ status: 204 });
        });

        await page.goto("/email/verify#link-token");

        await expect(page.getByRole("heading", { name: "パスキーの再登録", exact: true })).toBeVisible();
        await expect(page.getByRole("button", { name: "パスキーを登録", exact: true })).toBeVisible();
        expect(sentTokens).toEqual(["enrollment-token"]);
        expect(pageErrors).toEqual([]);
    });

    test("登録の確認のリンクの画面で、ユーザー名を決めてパスキーを作ると、登録が終わったことを出すこと", async ({
        page,
    }) => {
        const pageErrors: Error[] = [];
        page.on("pageerror", (error) => pageErrors.push(error));

        await addAuthenticator(page);
        await page.route("**/auth/email-verification/verify", (route) =>
            route.fulfill({
                status: 200,
                contentType: "application/json",
                body: JSON.stringify({
                    result: "REGISTRATION_READY",
                    passwordResetToken: null,
                    passkeyRegistrationToken: null,
                }),
            }),
        );
        const sentOptionsBodies: unknown[] = [];
        await page.route("**/auth/register/options", (route) => {
            sentOptionsBodies.push(route.request().postDataJSON());
            return route.fulfill({
                status: 200,
                contentType: "application/json",
                body: JSON.stringify({ result: "REGISTRATION_READY", publicKey: creationOptions }),
            });
        });
        const sentBodies: { credential: { response: { clientDataJSON: string } } }[] = [];
        await page.route("**/auth/register/complete", (route) => {
            sentBodies.push(route.request().postDataJSON() as (typeof sentBodies)[number]);
            return route.fulfill({
                status: 200,
                contentType: "application/json",
                body: JSON.stringify({
                    result: "VERIFIED",
                    passwordResetToken: null,
                    passkeyRegistrationToken: null,
                }),
            });
        });

        await page.goto("/email/verify#link-token");
        await page.getByLabel("ユーザー名").fill("テスト利用者");
        await expect(page.getByLabel(/パスワード/)).toHaveCount(0);
        await page.getByRole("button", { name: "パスキーを登録", exact: true }).click();

        await expect(page.getByText("登録が完了しました。パスキーでログインしてください。")).toBeVisible();
        await expect(page.getByRole("button", { name: "ログイン画面へ", exact: true })).toBeVisible();
        expect(sentOptionsBodies).toEqual([{ token: "link-token", username: "テスト利用者" }]);
        expect(sentBodies).toEqual([
            {
                token: "link-token",
                username: "テスト利用者",
                credential: expect.objectContaining({ type: "public-key" }) as unknown,
            },
        ]);
        expect(readClientData(sentBodies[0].credential.response.clientDataJSON)).toMatchObject({
            type: "webauthn.create",
            challenge: CHALLENGE,
            origin: new URL(page.url()).origin,
        });
        expect(pageErrors).toEqual([]);
    });

    test("ログインの画面が 409 の答えで、確認がまだである文とボタンを出すこと", async ({ page }) => {
        const pageErrors: Error[] = [];
        page.on("pageerror", (error) => pageErrors.push(error));

        await mockUnauthenticated(page);
        await page.route("**/auth/login", (route) =>
            route.fulfill({
                status: 409,
                contentType: "application/json",
                body: JSON.stringify({ kind: "UNVERIFIED_ACCOUNT_EMAIL" }),
            }),
        );

        await page.goto("/login");
        await page.getByRole("button", { name: "パスワードでログイン", exact: true }).click();
        await page.getByLabel("メールアドレス", { exact: true }).fill("user@example.com");
        await page.getByLabel("パスワード", { exact: true }).fill("Password123!");
        await page.getByRole("button", { name: "ログイン", exact: true }).click();

        await expect(page.getByText("メールアドレスの確認が済んでいません。")).toBeVisible();
        await expect(
            page.getByText("確認のメールを送り、メールの中のリンクを押して、メールアドレスの確認を済ませてください。"),
        ).toBeVisible();
        await expect(page.getByRole("button", { name: "確認のメールを送る", exact: true })).toBeVisible();
        expect(pageErrors).toEqual([]);
    });

    test.describe("ユーザー設定の画面が emailVerified と pendingEmail に応じて確認待ちの表示とボタンを出す", () => {
        test("設定待ちのメールアドレスを確認待ちとして出し、ボタンで確認のメールを送ること", async ({ page }) => {
            const pageErrors: Error[] = [];
            page.on("pageerror", (error) => pageErrors.push(error));

            await mockAuthenticated(page, {
                email: null,
                emailVerified: false,
                pendingEmail: "new@example.com",
                authProviders: ["google"],
            });
            let sendCount = 0;
            await page.route("**/users/me/email-verification", (route) => {
                sendCount += 1;
                return route.fulfill({ status: 204 });
            });

            await page.goto("/user");

            await expect(page.getByLabel("メールアドレス（確認待ち）")).toHaveValue("new@example.com");
            await page.getByRole("button", { name: "確認メールを送る", exact: true }).click();
            await expect(
                page.getByText("確認のメールを送りました。メールの中の確認のリンクを押してください。"),
            ).toBeVisible();
            expect(sendCount).toBe(1);
            expect(pageErrors).toEqual([]);
        });

        test("確認がまだのメールアドレスを確認待ちとして出すこと", async ({ page }) => {
            await mockAuthenticated(page, {
                email: "unverified@example.com",
                emailVerified: false,
                pendingEmail: null,
            });

            await page.goto("/user");

            await expect(page.getByLabel("メールアドレス（確認待ち）")).toHaveValue("unverified@example.com");
            await expect(page.getByRole("button", { name: "確認メールを送る", exact: true })).toBeVisible();
        });

        test("確認済みで設定待ちが無ければ確認待ちの表示を出さないこと", async ({ page }) => {
            await mockAuthenticated(page, {
                email: "verified@example.com",
                emailVerified: true,
                pendingEmail: null,
            });

            await page.goto("/user");

            await expect(page.getByLabel("ユーザー名")).toHaveValue("テスト利用者");
            await expect(page.getByLabel("メールアドレス（変更できません）")).toHaveValue("verified@example.com");
            await expect(page.getByRole("button", { name: "確認メールを送る", exact: true })).toHaveCount(0);
        });
    });
});
