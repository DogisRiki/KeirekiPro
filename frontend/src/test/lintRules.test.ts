// @vitest-environment node
// lint の決まりの確認。frontend/lint-samples/src/ の見本を1つずつ .oxlintrc.json で oxlint にかけ、
// 終わりの番号と、出た決まりの名前を比べる。見本は src/ の外にあるので、コマンド lint の対象に入らない。
import { spawnSync } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { describe, expect, it } from "vitest";

const frontendDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const oxlintBin = path.join(frontendDir, "node_modules", ".bin", "oxlint");

// 型を使う決まりは、見本ごとに型を読み込むので時間がかかる
const LINT_TIMEOUT_MS = 30_000;

type LintResult = {
    status: number | null;
    codes: string[];
};

const lintSample = (sample: string): LintResult => {
    const result = spawnSync(
        oxlintBin,
        ["--type-aware", "-c", ".oxlintrc.json", "-f", "json", path.join("lint-samples", "src", sample)],
        // spawnSync は終わるまで待つので、Vitest の時間切れは効かない。oxlint が止まらないときは、ここで止めて失敗にする
        { cwd: frontendDir, encoding: "utf8", timeout: LINT_TIMEOUT_MS },
    );
    if (result.error) {
        throw result.error;
    }
    let report: { diagnostics: { code: string }[] };
    try {
        report = JSON.parse(result.stdout) as { diagnostics: { code: string }[] };
    } catch {
        throw new Error(`oxlint の出力を読めない(終わりの番号 ${result.status}): ${result.stdout}${result.stderr}`);
    }
    const codes = [...new Set(report.diagnostics.map((diagnostic) => diagnostic.code))].sort();
    return { status: result.status, codes };
};

describe("lint の決まり", () => {
    it.each([
        {
            name: "機能のまとまりから、ほかの機能のまとまりを @/features の形で読み込むと失敗する",
            sample: "features/auth/crossFeatureAlias.ts",
            code: "eslint(no-restricted-imports)",
        },
        {
            name: "機能のまとまりから、ほかの機能のまとまりを相対のパスで読み込むと失敗する",
            sample: "features/auth/crossFeatureRelative.ts",
            code: "eslint(no-restricted-imports)",
        },
        {
            name: "共通の部分から、機能のまとまりを @/features の形で読み込むと失敗する",
            sample: "components/featureAlias.ts",
            code: "eslint(no-restricted-imports)",
        },
        {
            name: "共通の部分から、機能のまとまりを相対のパスで読み込むと失敗する",
            sample: "components/featureRelative.ts",
            code: "eslint(no-restricted-imports)",
        },
        {
            name: "型の置き場から、機能のまとまりを @/features の形で読み込むと失敗する",
            sample: "types/featureAlias.ts",
            code: "eslint(no-restricted-imports)",
        },
        {
            name: "型の置き場から、機能のまとまりを相対のパスで読み込むと失敗する",
            sample: "types/featureRelative.ts",
            code: "eslint(no-restricted-imports)",
        },
        {
            name: "機能のまとまりの外から、入口のファイルを通さずに読み込むと失敗する",
            sample: "pages/deepImport.ts",
            code: "eslint(no-restricted-imports)",
        },
        {
            name: "確認の文を持たないテストは失敗する",
            sample: "test/noAssertion.test.ts",
            code: "vitest(expect-expect)",
        },
        {
            name: "条件の中でフックを呼ぶと失敗する",
            sample: "hooks/rulesOfHooks.tsx",
            code: "react-hooks(rules-of-hooks)",
        },
        {
            name: "画像に代わりの文を付けないと失敗する",
            sample: "components/missingAlt.tsx",
            code: "jsx-a11y(alt-text)",
        },
        {
            name: "型だけを import type を使わずに読み込むと失敗する",
            sample: "utils/typeImport.ts",
            code: "typescript(consistent-type-imports)",
        },
        {
            name: "使うのをやめるよう示した関数を呼ぶと失敗する",
            sample: "utils/deprecatedUsage.ts",
            code: "typescript(no-deprecated)",
        },
        {
            name: "使っていない読み込みがあると失敗する",
            sample: "utils/unusedImport.ts",
            code: "eslint(no-unused-vars)",
        },
        {
            name: "使っていない変数があると失敗する",
            sample: "utils/unusedVars.ts",
            code: "eslint(no-unused-vars)",
        },
    ])(
        "$name",
        ({ sample, code }) => {
            const result = lintSample(sample);

            expect(result).toEqual({ status: 1, codes: [code] });
        },
        LINT_TIMEOUT_MS,
    );

    it.each([
        {
            name: "効果の依存の配列に使う値を書かないと、警告を出して成功する",
            sample: "hooks/exhaustiveDeps.tsx",
            code: "react-hooks(exhaustive-deps)",
        },
        {
            name: "console を残すと、警告を出して成功する",
            sample: "utils/consoleUsage.ts",
            code: "eslint(no-console)",
        },
        {
            name: "debugger を残すと、警告を出して成功する",
            sample: "utils/debuggerUsage.ts",
            code: "eslint(no-debugger)",
        },
    ])(
        "$name",
        ({ sample, code }) => {
            const result = lintSample(sample);

            expect(result).toEqual({ status: 0, codes: [code] });
        },
        LINT_TIMEOUT_MS,
    );

    it.each([
        "features/auth/index.ts",
        "features/resume/index.ts",
        "features/resume/resume.ts",
        "utils/deprecatedApi.ts",
        "utils/sampleTypes.ts",
    ])(
        "決まりに反しない %s は、何も出さずに成功する",
        (sample) => {
            const result = lintSample(sample);

            expect(result).toEqual({ status: 0, codes: [] });
        },
        LINT_TIMEOUT_MS,
    );
});
