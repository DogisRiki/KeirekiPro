import { expect, registerAndLogin, test } from "../support";

test("新規登録したアカウントでログインし、職務経歴書の一覧が表示されること", async ({ page }) => {
    await registerAndLogin(page, "総合テスト");

    await expect(page.getByText("表示するデータがありません。", { exact: true })).toBeVisible();
});
