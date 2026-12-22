import { expect, test, type Page } from "@playwright/test";

import { addAuthenticator, CHALLENGE, creationOptions, readClientData, requestOptions } from "./passkeys";

/**
 * パスキーでのログインと、ログインの前後のパスキーの登録を、ブラウザの本物の処理を通して確かめる
 *
 * スモークテストと同じく、バックエンドを起動せず、page.route で API の答えを作る。
 */

type Reply = { status?: number; json?: unknown };

type SentCredential = { id: string; response: { clientDataJSON: string } };

const user = {
    id: "11111111-1111-1111-1111-111111111111",
    email: "user@example.com",
    username: "テスト利用者",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

const passkeyUser = {
    ...user,
    hasPassword: false,
    passkeys: [
        {
            id: "22222222-2222-2222-2222-222222222222",
            name: "Windows / Chrome",
            createdAt: "2026-12-01T10:00:00+09:00",
            lastUsedAt: null,
        },
    ],
};

const unauthorized: Reply = { status: 401, json: { message: "Unauthorized" } };

/**
 * 「メソッド パス」ごとの答えを返し、送った要求を順に記録する。答えに関数を渡すと、要求のたびに呼ぶ
 */
const mockApi = async (
    page: Page,
    handlers: Record<string, Reply | (() => Reply)>,
): Promise<{ call: string; body: unknown }[]> => {
    const calls: { call: string; body: unknown }[] = [];
    const replies: Record<string, Reply | (() => Reply)> = {
        "GET /api/notices/unread-count": { json: { count: 0 } },
        "GET /api/public/notices": { json: [] },
        "GET /api/resumes": { json: { resumes: [] } },
        ...handlers,
    };
    await page.route("**/api/**", (route) => {
        const request = route.request();
        const call = `${request.method()} ${new URL(request.url()).pathname}`;
        calls.push({ call, body: request.postDataJSON() as unknown });
        const handler = replies[call] ?? { status: 501, json: { message: `答えが無い要求: ${call}` } };
        const reply = typeof handler === "function" ? handler() : handler;
        return route.fulfill({
            status: reply.status ?? 200,
            ...(reply.json === undefined ? { body: "" } : { json: reply.json }),
        });
    });
    return calls;
};

const bodyOf = (calls: { call: string; body: unknown }[], call: string): unknown =>
    calls.find((sent) => sent.call === call)?.body;

test.describe("パスキー", () => {
    let pageErrors: Error[];

    test.beforeEach(async ({ page }) => {
        pageErrors = [];
        page.on("pageerror", (error) => pageErrors.push(error));
        await addAuthenticator(page);
    });

    test.afterEach(() => {
        expect(pageErrors).toEqual([]);
    });

    test("ログイン画面のボタンだけで、メールアドレスを入力せずにログインできること", async ({ page }) => {
        let loggedIn = false;
        const calls = await mockApi(page, {
            "GET /api/users/me": () => (loggedIn ? { json: passkeyUser } : unauthorized),
            "POST /api/auth/passkey/login/options": { json: requestOptions },
            "POST /api/auth/passkey/login": () => {
                loggedIn = true;
                return {};
            },
        });
        await page.goto("/login");
        await expect(page.getByLabel("メールアドレス", { exact: true })).toHaveCount(0);
        // 登録済みのパスキーを、画面の外で認証器に作っておく
        const registeredId = await page.evaluate(async (rpId) => {
            const created = (await navigator.credentials.create({
                publicKey: {
                    challenge: new Uint8Array(32),
                    rp: { id: rpId, name: "KeirekiPro" },
                    user: { id: new Uint8Array(16).fill(0x11), name: "user", displayName: "user" },
                    pubKeyCredParams: [{ type: "public-key", alg: -7 }],
                    authenticatorSelection: { residentKey: "required", userVerification: "required" },
                },
            })) as PublicKeyCredential;
            return created.id;
        }, requestOptions.rpId);

        await page.getByRole("button", { name: "パスキーでログイン", exact: true }).click();

        await expect(page).toHaveURL(/\/resume\/list$/);
        const sent = bodyOf(calls, "POST /api/auth/passkey/login") as SentCredential & {
            response: { userHandle: string };
        };
        expect(sent.id).toBe(registeredId);
        expect(sent.response.userHandle).toBe(creationOptions.user.id);
        expect(readClientData(sent.response.clientDataJSON)).toMatchObject({
            type: "webauthn.get",
            challenge: CHALLENGE,
            origin: new URL(page.url()).origin,
        });
    });

    test("パスワードでログインしたあとの案内から、パスキーを登録できること", async ({ page }) => {
        let me: Reply = unauthorized;
        const calls = await mockApi(page, {
            "GET /api/users/me": () => me,
            "POST /api/auth/login": () => {
                me = { json: user };
                return {};
            },
            "POST /api/users/me/passkeys/options": { json: creationOptions },
            "POST /api/users/me/passkeys": () => {
                me = { json: passkeyUser };
                return { json: passkeyUser };
            },
        });
        await page.goto("/login");
        await page.getByRole("button", { name: "パスワードでログイン", exact: true }).click();
        await page.getByLabel("メールアドレス", { exact: true }).fill("user@example.com");
        await page.getByLabel("パスワード", { exact: true }).fill("Password123!");
        await page.getByRole("button", { name: "ログイン", exact: true }).click();

        await expect(page).toHaveURL(/\/passkey\/invite$/);
        await expect(page.getByRole("button", { name: "あとで登録する", exact: true })).toBeVisible();
        await page.getByRole("button", { name: "パスキーを登録", exact: true }).click();

        await expect(page.getByRole("alert").filter({ hasText: "パスキーを登録しました。" })).toBeVisible();
        await expect(page).toHaveURL(/\/resume\/list$/);
        const sent = bodyOf(calls, "POST /api/users/me/passkeys") as SentCredential;
        expect(readClientData(sent.response.clientDataJSON)).toMatchObject({
            type: "webauthn.create",
            challenge: CHALLENGE,
        });
    });

    test("パスキーが未登録の管理者は、登録を済ませるまでログインが終わらないこと", async ({ page }) => {
        let me: Reply = unauthorized;
        const calls = await mockApi(page, {
            "GET /api/users/me": () => me,
            "POST /api/auth/2fa/verify": { status: 202, json: { passkeyRegistrationToken: "admin-token" } },
            "POST /api/auth/passkey/enrollment/options": { json: creationOptions },
            "POST /api/auth/passkey/enrollment/complete": () => {
                me = { json: { ...passkeyUser, roles: ["ADMIN", "USER"] } };
                return {};
            },
        });
        await page.goto("/two-factor");
        await page.locator('input[autocomplete="one-time-code"]').fill("123456");
        await page.getByRole("button", { name: "認証", exact: true }).click();

        await expect(page).toHaveURL(/\/passkey\/register$/);
        await expect(page.getByText("管理者は、パスキーの登録が必要です。")).toBeVisible();
        await expect(page.getByRole("button", { name: "あとで登録する", exact: true })).toHaveCount(0);
        // 登録しないままほかの画面を開いても、ログイン画面に戻される
        await page.goto("/resume/list");
        await expect(page).toHaveURL(/\/login$/);

        await page.goto("/two-factor");
        await page.locator('input[autocomplete="one-time-code"]').fill("123456");
        await page.getByRole("button", { name: "認証", exact: true }).click();
        await page.getByRole("button", { name: "パスキーを登録", exact: true }).click();

        await expect(page).toHaveURL(/\/resume\/list$/);
        const sent = bodyOf(calls, "POST /api/auth/passkey/enrollment/complete") as {
            token: string;
            credential: SentCredential;
        };
        expect(sent.token).toBe("admin-token");
        expect(readClientData(sent.credential.response.clientDataJSON).type).toBe("webauthn.create");
    });

    test("メールのリンクから、パスキーを登録し直せること", async ({ page }) => {
        const calls = await mockApi(page, {
            "GET /api/users/me": unauthorized,
            "POST /api/auth/passkey/enrollment/verify": { status: 204 },
            "POST /api/auth/passkey/enrollment/options": { json: creationOptions },
            "POST /api/auth/passkey/enrollment/complete": {},
        });
        await page.goto("/passkey/reset/mail-token");
        await page.getByRole("button", { name: "パスキーを登録", exact: true }).click();

        await expect(
            page.getByRole("alert").filter({ hasText: "パスキーを登録しました。ログインしてください。" }),
        ).toBeVisible();
        await expect(page).toHaveURL(/\/login$/);
        expect(bodyOf(calls, "POST /api/auth/passkey/enrollment/complete")).toMatchObject({
            token: "mail-token",
            credential: { type: "public-key" },
        });
    });
});
