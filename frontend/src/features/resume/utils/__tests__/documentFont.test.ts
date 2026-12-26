import { vi } from "vitest";

import templateHtml from "../../../../../../backend/internal/resume/testdata/export/html/full.standard.html?raw";

const fontCss = vi.hoisted(() => ({ load: vi.fn<() => string>() }));

vi.mock("@/features/resume/styles/noto-sans-jp.css?inline", () => ({
    get default() {
        return fontCss.load();
    },
}));
vi.mock("@/features/resume/styles/noto-serif-jp.css?inline", () => ({
    default: "@font-face{font-family:'Noto Serif JP';src:url(/serif.woff2)}",
}));

const registeredCss = () => Array.from(document.head.querySelectorAll("style"), (style) => style.textContent);

/** PDF のひな形が、フォントごとに指定した文字の上下の高さ。太さによらず同じ値になる */
const readTemplateMetrics = (name: string): string[] => [
    ...new Set(
        [...templateHtml.matchAll(/@font-face \{([^}]*)\}/g)]
            .map(([, body]) => body!)
            .filter((body) => body.includes(`font-family: "${name}"`))
            .map((body) =>
                [...body.matchAll(/(ascent|descent)-override: ([\d.]+%)/g)]
                    .map(([, k, v]) => `${k}-override:${v}`)
                    .join(";"),
            ),
    ),
];

/** 登録したかどうかはモジュールが覚えているので、テストごとに読み込み直す */
const importModule = async () => {
    vi.resetModules();
    return import("@/features/resume/utils/documentFont");
};

describe("registerDocumentFont", () => {
    beforeEach(() => {
        document.head.replaceChildren();
        fontCss.load.mockReset();
        fontCss.load.mockReturnValue("@font-face{font-family:Noto Sans JP;src:url(/sans.woff2)}");
    });

    it.each([
        { fontFamily: "NotoSansJP", templateName: "Noto Sans JP", url: "/sans.woff2" },
        { fontFamily: "NotoSerifJP", templateName: "Noto Serif JP", url: "/serif.woff2" },
    ] as const)(
        "$fontFamily を、画面のフォントと違う、書類の CSS が使う名前と、PDF と同じ文字の高さで登録すること",
        async ({ fontFamily, templateName, url }) => {
            const { getDocumentFontFamily, registerDocumentFont } = await importModule();

            await registerDocumentFont(fontFamily);

            const [name] = getDocumentFontFamily(fontFamily).split(",");
            expect(name).toContain("KeirekiPro");
            const metrics = readTemplateMetrics(templateName);
            expect(metrics).toEqual([expect.stringMatching(/^ascent-.+;descent-/)]);
            expect(registeredCss()).toEqual([`@font-face{font-family:${name};${metrics[0]};src:url(${url})}`]);
        },
    );

    it("同じフォントを2回登録しないこと", async () => {
        const { registerDocumentFont } = await importModule();

        await Promise.all([registerDocumentFont("NotoSansJP"), registerDocumentFont("NotoSansJP")]);

        expect(registeredCss()).toHaveLength(1);
    });

    it("読み込めなかったときは、次に登録するときに読み込み直すこと", async () => {
        const { registerDocumentFont } = await importModule();
        fontCss.load.mockImplementationOnce(() => {
            throw new Error("読み込めない");
        });

        await registerDocumentFont("NotoSansJP");
        expect(registeredCss()).toEqual([]);

        await registerDocumentFont("NotoSansJP");
        expect(registeredCss()).toHaveLength(1);
    });
});
