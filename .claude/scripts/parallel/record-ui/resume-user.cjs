// ユーザーごとのテスト(user-test.cjs)で、1人のユーザーの操作と確認に使う関数。
// どの変更でも使う操作だけを置く。変更ごとに異なる操作は、操作のファイルに書く。
//
// 確認の関数(check、includes、excludes)は、不合格でも操作を続ける。1回の実行で、不合格をすべて報告するためである。
const fs = require("fs");
const path = require("path");
const { LOCALE, login } = require("./browser.cjs");

const OUT = "/out";
const DEVICES = {
    pc: { viewport: { width: 1500, height: 1000 } },
    phone: { viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true },
};
const DETAIL_LENGTH = 500;

const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
// PDF とプレビューの文字は、全角と半角が入力と異なることがある
const normalize = (text) => text.normalize("NFKC");

class ResumeUser {
    constructor({ browser, number, email, device = "pc" }) {
        if (!DEVICES[device]) throw new Error(`device は pc か phone にする: ${device}`);
        Object.assign(this, { browser, number, email, phone: device === "phone", device });
        this.checks = [];
        this.problems = new Set();
    }

    async start() {
        this.context = await this.browser.newContext({ ...LOCALE, ...DEVICES[this.device], acceptDownloads: true });
        await this.openTab();
        await login(this.page, this.email);
    }

    async close() {
        await this.context?.close();
    }

    /** 新しいタブを開き、以降の操作の対象にする。タブを閉じて開き直すユーザーは、先に this.page.close() を呼ぶ */
    async openTab() {
        const page = await this.context.newPage();
        page.setDefaultTimeout(15000);
        page.on("console", (m) => ["error", "warning"].includes(m.type()) && this.problems.add(m.text().slice(0, 300)));
        page.on("pageerror", (e) => this.problems.add(`pageerror: ${e.message}`));
        this.page = page;
    }

    check(what, ok, detail = "") {
        this.checks.push({ what, ok: Boolean(ok), detail: ok ? "" : String(detail).slice(0, DETAIL_LENGTH) });
    }

    includes(where, text, ...words) {
        for (const word of words) this.check(`${where}に「${word}」がある`, normalize(text).includes(normalize(word)), text);
    }

    excludes(where, text, ...words) {
        for (const word of words) this.check(`${where}に「${word}」が無い`, !normalize(text).includes(normalize(word)), text);
    }

    /** MUI は、必須の入力欄のラベルの後ろに「 *」を付ける */
    field(label) {
        return this.page.getByRole("textbox", { name: new RegExp(`^${escapeRegExp(label)}(\\s*\\*)?$`) });
    }

    button(name) {
        return this.page.getByRole("button", { name, exact: true });
    }

    async select(label, option) {
        await this.page.getByRole("combobox", { name: label, exact: true }).click();
        await this.page.getByRole("option", { name: option, exact: true }).click();
    }

    outFile(name) {
        return path.join(OUT, `${this.number}-${name}`);
    }

    async screenshot(name) {
        await this.page.screenshot({ path: this.outFile(`${name}.png`) });
    }

    /** 編集画面の項目のタブを開く。スマホの幅では、タブの代わりに選択欄が表示される */
    async section(name) {
        if (this.phone) {
            await this.page.getByRole("combobox").first().click();
            await this.page.getByRole("option", { name, exact: true }).click();
        } else {
            await this.page.getByRole("tab", { name, exact: true }).click();
        }
    }

    /** 自動保存が完了するまで待つ */
    async saved() {
        await this.page.evaluate(() => document.activeElement?.blur());
        // 入力の直後は、前回の保存の「保存済み」が表示されたままになる
        await this.page.waitForTimeout(1500);
        await this.page.getByRole("status").getByText("保存済み").waitFor({ timeout: 20000 });
    }

    async createResume(name) {
        await this.page.goto("/resume/new");
        await this.field("職務経歴書名").fill(name);
        await this.button("作成").click();
        await this.rememberResume();
    }

    async openResume(name) {
        await this.page.goto("/resume/list");
        await this.page.getByText(name, { exact: true }).first().click();
        await this.rememberResume();
    }

    async rememberResume() {
        await this.page.waitForURL(/\/resume\/[0-9a-f-]{36}$/);
        this.resumePath = new URL(this.page.url()).pathname;
        await this.field("姓").waitFor();
    }

    async reopen() {
        await this.page.goto(this.resumePath);
        await this.field("姓").waitFor();
    }

    async fillBasics({ lastName, firstName, summary }) {
        await this.field("姓").fill(lastName);
        await this.field("名").fill(firstName);
        await this.section("職務要約");
        await this.field("職務要約").fill(summary);
        await this.saved();
    }

    /** yearMonth は "2022/4" の形 */
    async pickMonth(label, yearMonth) {
        const [year, month] = yearMonth.split("/");
        const dialog = this.phone
            ? this.page.getByRole("dialog")
            : this.page.getByRole("dialog", { name: label, exact: true });
        // 別の一覧を閉じた直後に年を押すと、年を選ぶ前に年月の一覧が閉じることがある
        for (let attempt = 1; ; attempt++) {
            try {
                if (!(await dialog.isVisible())) {
                    await this.page.getByRole("group", { name: label, exact: true }).click({ timeout: 3000 });
                }
                await dialog.getByRole("radio", { name: year, exact: true }).click({ timeout: 3000 });
                await dialog.getByRole("radio", { name: `${Number(month)}月`, exact: true }).click({ timeout: 3000 });
                if (this.phone) await dialog.getByRole("button", { name: "確定" }).click({ timeout: 3000 });
                await dialog.waitFor({ state: "hidden", timeout: 3000 });
                return;
            } catch (error) {
                if (attempt === 5) throw error;
                await this.page.waitForTimeout(700);
            }
        }
    }

    /** to を省略すると、在職中か継続中にする */
    async addCareer({ company, from, to, freelance = false }) {
        await this.section("職歴");
        await this.button("新規追加").click();
        if (freelance) await this.page.getByRole("radio", { name: "業務委託・フリーランス" }).check();
        await this.field(freelance ? "取引先名・屋号" : "会社名").fill(company);
        await this.pickMonth(freelance ? "開始年月" : "入社年月", from);
        if (to) await this.pickMonth(freelance ? "終了年月" : "退職年月", to);
        else await this.page.getByRole("checkbox", { name: freelance ? "継続中" : "在職中" }).check();
        await this.saved();
    }

    /** company は、登録した職歴の会社名。to を省略すると、現在も担当中にする */
    async addProject({ company, name, from, to, overview, team, role, achievement }) {
        await this.section("プロジェクト");
        await this.button("新規追加").click();
        await this.field("プロジェクト名").fill(name);
        await this.field("プロジェクト概要").fill(overview ?? `${name}のプロジェクト`);
        await this.field("チーム構成").fill(team ?? "エンジニア5名");
        await this.field("役割").fill(role ?? "設計と実装を担当");
        await this.field("主な成果").fill(achievement ?? "予定どおりに公開し、処理時間を30%短縮");
        await this.page.getByRole("combobox", { name: "会社名" }).click();
        await this.page.getByRole("option", { name: company, exact: true }).first().click();
        await this.pickMonth("プロジェクト開始年月", from);
        if (to) await this.pickMonth("プロジェクト終了年月", to);
        else await this.page.getByRole("checkbox", { name: "現在も担当中" }).check();
        await this.saved();
    }

    async addSelfPromotion({ title, content }) {
        await this.section("自己PR");
        await this.button("新規追加").click();
        await this.field("タイトル").fill(title);
        await this.field("内容").fill(content);
        await this.saved();
    }

    /** 検索の候補から技術を追加する。候補に無いときは false を返す */
    async addTech(name) {
        const search = this.page.getByRole("combobox", { name: "技術スタックを検索して追加" });
        await search.fill(name);
        await this.page.waitForTimeout(400);
        const options = this.page.getByRole("option");
        // 候補には、技術の名前のあとに分類が表示される
        const names = await options.evaluateAll((all) => all.map((o) => o.querySelector("span")?.textContent));
        const index = names.indexOf(name);
        if (index < 0) {
            await search.fill("");
            await this.page.keyboard.press("Escape");
            return false;
        }
        await options.nth(index).click();
        return true;
    }

    /** プレビューの文字を返す */
    async previewText() {
        const preview = this.page.getByLabel("書類", { exact: true });
        if (!(await preview.count())) await this.button("プレビュー").click();
        await preview.waitFor();
        await this.page.waitForTimeout(1500);
        // 書類は Shadow DOM の中に表示されるので、innerText では読めない
        const text = await preview.evaluate((element) => {
            const out = [];
            const walk = (node) => {
                if (node.shadowRoot) walk(node.shadowRoot);
                for (const child of node.childNodes) {
                    if (child.nodeType === Node.TEXT_NODE) out.push(child.data);
                    else if (child.nodeName !== "STYLE") {
                        walk(child);
                        if (/^(DIV|P|TR|LI|H\d)$/.test(child.nodeName)) out.push("\n");
                    }
                }
            };
            walk(element);
            return out.join("");
        });
        if (text.replace(/\s/g, "").length < 20) throw new Error("プレビューの文字を読めない");
        return normalize(text).replace(/[ \t]*\n\s*/g, "\n");
    }

    async download(menuItem, name) {
        const waiting = this.page.waitForEvent("download", { timeout: 30000 });
        // 必須の項目が未入力だと、ダウンロードの代わりに、足りない項目を並べたエラーが表示される
        const refused = this.page.getByRole("alert").filter({ hasText: "エクスポートできません" });
        const failed = refused.waitFor({ timeout: 30000 }).then(async () => Promise.reject(new Error(await refused.innerText())));
        // 片方の結果が出たあとに、もう片方の待ち時間の上限が過ぎても、プログラムを異常終了させない
        for (const promise of [waiting, failed]) promise.catch(() => {});
        await this.button("エクスポート").click();
        await this.page.getByRole("menuitem", { name: menuItem, exact: true }).click();
        const download = await Promise.race([waiting, failed]);
        const file = this.outFile(name);
        await download.saveAs(file);
        return file;
    }

    /** PDF と Markdown を出力フォルダに保存し、Markdown の文字を返す */
    async exportFiles(name = "resume") {
        await this.download("PDFでエクスポート", `${name}.pdf`);
        return fs.readFileSync(await this.download("Markdownでエクスポート", `${name}.md`), "utf8");
    }
}

module.exports = { ResumeUser };
