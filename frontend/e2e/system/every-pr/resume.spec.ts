import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

import type { Download, Page } from "@playwright/test";

import { expect, expectNotification, field, registerAndLogin, test } from "../support";

const RESUME_NAME = "総合テストの職務経歴書";

/** 出力したファイルで、どちらの期間かを見分けられるように、職歴とプロジェクトで別の月にする */
const CAREER_START_MONTH = 4;
const PROJECT_START_MONTH = 5;

/** 職種は、書類に出力しない */
const OCCUPATION = "QAエンジニア・テストエンジニア";

const resume = {
    lastName: "山田",
    firstName: "太郎",
    summary: "業務システムの開発に5年間従事しました。",
    availableDays: "週3日(月80時間)",
    companyName: "総合テスト株式会社",
    projectName: "販売管理システムの刷新",
    projectOverview: "受注から請求までの業務を扱うシステムです。",
    projectUrl: "https://example.com/sales",
    teamComp: "エンジニア5名",
    scale: "テストケース800件",
    process: "テスト設計",
    role: "開発リーダー",
    achievement: "処理時間を半分に短縮しました。",
    selfPromotionTitle: "課題を解決する力",
    selfPromotionContent: "利用状況を分析し、改善を提案してきました。",
};

/** 画面は、最後の入力から5秒後に自動で保存する */
const expectSaved = async (page: Page): Promise<void> => {
    const status = page.getByRole("status");
    await expect(status).toContainText("保存中...");
    await expect(status).toContainText("保存済み", { timeout: 15_000 });
};

const expectMonth = async (page: Page, label: string, month: number): Promise<void> => {
    const group = page.getByRole("group", { name: label, exact: true });
    await expect(group).toContainText(new RegExp(`2024\\s*/\\s*0${month}`));
};

/**
 * 別の一覧を閉じてから0.5秒ほどの間に年を押すと、年を選ぶ前に年月の一覧が閉じることがある。
 * 人の操作では起きない速さなので、閉じたときは開き直して選ぶ
 */
const pickMonth = async (page: Page, label: string, month: number): Promise<void> => {
    const group = page.getByRole("group", { name: label, exact: true });
    const dialog = page.getByRole("dialog", { name: label, exact: true });
    await expect(async () => {
        if (!(await dialog.isVisible())) await group.click({ timeout: 2_000 });
        await dialog.getByRole("radio", { name: "2024", exact: true }).click({ timeout: 2_000 });
        await dialog.getByRole("radio", { name: `${month}月`, exact: true }).click({ timeout: 2_000 });
        await expect(dialog).toBeHidden({ timeout: 2_000 });
    }).toPass({ timeout: 20_000 });
    await expectMonth(page, label, month);
};

const openSection = async (page: Page, name: string): Promise<void> => {
    await page.getByRole("tab", { name, exact: true }).click();
};

const fillResume = async (page: Page): Promise<void> => {
    await field(page, "姓").fill(resume.lastName);
    await field(page, "名").fill(resume.firstName);
    await page.getByRole("combobox", { name: "職種", exact: true }).click();
    await page.getByRole("option", { name: OCCUPATION, exact: true }).click();
    await expectSaved(page);

    await page.getByRole("button", { name: "職務要約を入力", exact: true }).click();
    await field(page, "職務要約").fill(resume.summary);
    await expectSaved(page);

    // 稼働条件は、次のタブへ移動した時点で保存される
    await openSection(page, "稼働条件");
    await field(page, "稼働可能日数").fill(resume.availableDays);

    await page.getByRole("button", { name: "職歴を入力", exact: true }).click();
    await field(page, "会社名").fill(resume.companyName);
    await pickMonth(page, "入社年月", CAREER_START_MONTH);
    await page.getByRole("checkbox", { name: "在職中", exact: true }).check();
    await expectSaved(page);

    await page.getByRole("button", { name: "プロジェクトを入力", exact: true }).click();
    await field(page, "プロジェクト名").fill(resume.projectName);
    await field(page, "プロジェクト概要").fill(resume.projectOverview);
    await field(page, "URL").fill(resume.projectUrl);
    await field(page, "チーム構成").fill(resume.teamComp);
    await field(page, "規模").fill(resume.scale);
    await field(page, "役割").fill(resume.role);
    await field(page, "主な成果").fill(resume.achievement);
    await page.getByRole("combobox", { name: "会社名" }).click();
    await page.getByRole("option", { name: resume.companyName, exact: true }).click();
    await pickMonth(page, "プロジェクト開始年月", PROJECT_START_MONTH);
    await page.getByRole("checkbox", { name: "現在も担当中", exact: true }).check();
    // 作業工程の選択欄は、ラベルと関連付いていないので、名前では探せない
    await page.getByRole("combobox", { name: /^$/ }).click();
    await page.getByRole("option", { name: resume.process, exact: true }).click();
    await page.keyboard.press("Escape");
    await expectSaved(page);

    await page.getByRole("button", { name: "自己PRを入力", exact: true }).click();
    await field(page, "タイトル").fill(resume.selfPromotionTitle);
    await field(page, "内容").fill(resume.selfPromotionContent);
    await expectSaved(page);

    await expect(page.getByText("すべて入力済み", { exact: true })).toBeVisible();
};

const expectResumeShown = async (page: Page): Promise<void> => {
    await expect(field(page, "職務経歴書名")).toHaveValue(RESUME_NAME);
    await expect(field(page, "姓")).toHaveValue(resume.lastName);
    await expect(field(page, "名")).toHaveValue(resume.firstName);
    await expect(page.getByRole("combobox", { name: "職種", exact: true })).toHaveText(OCCUPATION);

    await openSection(page, "職務要約");
    await expect(field(page, "職務要約")).toHaveValue(resume.summary);

    await openSection(page, "稼働条件");
    await expect(field(page, "稼働可能日数")).toHaveValue(resume.availableDays);

    await openSection(page, "職歴");
    await page.getByRole("button", { name: resume.companyName }).first().click();
    await expect(field(page, "会社名")).toHaveValue(resume.companyName);
    await expectMonth(page, "入社年月", CAREER_START_MONTH);
    await expect(page.getByRole("checkbox", { name: "在職中", exact: true })).toBeChecked();

    await openSection(page, "プロジェクト");
    await page.getByRole("button", { name: resume.projectName }).first().click();
    await expect(field(page, "プロジェクト名")).toHaveValue(resume.projectName);
    await expect(field(page, "プロジェクト概要")).toHaveValue(resume.projectOverview);
    await expect(field(page, "URL")).toHaveValue(resume.projectUrl);
    await expect(field(page, "チーム構成")).toHaveValue(resume.teamComp);
    await expect(field(page, "規模")).toHaveValue(resume.scale);
    await expect(page.getByRole("combobox", { name: /^$/ })).toHaveText(resume.process);
    await expect(field(page, "役割")).toHaveValue(resume.role);
    await expect(field(page, "主な成果")).toHaveValue(resume.achievement);
    await expect(page.getByRole("combobox", { name: "会社名" })).toHaveValue(resume.companyName);
    await expectMonth(page, "プロジェクト開始年月", PROJECT_START_MONTH);
    await expect(page.getByRole("checkbox", { name: "現在も担当中", exact: true })).toBeChecked();

    await openSection(page, "自己PR");
    await page.getByRole("button", { name: resume.selfPromotionTitle }).first().click();
    await expect(field(page, "タイトル")).toHaveValue(resume.selfPromotionTitle);
    await expect(field(page, "内容")).toHaveValue(resume.selfPromotionContent);
};

const download = async (page: Page, start: () => Promise<void>): Promise<Download> => {
    const started = page.waitForEvent("download");
    await start();
    return started;
};

const exportAs = (page: Page, item: "PDFでエクスポート" | "Markdownでエクスポート"): Promise<Download> =>
    download(page, async () => {
        await page.getByRole("button", { name: "エクスポート", exact: true }).click();
        await page.getByRole("menuitem", { name: item, exact: true }).click();
    });

/** PDF では、行の折り返しで文の途中に改行が入り、一部の漢字が見た目の同じ別の文字で読み取られる */
const normalize = (text: string): string => text.normalize("NFKC").replace(/\s+/g, "").replace(/〜/g, "~");

const expectResumeText = (text: string): void => {
    const normalized = normalize(text);
    for (const value of Object.values(resume)) expect.soft(normalized).toContain(normalize(value));
    // 職歴の期間は、会社名の直前に出力される。Markdown では、間に表の区切りの「|」が入る
    expect.soft(normalized).toMatch(new RegExp(`2024年${CAREER_START_MONTH}月~現在\\|?${resume.companyName}`));
    expect.soft(normalized).toContain(`2024年${PROJECT_START_MONTH}月~現在`);
};

test("職務経歴書を作成して保存し、エクスポートとバックアップからの復元ができること", async ({ page }) => {
    await registerAndLogin(page, "総合テスト");

    await test.step("作成し、入力した内容を保存する", async () => {
        await page.goto("/resume/new");
        await field(page, "職務経歴書名").fill(RESUME_NAME);
        await page.getByRole("button", { name: "作成", exact: true }).click();
        await expect(page).toHaveURL(/\/resume\/[0-9a-f-]{36}$/);
        await fillResume(page);
    });

    await test.step("画面を開き直し、保存した内容が表示される", async () => {
        await page.reload();
        await expectResumeShown(page);
    });

    await test.step("入力した内容が PDF に出力される", async () => {
        const pdf = await (await exportAs(page, "PDFでエクスポート")).path();
        expectResumeText(execFileSync("pdftotext", ["-raw", pdf, "-"], { encoding: "utf8" }));
    });

    await test.step("入力した内容が Markdown に出力される", async () => {
        const markdown = await (await exportAs(page, "Markdownでエクスポート")).path();
        expectResumeText(readFileSync(markdown, "utf8"));
    });

    await test.step("バックアップしたファイルから復元し、元の内容が表示される", async () => {
        await page.goto("/backup");
        await page.getByRole("combobox").click();
        await page.getByRole("option", { name: RESUME_NAME, exact: true }).click();
        const backup = await download(page, async () => {
            await page.getByRole("button", { name: "バックアップ", exact: true }).click();
            await page.getByRole("dialog").getByRole("button", { name: "はい", exact: true }).click();
        });
        const backupFile = {
            name: backup.suggestedFilename(),
            mimeType: "application/json",
            buffer: readFileSync(await backup.path()),
        };

        // 同じ名前の職務経歴書が残っていると、backend が復元を拒否する
        await page.goto("/resume/list");
        await page.getByText(RESUME_NAME, { exact: true }).hover();
        await page.getByRole("button", { name: "削除", exact: true }).click();
        await page.getByRole("dialog").getByRole("button", { name: "はい", exact: true }).click();
        await expectNotification(page, "職務経歴書を削除しました。");
        await expect(page.getByText("表示するデータがありません。", { exact: true })).toBeVisible();

        await page.goto("/backup");
        await page.locator('input[type="file"]').setInputFiles(backupFile);
        await page.getByRole("button", { name: "リストア", exact: true }).click();
        await expect(page).toHaveURL(/\/resume\/[0-9a-f-]{36}$/);
        await expectResumeShown(page);
    });
});
