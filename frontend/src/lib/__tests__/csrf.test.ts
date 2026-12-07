import { vi } from "vitest";

import { readXsrfToken } from "@/lib/csrf";

describe("readXsrfToken", () => {
    afterEach(() => {
        vi.restoreAllMocks();
    });

    it("Cookie の XSRF-TOKEN を、URL の符号を戻して読む", () => {
        vi.spyOn(document, "cookie", "get").mockReturnValue("SESSION=abc; XSRF-TOKEN=token%2Fvalue; theme=dark");

        expect(readXsrfToken()).toBe("token/value");
    });

    it("XSRF-TOKEN が先頭にあっても読む", () => {
        vi.spyOn(document, "cookie", "get").mockReturnValue("XSRF-TOKEN=first;theme=dark");

        expect(readXsrfToken()).toBe("first");
    });

    it("XSRF-TOKEN で始まる別の名前を読まない", () => {
        vi.spyOn(document, "cookie", "get").mockReturnValue("XSRF-TOKEN-OLD=old; XSRF-TOKENS=many; SESSION=abc");

        expect(readXsrfToken()).toBeUndefined();
    });

    it("XSRF-TOKEN が無いときと値が空のときは何も返さない", () => {
        const cookie = vi.spyOn(document, "cookie", "get").mockReturnValue("SESSION=abc; XSRF-SESSION=other");
        expect(readXsrfToken()).toBeUndefined();

        cookie.mockReturnValue("XSRF-TOKEN=; SESSION=abc");
        expect(readXsrfToken()).toBeUndefined();
    });
});
