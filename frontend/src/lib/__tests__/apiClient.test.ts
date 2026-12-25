import { vi } from "vitest";

import { toastMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { ApiError, isAbortError, isApiError, protectedFetch, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { resetStoresAndMocks } from "@/test";
import type { User } from "@/types";
import { takeLoginReturnPath } from "@/utils";

const API_URL = "http://localhost:8080/api";
const REFRESH_URL = `${API_URL}/auth/token/refresh`;
const DEFAULT_ACCEPT = "application/json, text/plain, */*";

type FetchCall = { url: string; init: RequestInit };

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

const routeFetch = (route: (url: string, count: number) => Response | Promise<Response>) => {
    const calls: FetchCall[] = [];
    const counts = new Map<string, number>();
    vi.stubGlobal(
        "fetch",
        vi.fn(async (url: RequestInfo | URL, init?: RequestInit) => {
            const key = String(url);
            calls.push({ url: key, init: init ?? {} });
            const count = (counts.get(key) ?? 0) + 1;
            counts.set(key, count);
            return route(key, count);
        }),
    );
    return calls;
};

const deferred = <T>() => {
    let resolve!: (value: T) => void;
    const promise = new Promise<T>((done) => {
        resolve = done;
    });
    return { promise, resolve };
};

const headersOf = (call: FetchCall) => new Headers(call.init.headers);

describe("apiClient", () => {
    let assign: ReturnType<typeof vi.spyOn>;
    let replace: ReturnType<typeof vi.spyOn>;

    beforeEach(() => {
        resetStoresAndMocks([]);
        assign = vi.spyOn(window.location, "assign").mockImplementation(() => {});
        replace = vi.spyOn(window.location, "replace").mockImplementation(() => {});
        vi.stubEnv("VITE_API_URL", `${API_URL}/`);
        vi.spyOn(document, "cookie", "get").mockReturnValue("");
    });

    afterEach(() => {
        vi.unstubAllGlobals();
        vi.unstubAllEnvs();
        vi.restoreAllMocks();
        vi.stubEnv("VITE_API_URL", API_URL);
        sessionStorage.clear();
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
                skipErrorPage: true,
            });

            expect(calls[0].init).not.toHaveProperty("accept");
            expect(calls[0].init).not.toHaveProperty("responseType");
            expect(calls[0].init).not.toHaveProperty("skipAuthRefresh");
            expect(calls[0].init).not.toHaveProperty("skipErrorPage");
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

    describe("トークンの取り直し", () => {
        beforeEach(() => {
            useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });
        });

        /** 前の非同期の処理を流し切る */
        const settle = () => new Promise((done) => setTimeout(done, 20));

        it("401 で取り直しを1回だけ送り、元の要求を1回送り直す", async () => {
            const calls = routeFetch((url, count) => {
                if (url === REFRESH_URL) {
                    return new Response(null, { status: 200 });
                }
                return count === 1 ? jsonResponse({}, 401) : jsonResponse({ id: "r-1" });
            });

            const response = await protectedFetch<{ data: { id: string } }>("/api/resumes", { method: "GET" });

            expect(calls.map((call) => call.url)).toEqual([`${API_URL}/resumes`, REFRESH_URL, `${API_URL}/resumes`]);
            const refresh = calls[1];
            expect(refresh.init.method).toBe("POST");
            expect(refresh.init.body).toBe("null");
            expect(refresh.init.credentials).toBe("include");
            expect(headersOf(refresh).get("Content-Type")).toBe("application/json");
            expect(headersOf(refresh).get("Accept")).toBe(DEFAULT_ACCEPT);
            expect(response.data).toEqual({ id: "r-1" });
            expect(replace).not.toHaveBeenCalled();
        });

        it("取り直しの間の 401 でも取り直しは1回で、どちらも送り直す", async () => {
            const refresh = deferred<Response>();
            const calls = routeFetch((url, count) => {
                if (url === REFRESH_URL) {
                    return refresh.promise;
                }
                return count === 1 ? jsonResponse({}, 401) : jsonResponse({ url });
            });

            const first = protectedFetch("/api/resumes", { method: "GET" });
            const second = protectedFetch("/api/users/me", { method: "GET" });
            await vi.waitFor(() => expect(calls.some((call) => call.url === REFRESH_URL)).toBe(true));
            await settle();
            refresh.resolve(new Response(null, { status: 200 }));
            await Promise.all([first, second]);

            const urls = calls.map((call) => call.url);
            expect(urls.filter((url) => url === REFRESH_URL)).toHaveLength(1);
            expect(urls.filter((url) => url === `${API_URL}/resumes`)).toHaveLength(2);
            expect(urls.filter((url) => url === `${API_URL}/users/me`)).toHaveLength(2);
        });

        it("取り直しの間に始まった要求は取り直しを待つ", async () => {
            const refresh = deferred<Response>();
            const calls = routeFetch((url, count) => {
                if (url === REFRESH_URL) {
                    return refresh.promise;
                }
                if (url === `${API_URL}/resumes`) {
                    return count === 1 ? jsonResponse({}, 401) : jsonResponse({});
                }
                return jsonResponse([]);
            });

            const first = protectedFetch("/api/resumes", { method: "GET" });
            await vi.waitFor(() => expect(calls.some((call) => call.url === REFRESH_URL)).toBe(true));
            const later = protectedFetch("/api/certifications", { method: "GET" });
            await settle();

            expect(calls.some((call) => call.url === `${API_URL}/certifications`)).toBe(false);

            refresh.resolve(new Response(null, { status: 200 }));
            await Promise.all([first, later]);

            const urls = calls.map((call) => call.url);
            expect(urls.indexOf(`${API_URL}/certifications`)).toBeGreaterThan(urls.indexOf(REFRESH_URL));
        });

        it.each([
            ["/user?tab=notice", "/user?tab=notice"],
            ["/resume/list", null],
        ])("%s で取り直せなければ、ログインのあとに開く画面として %s を残す", async (current, returned) => {
            window.history.replaceState(null, "", current);
            routeFetch(() => jsonResponse({}, 401));

            await protectedFetch("/api/users/me", { method: "GET" }).catch(() => undefined);

            expect(replace).toHaveBeenCalledWith(paths.login);
            expect(takeLoginReturnPath()).toBe(returned);
            window.history.replaceState(null, "", "/");
        });

        it("取り直せなければ知らせを残してログインの画面に移る", async () => {
            const refresh = deferred<Response>();
            const calls = routeFetch((url) => {
                if (url === REFRESH_URL) {
                    return refresh.promise;
                }
                return url === `${API_URL}/resumes` ? jsonResponse({}, 401) : jsonResponse([]);
            });

            const first = protectedFetch("/api/resumes", { method: "GET" }).catch((caught: unknown) => caught);
            await vi.waitFor(() => expect(calls.some((call) => call.url === REFRESH_URL)).toBe(true));
            const waiting = protectedFetch("/api/certifications", { method: "GET" }).catch((caught: unknown) => caught);
            refresh.resolve(jsonResponse({}, 500));
            const [firstError, waitingError] = await Promise.all([first, waiting]);

            // 取り直しの失敗に、共通のエラーの扱いを先に当てている
            expect(useNotificationStore.getState().message).toBe(toastMessage.serverError);
            expect(JSON.parse(sessionStorage.getItem("global-toast") ?? "null")).toEqual({
                m: toastMessage.unauthorized,
                t: "error",
            });
            expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
            expect(replace).toHaveBeenCalledWith(paths.login);
            expect(isAbortError(firstError)).toBe(true);
            expect(isAbortError(waitingError)).toBe(true);
            expect(useErrorMessageStore.getState().message).toBeNull();
            const urls = calls.map((call) => call.url);
            expect(urls.filter((url) => url === `${API_URL}/resumes`)).toHaveLength(1);
            expect(urls).not.toContain(`${API_URL}/certifications`);
        });

        it("送り直した要求の 401 では取り直さない", async () => {
            const calls = routeFetch((url) =>
                url === REFRESH_URL ? new Response(null, { status: 200 }) : jsonResponse({}, 401),
            );

            const error = await protectedFetch("/api/resumes", { method: "GET" }).catch((caught: unknown) => caught);

            expect(isApiError(error)).toBe(true);
            expect((error as ApiError).status).toBe(401);
            expect(calls.map((call) => call.url)).toEqual([`${API_URL}/resumes`, REFRESH_URL, `${API_URL}/resumes`]);
            expect(replace).not.toHaveBeenCalled();
        });

        it("skipAuthRefresh の要求は取り直さない", async () => {
            const calls = routeFetch(() => jsonResponse({}, 401));

            const error = await protectedFetch("/api/users/me", { method: "GET", skipAuthRefresh: true }).catch(
                (caught: unknown) => caught,
            );

            expect((error as ApiError).status).toBe(401);
            expect(calls.map((call) => call.url)).toEqual([`${API_URL}/users/me`]);
        });

        it("ログインが要らない要求は 401 でも取り直さない", async () => {
            const calls = routeFetch(() => jsonResponse({}, 401));

            const error = await publicFetch("/api/auth/login", { method: "POST", body: "{}" }).catch(
                (caught: unknown) => caught,
            );

            expect((error as ApiError).status).toBe(401);
            expect(calls.map((call) => call.url)).toEqual([`${API_URL}/auth/login`]);
        });
    });

    describe("送ったあとにログインが終わったとき", () => {
        const user = { id: "user-1" } as User;

        beforeEach(() => {
            useUserAuthStore.setState({ user, isAuthenticated: true });
        });

        const caught = (promise: Promise<unknown>) => promise.catch((error: unknown) => error);

        it.each([
            ["成功の答え", () => Promise.resolve(jsonResponse({ id: "r-1" }))],
            ["入力の誤りの答え", () => Promise.resolve(jsonResponse({ message: "誤り", errors: {} }, 400))],
            ["トークンの期限切れの答え", () => Promise.resolve(jsonResponse({}, 401))],
            ["許されていない答え", () => Promise.resolve(jsonResponse({}, 403))],
            ["サーバーのエラーの答え", () => Promise.resolve(jsonResponse({}, 500))],
            ["答えが返らない失敗", () => Promise.reject(new TypeError("Failed to fetch"))],
        ])("%sを捨て、取り消しとして失敗し、画面を動かさない", async (_, arrive) => {
            const gate = deferred<void>();
            const calls = routeFetch(() => gate.promise.then(arrive));

            const request = caught(protectedFetch("/api/resumes", { method: "GET" }));
            useUserAuthStore.getState().setLogout();
            gate.resolve();

            expect(isAbortError(await request)).toBe(true);
            expect(calls.map((call) => call.url)).toEqual([`${API_URL}/resumes`]);
            expect(assign).not.toHaveBeenCalled();
            expect(replace).not.toHaveBeenCalled();
            expect(useNotificationStore.getState().message).toBeNull();
            expect(useErrorMessageStore.getState().message).toBeNull();
        });

        it("別の利用者に替わったときも、前の利用者の答えを捨てる", async () => {
            const answer = deferred<Response>();
            routeFetch(() => answer.promise);

            const request = caught(protectedFetch("/api/resumes", { method: "GET" }));
            useUserAuthStore.getState().setLogin({ id: "user-2" } as User);
            answer.resolve(jsonResponse({ id: "r-1" }));

            expect(isAbortError(await request)).toBe(true);
        });

        it("同じ利用者の情報が変わっただけなら、答えを返す", async () => {
            const answer = deferred<Response>();
            routeFetch(() => answer.promise);

            const request = protectedFetch<{ data: unknown }>("/api/resumes", { method: "GET" });
            useUserAuthStore.getState().updateUserInfo({ username: "新しい名前" });
            answer.resolve(jsonResponse({ id: "r-1" }));

            expect((await request).data).toEqual({ id: "r-1" });
        });

        it.each([
            ["取り直せた", 200],
            ["取り直せなかった", 401],
        ])("トークンの取り直しが%s場合も、要求を送らず、知らせも画面の移動も出さない", async (_, status) => {
            const refresh = deferred<Response>();
            const calls = routeFetch((url) => (url === REFRESH_URL ? refresh.promise : jsonResponse({}, 401)));

            const first = caught(protectedFetch("/api/resumes", { method: "GET" }));
            await vi.waitFor(() => expect(calls.some((call) => call.url === REFRESH_URL)).toBe(true));
            const waiting = caught(protectedFetch("/api/certifications", { method: "GET" }));
            useUserAuthStore.getState().setLogout();
            refresh.resolve(new Response(null, { status }));

            expect(isAbortError(await first)).toBe(true);
            expect(isAbortError(await waiting)).toBe(true);
            expect(calls.map((call) => call.url)).toEqual([`${API_URL}/resumes`, REFRESH_URL]);
            expect(sessionStorage.getItem("global-toast")).toBeNull();
            expect(replace).not.toHaveBeenCalled();
        });

        it("次の利用者の要求は、前の利用者のトークンの取り直しを待たずに送り、答えを返す", async () => {
            const refresh = deferred<Response>();
            const calls = routeFetch((url) => {
                if (url === REFRESH_URL) return refresh.promise;
                return url === `${API_URL}/users/me` ? jsonResponse({ id: "user-2" }) : jsonResponse({}, 401);
            });
            const previous = caught(protectedFetch("/api/resumes", { method: "GET" }));
            await vi.waitFor(() => expect(calls.some((call) => call.url === REFRESH_URL)).toBe(true));
            useUserAuthStore.getState().setLogin({ id: "user-2" } as User);

            const response = await protectedFetch<{ data: unknown }>("/api/users/me", { method: "GET" });

            expect(response.data).toEqual({ id: "user-2" });
            refresh.resolve(new Response(null, { status: 200 }));
            expect(isAbortError(await previous)).toBe(true);
        });
    });

    describe("共通のエラーの扱い", () => {
        it("失敗した要求に共通のエラーの扱いを当て、誤りを投げ直す", async () => {
            useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });
            stubFetch([jsonResponse({}, 500), jsonResponse({}, 403)]);

            await expect(protectedFetch("/api/resumes", { method: "GET" })).rejects.toBeInstanceOf(ApiError);
            expect(useNotificationStore.getState().message).toBe(toastMessage.serverError);

            await expect(publicFetch("/api/auth/login", { method: "POST", body: "{}" })).rejects.toBeInstanceOf(
                ApiError,
            );
            expect(useNotificationStore.getState().message).toBe(toastMessage.forbidden);
            expect(replace).not.toHaveBeenCalled();
            expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
        });

        it("本文を読む途中で切れたときも、状態の番号が 0 の ApiError を投げる", async () => {
            const broken = {
                status: 200,
                headers: new Headers(),
                text: () => Promise.reject(new TypeError("network error")),
            } as unknown as Response;
            stubFetch([broken]);

            const error = await protectedFetch("/api/resumes", { method: "GET" }).catch((caught: unknown) => caught);

            expect(isApiError(error)).toBe(true);
            expect((error as ApiError).status).toBe(0);
            expect(assign).toHaveBeenCalledWith(paths.serverError);
        });
    });

    describe("skipErrorPage を渡したとき", () => {
        const autoSave = (url = "/api/resumes/r-1/basic") =>
            protectedFetch(url, { method: "PUT", body: "{}", skipErrorPage: true }).catch((caught: unknown) => caught);

        beforeEach(() => {
            useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });
        });

        it.each([
            [0, new TypeError("Failed to fetch")],
            [502, jsonResponse({}, 502)],
            [503, jsonResponse({}, 503)],
            [504, jsonResponse({}, 504)],
        ])("状態の番号が %i の失敗でも別の画面へ移らず、誤りを投げること", async (status, response) => {
            stubFetch([response]);

            const error = await autoSave();

            expect((error as ApiError).status).toBe(status);
            expect(assign).not.toHaveBeenCalled();
        });

        it("つながらなかった失敗のほかは、共通のエラーの扱いを当てること", async () => {
            stubFetch([
                jsonResponse({}, 500),
                jsonResponse({ message: "誤り", errors: { lastName: ["入力してください。"] } }, 400),
            ]);

            await autoSave();
            expect(useNotificationStore.getState().message).toBe(toastMessage.serverError);

            await autoSave();
            expect(useErrorMessageStore.getState().errors).toEqual({ lastName: ["入力してください。"] });
        });

        it("トークンの取り直しがつながらなかったときは、ログアウトも移動もせず、誤りを投げること", async () => {
            const calls = routeFetch((url) => jsonResponse({}, url === REFRESH_URL ? 503 : 401));

            const error = await autoSave();

            expect((error as ApiError).status).toBe(503);
            expect(calls.map((call) => call.url)).toEqual([`${API_URL}/resumes/r-1/basic`, REFRESH_URL]);
            expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
            expect(assign).not.toHaveBeenCalled();
            expect(replace).not.toHaveBeenCalled();
        });

        it("トークンを取り直せない答えが返ったときは、ログインの画面に移ること", async () => {
            routeFetch(() => jsonResponse({}, 401));

            const error = await autoSave();

            expect(isAbortError(error)).toBe(true);
            expect(replace).toHaveBeenCalledWith(paths.login);
        });

        it("取り直しを待っていた、skipErrorPage を渡していない要求は、メンテナンスの画面に移ること", async () => {
            const refresh = deferred<Response>();
            const calls = routeFetch((url) => (url === REFRESH_URL ? refresh.promise : jsonResponse({}, 401)));

            const saving = autoSave();
            await vi.waitFor(() => expect(calls.some((call) => call.url === REFRESH_URL)).toBe(true));
            const waiting = protectedFetch("/api/certifications", { method: "GET" }).catch((caught: unknown) => caught);
            refresh.resolve(jsonResponse({}, 503));
            const errors = await Promise.all([saving, waiting]);

            expect(errors.map((error) => (error as ApiError).status)).toEqual([503, 503]);
            expect(assign).toHaveBeenCalledTimes(1);
            expect(assign).toHaveBeenCalledWith(paths.maintenance);
        });
    });
});
