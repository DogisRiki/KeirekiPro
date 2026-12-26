import { render } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import {
    buildResumeDocument,
    buildResumeDocumentCss,
    buildResumePdfSettingsPayload,
    ResumeDocumentBody,
    ResumePages,
    toResume,
} from "@/features/resume";
import type { PdfSettings, ResumeInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** backend の TestRenderPDFHTML_Files が、PDF のひな形の出力と同じであることを確認しているファイル */
const files = import.meta.glob<string>(
    "../../../../../../../backend/internal/resume/testdata/export/html/*.{html,json}",
    { query: "?raw", import: "default", eager: true },
);

const readFile = (name: string): string => {
    const entry = Object.entries(files).find(([path]) => path.endsWith(`/${name}`));
    if (!entry) throw new Error(`${name} がありません`);
    return entry[1].replace(/\r\n/g, "\n");
};

const settingsByName = JSON.parse(readFile("settings.json")) as Record<string, PdfSettings>;

const readResume = (name: string): Resume =>
    toResume({
        ...(JSON.parse(readFile(`${name}.resume.json`)) as ResumeInfoResponse),
        id: "resume-1",
        createdAt: "2026-12-01T00:00:00",
        updatedAt: "2026-12-01T00:00:00",
    });

const BLOCK_TAGS = new Set("DIV H1 P TABLE THEAD TBODY TR TH TD UL LI DL DT DD".split(" "));

const describeAttributes = (element: Element): string[] =>
    [...element.attributes].map(({ name, value }) => `${name}=${JSON.stringify(value)}`).sort();

/**
 * 要素と文字を、上から順の一覧にする。ひな形の字下げの空白のうち、表示に影響しないもの
 * (ブロックの要素の前後と、要素の端にある空白)だけを除き、影響する空白は1つの空白にして残す
 */
const describeNodes = (parent: Node): string[] =>
    [...parent.childNodes].flatMap((node): string[] => {
        if (node.nodeType === Node.TEXT_NODE) {
            const isEdge = (sibling: Node | null) => sibling === null || BLOCK_TAGS.has(sibling.nodeName.toUpperCase());
            let text = (node.textContent ?? "").replace(/\n {2,}/g, " ").replace(/^\n+$/, " ");
            if (isEdge(node.previousSibling)) text = text.replace(/^[ \n]+/, "");
            if (isEdge(node.nextSibling)) text = text.replace(/[ \n]+$/, "");
            return text === "" ? [] : [JSON.stringify(text)];
        }
        if (!(node instanceof Element)) return [];
        const name = node.nodeName.toLowerCase();
        return [`<${[name, ...describeAttributes(node)].join(" ")}>`, ...describeNodes(node), `</${name}>`];
    });

/** React は、並んだ文字を別々のノードにするので、つないでから比べる */
const describeElement = (element: Element): string[] => {
    element.normalize();
    return describeNodes(element);
};

const normalizeCss = (css: string): string =>
    css
        .replace(/\/\*[\s\S]*?\*\//g, "")
        .replace(/\s+/g, " ")
        .trim();

/** ResumePages が表示した、先頭のページの書類の本体と、書類の CSS */
const renderPages = (resumeName: string, settings: PdfSettings) => {
    const { container } = render(
        <ResumePages resumeDocument={buildResumeDocument(readResume(resumeName))} settings={settings} />,
    );
    const { shadowRoot } = container.firstElementChild!;
    return {
        paper: shadowRoot!.querySelector(".paper")!,
        css: normalizeCss(shadowRoot!.querySelector("style")!.textContent),
    };
};

const cases = ["full", "empty"].flatMap((resumeName) =>
    Object.entries(settingsByName).map(([settingsName, settings]) => ({
        file: `${resumeName}.${settingsName}.html`,
        resumeName,
        settings,
    })),
);

describe("プレビューの書類と PDF のひな形", () => {
    beforeEach(() => {
        // happy-dom には、フォントの読み込みの状態が無い
        Object.defineProperty(document, "fonts", { configurable: true, value: new EventTarget() });
    });

    it.each(cases)("$file の本文と同じ HTML になること", ({ file, resumeName, settings }) => {
        const template = new DOMParser().parseFromString(readFile(file), "text/html");

        const { container } = render(
            <ResumeDocumentBody resumeDocument={buildResumeDocument(readResume(resumeName))} settings={settings} />,
        );

        expect(describeElement(template.body)).not.toEqual([]);
        expect(describeElement(container)).toEqual(describeElement(template.body));
    });

    it.each(cases)("$file の body と同じ class を、書類の外側の要素に付けること", ({ file, resumeName, settings }) => {
        const template = new DOMParser().parseFromString(readFile(file), "text/html");
        expect(template.body.getAttributeNames()).toEqual(["class"]);

        const { paper } = renderPages(resumeName, settings);

        expect([...paper.classList]).toEqual(["paper", ...template.body.classList]);
    });

    it.each(cases)("$file の @page と、用紙の余白とページ番号が同じになること", ({ file, resumeName, settings }) => {
        const templateCss = normalizeCss(readFile(file));
        const page =
            /@page \{ size: A4; margin: calc\((\d+)mm \+ ([\d.]+)pt\) (\d+)mm (\d+)mm (\d+)mm; @bottom-center \{ content: counter\(page\) " \/ " counter\(pages\); font-family: ([^;]+); font-size: (\d+px); color: (#\d+); \} \} @page :first \{ margin-top: (\d+)mm; \}/.exec(
                templateCss,
            );
        expect(page).not.toBeNull();
        const [top, nextTop, right, bottom, left, , , , firstTop] = page!.slice(1).map(Number);
        const [numberFont, numberSize, numberColor] = page!.slice(6);
        expect(top).toBe(firstTop);
        // プレビューのフォントは別の名前で登録するので、ページ番号と本文のフォントが同じことを、ひな形とプレビューのそれぞれで確認する
        expect(templateCss).toContain(` body { font-family: ${numberFont};`);

        const { css } = renderPages(resumeName, settings);

        const readRule = (selector: string) =>
            Object.fromEntries(
                css
                    .split(`} ${selector} {`)
                    .slice(1)
                    .flatMap((rule) => rule.split("}")[0]!.split(";"))
                    .map((line) => line.split(/: (.*)/).map((text) => text.trim())),
            ) as Record<string, string>;
        const width = 210 - left! - right!;
        const height = `297mm - ${top! + bottom!}mm`;
        expect(readRule(".page")).toMatchObject({ width: "210mm", height: "297mm" });
        expect(readRule(".page-content")).toMatchObject({
            top: `${top}mm`,
            left: `${left}mm`,
            width: `${width}mm`,
            height: `calc(${height})`,
        });
        expect(readRule(".paper")).toMatchObject({
            top: `${nextTop}pt`,
            width: `${width}mm`,
            height: `calc(${height} - ${nextTop}pt)`,
            "column-width": `${width}mm`,
            "column-gap": `${left! + right!}mm`,
        });
        expect(readRule(".paper > .header")).toMatchObject({ "margin-top": `-${nextTop}pt` });
        expect(readRule(".page-number")).toMatchObject({
            "font-family": readRule(".paper")["font-family"],
            "font-size": numberSize,
            color: numberColor,
        });
        // 見出しの行を繰り返すのは、ひな形が display を変更していない表だけになる
        expect(templateCss).toContain(".work-table thead { display: table-row-group; }");
        expect(readRule(".sub-table thead")).toMatchObject({ "break-inside": "avoid" });
    });

    it.each(cases)("$file の CSS と同じ内容になること", ({ file, settings }) => {
        const templateCss = /<style>([\s\S]*?)<\/style>/.exec(readFile(file))?.[1] ?? "";
        const { fontSizes, tableHeaderColor } = buildResumePdfSettingsPayload(settings);
        const fontFamily = settings.fontFamily === "NotoSansJP" ? "Noto Sans JP" : "Noto Serif JP";

        const css = buildResumeDocumentCss({
            fontFamily: `"${fontFamily}", sans-serif`,
            fontSizes,
            tableHeaderColor: `#${tableHeaderColor.hex}`,
        });

        // 用紙は上のテストが、フォントの読み込みは documentFont.test.ts が比べる
        const expected = normalizeCss(templateCss)
            .replace(/@font-face \{[^}]*\} ?/g, "")
            .replace(/@page[^{]*\{(?:[^{}]|\{[^}]*\})*\} ?/g, "")
            .replace("html, body { margin: 0; padding: 0; } ", "")
            .replace(/(^|\} )body \{/, "$1.paper {")
            .replace("body>", ".paper>");
        expect(normalizeCss(css)).toBe(expected);
    });

    it("会社ごとに分けた書類をつなぐと、分けない書類と同じ会社と項目が並ぶこと", () => {
        const resumeDocument = buildResumeDocument(readResume("full"));
        const settings = settingsByName.standard!;
        const count = resumeDocument.companies.length;

        const whole = render(<ResumeDocumentBody resumeDocument={resumeDocument} settings={settings} />);
        const parts = render(
            <>
                {resumeDocument.companies.map((_, index) => (
                    <ResumeDocumentBody
                        key={index}
                        resumeDocument={resumeDocument}
                        settings={settings}
                        part={{
                            companies: { from: index, to: index + 1 },
                            isFirst: index === 0,
                            isLast: index === count - 1,
                        }}
                    />
                ))}
            </>,
        );

        expect(count).toBeGreaterThan(1);
        const readTexts = (element: Element) => describeElement(element).filter((line) => !line.startsWith("<"));
        expect(readTexts(parts.container)).toEqual(readTexts(whole.container));
    });
});
