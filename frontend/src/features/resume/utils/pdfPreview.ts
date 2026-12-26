import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";

export const PDF_FONT_SIZE_OPTIONS = [6, 8, 9, 10, 11, 12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 36, 48, 64, 72];

export const DEFAULT_RESUME_PDF_SETTINGS: PdfSettings = {
    layout: "standard",
    companyPageBreak: true,
    fontFamily: "NotoSansJP",
    fontSizes: {
        title: 16,
        date: 10,
        fullName: 10,
        sectionHeading: 11.5,
    },
    tableHeaderColor: {
        hex: "d9d9d9",
    },
};

/**
 * フォントサイズをExcelに近い0.5刻みへ補正する
 *
 * 10分の1の位は、値を最も短い10進数の書き方にした字の、小数点のあとの1字目で決める。
 * 6.3 のような値は 6.2999… として持たれ、掛け算で求めると位が1つ小さくなるためである。
 * サーバーも同じ決め方で丸める(backend/internal/resume/exportsettings.go の normalizeFontSize)。
 */
export const normalizePdfFontSize = (value: number): number => {
    const clamped = Math.min(72, Math.max(6, value));
    const floor = Math.floor(clamped);
    const fraction = String(clamped).split(".")[1] ?? "";
    const tenths = Number(fraction.charAt(0) || "0");

    if (tenths <= 2) {
        return floor;
    }
    if (tenths <= 7) {
        return floor + 0.5;
    }
    return floor + 1;
};

export const hexToRgb = (hex: string) => {
    const normalized = hex.replace("#", "").toLowerCase();
    return {
        r: Number.parseInt(normalized.slice(0, 2), 16),
        g: Number.parseInt(normalized.slice(2, 4), 16),
        b: Number.parseInt(normalized.slice(4, 6), 16),
    };
};

export const rgbToHex = (r: number, g: number, b: number): string =>
    [r, g, b].map((value) => value.toString(16).padStart(2, "0")).join("");

export const getTableHeaderHex = (settings: PdfSettings): string =>
    (
        settings.tableHeaderColor.hex ??
        rgbToHex(
            settings.tableHeaderColor.rgb?.r ?? 217,
            settings.tableHeaderColor.rgb?.g ?? 217,
            settings.tableHeaderColor.rgb?.b ?? 217,
        )
    ).toLowerCase();

export const isSameResumePdfSettings = (left: PdfSettings, right: PdfSettings): boolean =>
    left.layout === right.layout &&
    left.companyPageBreak === right.companyPageBreak &&
    left.fontFamily === right.fontFamily &&
    left.fontSizes.title === right.fontSizes.title &&
    left.fontSizes.date === right.fontSizes.date &&
    left.fontSizes.fullName === right.fontSizes.fullName &&
    left.fontSizes.sectionHeading === right.fontSizes.sectionHeading &&
    getTableHeaderHex(left) === getTableHeaderHex(right);

export const buildResumePdfSettingsPayload = (settings: PdfSettings): PdfSettings => {
    const hex = getTableHeaderHex(settings);

    return {
        ...settings,
        fontSizes: {
            title: normalizePdfFontSize(settings.fontSizes.title),
            date: normalizePdfFontSize(settings.fontSizes.date),
            fullName: normalizePdfFontSize(settings.fontSizes.fullName),
            sectionHeading: normalizePdfFontSize(settings.fontSizes.sectionHeading),
        },
        tableHeaderColor: {
            hex: hex.toLowerCase(),
        },
    };
};
