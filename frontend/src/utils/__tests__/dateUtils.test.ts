import { describe, expect, it } from "vitest";

import { formatDate, formatDateJa } from "@/utils";

describe("formatDate", () => {
    it("空文字列の場合は空文字を返す", () => {
        expect(formatDate("")).toBe("");
    });

    it("有効な日付文字列をYYYY/MM形式で返す", () => {
        expect(formatDate("2025-07-15T00:00:00Z")).toBe("2025/07");
        expect(formatDate("1999-12-31")).toBe("1999/12");
        expect(formatDate("2000-01-01T12:34:56+09:00")).toBe("2000/01");
    });
});

describe("formatDateJa", () => {
    it("空文字列の場合は空文字を返す", () => {
        expect(formatDateJa("")).toBe("");
    });

    it("有効な日付文字列をYYYY年M月D日形式で返す", () => {
        expect(formatDateJa("2026-12-01")).toBe("2026年12月1日");
    });

    it("小数秒が3桁を超える日時でも年月日だけを返す", () => {
        expect(formatDateJa("2025-12-16T06:04:32.407708")).toBe("2025年12月16日");
    });
});
