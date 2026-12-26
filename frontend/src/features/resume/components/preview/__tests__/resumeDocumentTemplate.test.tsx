import { render } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import {
    buildResumeDocument,
    buildResumeDocumentCss,
    buildResumePdfSettingsPayload,
    ResumeDocumentBody,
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
        const name = `${node.nodeName.toLowerCase()}.${node.className}`;
        return [`<${name}>`, ...describeNodes(node), `</${name}>`];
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

const cases = ["full", "empty"].flatMap((resumeName) =>
    Object.entries(settingsByName).map(([settingsName, settings]) => ({
        file: `${resumeName}.${settingsName}.html`,
        resumeName,
        settings,
    })),
);

describe("プレビューの書類と PDF のひな形", () => {
    it.each(cases)("$file の本文と同じ HTML になること", ({ file, resumeName, settings }) => {
        const template = new DOMParser().parseFromString(readFile(file), "text/html");

        const { container } = render(
            <ResumeDocumentBody resumeDocument={buildResumeDocument(readResume(resumeName))} settings={settings} />,
        );

        expect(describeElement(template.body)).not.toEqual([]);
        expect(describeElement(container)).toEqual(describeElement(template.body));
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

        // 用紙とフォントの読み込みは、プレビューでは ResumePages と documentFont が決める
        const expected = normalizeCss(templateCss)
            .replace(/@font-face \{[^}]*\} ?/g, "")
            .replace(/@page[^{]*\{(?:[^{}]|\{[^}]*\})*\} ?/g, "")
            .replace(/html, body \{[^}]*\} ?/, "")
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
