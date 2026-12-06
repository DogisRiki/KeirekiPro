import { expect, type Page } from "@playwright/test";
import { APP_ORIGIN, unauthenticated, type ApiFixture } from "./fixtures";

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

export const operations: Operation[] = [
    {
        name: "最初の画面を開く",
        fixture: () => unauthenticated,
        run: async (page) => {
            await page.goto(`${APP_ORIGIN}/`);
            await expect(page.getByRole("button", { name: "無料で始める", exact: true })).toBeVisible();
        },
    },
];
