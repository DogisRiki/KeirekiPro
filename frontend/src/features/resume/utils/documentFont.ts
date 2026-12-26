import type { PdfSettingsFontFamily } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 書類のフォントの名前。テーマも "Noto Sans JP" を指定しているので、同じ名前で登録すると、
 * 書類を表示したときに画面全体のフォントまで変わる
 */
const REGISTERED_NAMES: Record<PdfSettingsFontFamily, string> = {
    NotoSansJP: "KeirekiPro Noto Sans JP",
    NotoSerifJP: "KeirekiPro Noto Serif JP",
};

const LOCAL_NAMES: Record<PdfSettingsFontFamily, string> = {
    NotoSansJP: "Noto Sans JP",
    NotoSerifJP: "Noto Serif JP",
};

/**
 * 文字の上下の高さ。PDF のひな形(backend/internal/resume/templates/resume.html.tmpl)の @font-face と同じ値にする。
 * フォントのファイルの値のままだと、文字の上下の位置が PDF とずれる
 */
const METRICS: Record<PdfSettingsFontFamily, string> = {
    NotoSansJP: "ascent-override:112.1%;descent-override:32.7%",
    NotoSerifJP: "ascent-override:111.2%;descent-override:32.5%",
};

/** フォントのパッケージの CSS を直接 import すると、最初に読み込むファイル(vite.config.ts の vendor)に入るので、styles の CSS から読み込む */
const importCss: Record<PdfSettingsFontFamily, () => Promise<{ default: string }>> = {
    NotoSansJP: () => import("@/features/resume/styles/noto-sans-jp.css?inline"),
    NotoSerifJP: () => import("@/features/resume/styles/noto-serif-jp.css?inline"),
};

/** 書類の CSS の font-family の値。フォントを読み込むまでと、読み込めないときは、PC に入っているフォントで表示する */
export const getDocumentFontFamily = (fontFamily: PdfSettingsFontFamily): string =>
    `"${REGISTERED_NAMES[fontFamily]}", "${LOCAL_NAMES[fontFamily]}", sans-serif`;

const requested = new Set<PdfSettingsFontFamily>();

/**
 * 書類のフォントを登録する。フォントのファイルは文字の範囲ごとに分かれていて、ブラウザは、表示する文字のファイルだけを読み込む
 */
export const registerDocumentFont = async (fontFamily: PdfSettingsFontFamily): Promise<void> => {
    if (requested.has(fontFamily)) return;
    requested.add(fontFamily);
    try {
        const { default: css } = await importCss[fontFamily]();
        const style = document.createElement("style");
        style.textContent = css.replace(
            /font-family:\s*["']?Noto (?:Sans|Serif) JP["']?/g,
            `font-family:"${REGISTERED_NAMES[fontFamily]}";${METRICS[fontFamily]}`,
        );
        document.head.append(style);
    } catch {
        // 次に書類を表示したときに読み込み直す
        requested.delete(fontFamily);
    }
};
