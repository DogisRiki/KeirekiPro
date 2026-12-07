import { vi } from "vitest";

import { ApiError, isAbortError, isApiError, protectedFetch, publicFetch } from "@/lib/apiClient";

const API_URL = "http://localhost:8080/api";
const DEFAULT_ACCEPT = "application/json, text/plain, */*";

type FetchCall = { url: string; init: RequestInit };

/**
 * ブラウザの fetch の代わりに、受け取った要求を記録して、決めた答えを順に返す
 */
const stubFetch = (responses: Array<Response | Error>) => {
    const calls: FetchCall[] = [];
    const fetchMock = vi.fn(async (url: RequestInfo | URL, init?: RequestInit) => {
        calls.push({ url: String(url), init: init ?? {} });
        const next = responses[calls.length - 1] ?? new Response("", { status: 200 });
        if (next instanceof Error) {
            throw next;
        }
        return next;
    });
    vi.stubGlobal("fetch", fetchMock);
    return { calls, fetchMock };
};

const jsonResponse = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const headersOf = (call: FetchCall) => new Headers(call.init.headers);

describe("apiClient", () => {
    beforeEach(() => {
        vi.stubEnv("VITE_API_URL", `${API_URL}/`);
        vi.spyOn(document, "cookie", "get").mockReturnValue("");
    });

    afterEach(() => {
        vi.unstubAllGlobals();
        vi.unstubAllEnvs();
        vi.restoreAllMocks();
        vi.stubEnv("VITE_API_URL", API_URL);
    });

    describe("宛先と Cookie", () => {
        it("VITE_API_URL の末尾の / を除き、パスの先頭の /api を除いてつなぐ", async () => {
            const { calls } = stubFetch([jsonResponse({ ok: true })]);

            await protectedFetch("/api/resumes/r-1/careers?sort=asc", { method: "GET" });
            await publicFetch("/api/auth/login", { method: "POST", body: "{}" });

            expect(calls.map((call) => call.url)).toEqual([
                `${API_URL}/resumes/r-1/careers?sort=asc`,
                `${API_URL}/auth/login`,
            ]);
        });

        it("ログインが要る要求も要らない要求も Cookie を送る", async () => {
            const { calls } = stubFetch([jsonResponse({}), jsonResponse({})]);

            await protectedFetch("/api/resumes", { method: "GET" });
            await publicFetch("/api/auth/login", { method: "POST", body: "{}" });

            expect(calls.map((call) => call.init.credentials)).toEqual(["include", "include"]);
            expect(calls.map((call) => call.init.method)).toEqual(["GET", "POST"]);
        });
    });

    describe("本文が FormData、無し、JSON のときのヘッダと本文", () => {
        it("FormData はそのまま渡し、Content-Type を付けない", async () => {
            const { calls } = stubFetch([jsonResponse({})]);
            const formData = new FormData();
            formData.append("username", "taro");

            await protectedFetch("/api/users/me", { method: "PUT", body: formData });

            expect(calls[0].init.body).toBe(formData);
            expect(headersOf(calls[0]).has("Content-Type")).toBe(false);
        });

        it("FormData のときは、呼び出し元が付けた Content-Type も外す", async () => {
            const { calls } = stubFetch([jsonResponse({})]);
            const formData = new FormData();

            await protectedFetch("/api/users/me", {
                method: "PUT",
                body: formData,
                headers: { "Content-Type": "multipart/form-data" },
            });

            expect(headersOf(calls[0]).has("Content-Type")).toBe(false);
        });

        it("本文が無いときは、本文も Content-Type も付けない", async () => {
            const { calls } = stubFetch([jsonResponse({})]);

            await protectedFetch("/api/resumes/r-1", { method: "DELETE" });

            expect(calls[0].init.body).toBeUndefined();
            expect(headersOf(calls[0]).has("Content-Type")).toBe(false);
        });

        it("本文が JSON の文字列のときは、Content-Type に application/json を付ける", async () => {
            const { calls } = stubFetch([jsonResponse({})]);
            const body = JSON.stringify({ email: "a@example.com" });

            await publicFetch("/api/auth/login", { method: "POST", body });

            expect(calls[0].init.body).toBe(body);
            expect(headersOf(calls[0]).get("Content-Type")).toBe("application/json");
        });
    });

    describe("accept を渡したときと渡さないときの Accept", () => {
        it("渡さないときは axios の初めの値を付ける", async () => {
            const { calls } = stubFetch([jsonResponse({}), jsonResponse({})]);

            await protectedFetch("/api/resumes", { method: "GET" });
            await publicFetch("/api/auth/login", { method: "POST", body: "{}" });

            expect(calls.map((call) => headersOf(call).get("Accept"))).toEqual([DEFAULT_ACCEPT, DEFAULT_ACCEPT]);
        });

        it("渡したときはその値を付ける", async () => {
            const { calls } = stubFetch([new Response(new Blob(["%PDF"]), { status: 200 })]);

            await protectedFetch("/api/resumes/r-1/export", {
                method: "POST",
                body: "{}",
                accept: "application/pdf, application/json",
                responseType: "blob",
            });

            expect(headersOf(calls[0]).get("Accept")).toBe("application/pdf, application/json");
        });

        it("apiClient だけが使う指定を fetch に渡さない", async () => {
            const { calls } = stubFetch([jsonResponse({})]);

            await protectedFetch("/api/users/me", {
                method: "GET",
                accept: "application/json",
                responseType: "json",
                skipAuthRefresh: true,
            });

            expect(calls[0].init).not.toHaveProperty("accept");
            expect(calls[0].init).not.toHaveProperty("responseType");
            expect(calls[0].init).not.toHaveProperty("skipAuthRefresh");
        });
    });

    describe("CSRF の対策のヘッダ", () => {
        it("ログインが要る要求には XSRF-TOKEN があればいつも付ける", async () => {
            vi.spyOn(document, "cookie", "get").mockReturnValue("SESSION=abc; XSRF-TOKEN=token%2Fvalue");
            const { calls } = stubFetch([jsonResponse({})]);

            await protectedFetch("/api/resumes", { method: "GET" });

            expect(new URL(calls[0].url).origin).not.toBe(location.origin);
            expect(headersOf(calls[0]).get("X-XSRF-TOKEN")).toBe("token/value");
        });

        it("ログインが要る要求でも、XSRF-TOKEN が無ければ付けない", async () => {
            vi.spyOn(document, "cookie", "get").mockReturnValue("SESSION=abc; XSRF-TOKEN-OLD=old");
            const { calls } = stubFetch([jsonResponse({})]);

            await protectedFetch("/api/resumes", { method: "GET" });

            expect(headersOf(calls[0]).has("X-XSRF-TOKEN")).toBe(false);
        });

        it("ログインが要らない要求は同じ宛先のときだけ付ける", async () => {
            vi.spyOn(document, "cookie", "get").mockReturnValue("XSRF-TOKEN=same");
            const { calls } = stubFetch([jsonResponse({}), jsonResponse({})]);

            await publicFetch("/api/auth/login", { method: "POST", body: "{}" });
            vi.stubEnv("VITE_API_URL", `${location.origin}/api/`);
            await publicFetch("/api/auth/login", { method: "POST", body: "{}" });

            expect(calls[0].url).toBe(`${API_URL}/auth/login`);
            expect(headersOf(calls[0]).has("X-XSRF-TOKEN")).toBe(false);
            expect(calls[1].url).toBe(`${location.origin}/api/auth/login`);
            expect(headersOf(calls[1]).get("X-XSRF-TOKEN")).toBe("same");
        });
    });

    describe("答えの読み方", () => {
        it("成功のときは本文と状態の番号とヘッダを返す", async () => {
            stubFetch([
                new Response(JSON.stringify({ id: "r-1" }), { status: 201, headers: { "X-Request-Id": "q-1" } }),
            ]);

            const response = await protectedFetch<{ data: { id: string }; status: number; headers: Headers }>(
                "/api/resumes",
                { method: "POST", body: "{}" },
            );

            expect(response.data).toEqual({ id: "r-1" });
            expect(response.status).toBe(201);
            expect(response.headers.get("X-Request-Id")).toBe("q-1");
        });

        it("JSON として読めない本文は文字列のまま、空の本文は空の文字列にする", async () => {
            stubFetch([new Response("# 経歴書", { status: 200 }), new Response(null, { status: 204 })]);

            const text = await protectedFetch<{ data: unknown }>("/api/resumes/r-1/export", { method: "POST" });
            const empty = await protectedFetch<{ data: unknown }>("/api/resumes/r-1", { method: "DELETE" });

            expect(text.data).toBe("# 経歴書");
            expect(empty.data).toBe("");
        });

        it("responseType が blob なら Blob で返す", async () => {
            stubFetch([new Response(new Blob(['{"a":1}'], { type: "application/json" }), { status: 200 })]);

            const response = await protectedFetch<{ data: Blob }>("/api/resumes/r-1/backup", {
                method: "GET",
                responseType: "blob",
            });

            expect(response.data).toBeInstanceOf(Blob);
            expect(await response.data.text()).toBe('{"a":1}');
        });

        it("200 から 299 のほかは、本文とヘッダを持つ ApiError を投げる", async () => {
            stubFetch([jsonResponse({ message: "入力エラーがあります。", errors: {} }, 400)]);

            const error = await publicFetch("/api/auth/login", { method: "POST", body: "{}" }).catch(
                (caught: unknown) => caught,
            );

            expect(isApiError(error)).toBe(true);
            expect(error).toBeInstanceOf(ApiError);
            expect((error as ApiError).status).toBe(400);
            expect((error as ApiError).data).toEqual({ message: "入力エラーがあります。", errors: {} });
            expect((error as ApiError).headers.get("Content-Type")).toBe("application/json");
        });

        it("答えが返らないときは、状態の番号が 0 の ApiError を投げる", async () => {
            stubFetch([new TypeError("Failed to fetch")]);

            const error = await protectedFetch("/api/resumes", { method: "GET" }).catch((caught: unknown) => caught);

            expect(isApiError(error)).toBe(true);
            expect((error as ApiError).status).toBe(0);
        });

        it("呼び出した側が取り消したときは、AbortError をそのまま投げる", async () => {
            const abortError = new DOMException("The operation was aborted.", "AbortError");
            stubFetch([abortError]);

            const error = await protectedFetch("/api/resumes", { method: "GET" }).catch((caught: unknown) => caught);

            expect(error).toBe(abortError);
            expect(isAbortError(error)).toBe(true);
            expect(isApiError(error)).toBe(false);
        });

        it("isAbortError は AbortError のほかを見分ける", () => {
            expect(isAbortError(new TypeError("Failed to fetch"))).toBe(false);
            expect(isAbortError(new ApiError(500, undefined, new Headers()))).toBe(false);
            expect(isAbortError("AbortError")).toBe(false);
            expect(isAbortError(null)).toBe(false);
        });
    });

    describe("送り直しと待つ時間", () => {
        it("503 と答えが返らないときに送り直さない", async () => {
            const { fetchMock } = stubFetch([jsonResponse({}, 503), new TypeError("Failed to fetch")]);

            await expect(protectedFetch("/api/resumes", { method: "GET" })).rejects.toBeInstanceOf(ApiError);
            await expect(publicFetch("/api/auth/login", { method: "POST", body: "{}" })).rejects.toBeInstanceOf(
                ApiError,
            );

            expect(fetchMock).toHaveBeenCalledTimes(2);
        });

        it("待つ時間の上限を設けない", async () => {
            const { calls } = stubFetch([jsonResponse({}), jsonResponse({})]);
            const controller = new AbortController();

            await protectedFetch("/api/resumes", { method: "GET" });
            await protectedFetch("/api/resumes", { method: "GET", signal: controller.signal });

            expect(calls[0].init.signal ?? undefined).toBeUndefined();
            expect(calls[1].init.signal).toBe(controller.signal);
        });
    });
});
