import { randomUUID } from "node:crypto";

import { expect, test as base, type Locator, type Page } from "@playwright/test";

import { addAuthenticator } from "../passkeys";
import type { SentMail } from "./awsStub";

export { expect };

const AWS_STUB_URL = "http://localhost:4566";

/**
 * 総合テストで使う test
 *
 * どのテストも、画面のコードで捕捉していないエラーが発生したときと、
 * 画面が localhost のほかへ接続しようとしたときに失敗させる。
 */
export const test = base.extend<{ pageGuard: void }>({
    pageGuard: [
        async ({ page }, use) => {
            const pageErrors: Error[] = [];
            const externalRequests: string[] = [];
            page.on("pageerror", (error) => pageErrors.push(error));
            page.on("request", (request) => {
                const { protocol, hostname } = new URL(request.url());
                if (/^(https?|wss?):$/.test(protocol) && hostname !== "localhost") externalRequests.push(request.url());
            });
            await use();
            expect(pageErrors, "画面のコードで捕捉していないエラーが発生した").toEqual([]);
            expect(externalRequests, "画面が外部のサービスへ接続しようとした").toEqual([]);
        },
        { auto: true },
    ],
});

/** MUI は、必須の入力欄のラベルの後ろに「 *」を付ける */
export const field = (page: Page, label: string): Locator =>
    page.getByRole("textbox", { name: new RegExp(`^${label}(\\s*\\*)?$`) });

export const expectNotification = async (page: Page, text: string): Promise<void> => {
    await expect(page.getByRole("alert").filter({ hasText: text })).toBeVisible();
};

const readRegistrationLink = async (email: string): Promise<string> => {
    let link: string | undefined;
    await expect
        .poll(
            async () => {
                const mails = (await (await fetch(`${AWS_STUB_URL}/mails`)).json()) as SentMail[];
                link = mails.find((mail) => mail.to === email)?.text.match(/^https?:\/\/\S+/)?.[0];
                return link;
            },
            { message: `${email} 宛ての確認のメールが送信されない` },
        )
        .toBeDefined();
    return link as string;
};

/** 新しいメールアドレスで登録し、登録したパスキーでログインして、職務経歴書の一覧を開く */
export const registerAndLogin = async (page: Page, username: string): Promise<void> => {
    const email = `${randomUUID()}@example.com`;
    await addAuthenticator(page);

    await page.goto("/register");
    await field(page, "メールアドレス").fill(email);
    await page.getByRole("checkbox", { name: /利用規約/ }).check();
    await page.getByRole("checkbox", { name: /プライバシーポリシー/ }).check();
    await page.getByRole("button", { name: "登録", exact: true }).click();
    await expectNotification(page, "メールを送りました。");

    await page.goto(await readRegistrationLink(email));
    await field(page, "ユーザー名").fill(username);
    await page.getByRole("button", { name: "パスキーを登録", exact: true }).click();
    await expect(page.getByText("登録が完了しました。パスキーでログインしてください。")).toBeVisible();

    await page.getByRole("button", { name: "ログイン画面へ", exact: true }).click();
    await page.getByRole("button", { name: "パスキーでログイン", exact: true }).click();
    await expect(page).toHaveURL(/\/resume\/list$/);
    await expect(page.getByRole("button", { name: username, exact: true })).toBeVisible();
};
