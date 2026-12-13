import { toastMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { handleApiError } from "@/lib/apiErrorHandler";
import { readXsrfToken, XSRF_HEADER_NAME } from "@/lib/csrf";
import { onUserSessionEnd, useUserAuthStore } from "@/stores";

/**
 * ヘッダ Accept を渡さないときに付ける値。今まで使っていた axios の初めの値と同じにする
 */
export const DEFAULT_ACCEPT = "application/json, text/plain, */*";

/**
 * apiClient に渡す要求の指定。fetch の指定に、apiClient だけが使う3つの指定を足したもの
 */
export type ApiRequestInit = RequestInit & {
    /** ヘッダ Accept の値。無いときは DEFAULT_ACCEPT を付ける */
    accept?: string;
    /** blob のときは本文を Blob で返す */
    responseType?: "json" | "blob";
    /** 401 のときにトークンを取り直さない */
    skipAuthRefresh?: boolean;
};

/**
 * 成功したときの答え。orval が作る関数の戻り値の形と同じ
 */
export type ApiResponse<T> = {
    data: T;
    status: number;
    headers: Headers;
};

/**
 * 状態の番号が 200 から 299 のほかだったとき、または答えが返らなかったときに投げる誤り
 */
export class ApiError extends Error {
    /** 状態の番号。答えが返らないときは 0 */
    readonly status: number;
    /** 答えの本文。JSON として読めれば JSON の値。共通のエラーの扱いが、JSON の Blob を読んだ値に置き換える */
    data: unknown;
    readonly headers: Headers;

    constructor(status: number, data: unknown, headers: Headers) {
        super(status === 0 ? "Network Error" : `Request failed with status code ${status}`);
        this.name = "ApiError";
        this.status = status;
        this.data = data;
        this.headers = headers;
    }
}

/**
 * 誤りが ApiError かを見分ける
 */
export const isApiError = (error: unknown): error is ApiError => error instanceof ApiError;

/**
 * 誤りが、呼び出した側の取り消しで fetch が投げた AbortError かを見分ける
 */
export const isAbortError = (error: unknown): boolean =>
    typeof error === "object" && error !== null && "name" in error && error.name === "AbortError";

/**
 * トークンを取り直す要求のパス
 */
const REFRESH_PATH = "/api/auth/token/refresh";

/**
 * 要求の種類。CSRF の対策のヘッダを付けるかどうかが種類ごとに違う。トークンを取り直す要求は public として送る
 */
type RequestKind = "protected" | "public";

/**
 * 環境の値 VITE_API_URL の末尾の / を除いたものに、パスの先頭の /api を除いたものをつなぐ
 */
const buildUrl = (path: string) => {
    const base = String(import.meta.env.VITE_API_URL ?? "").replace(/\/+$/, "");
    return `${base}${path.replace(/^\/api(?=\/|\?|$)/, "")}`;
};

/**
 * 宛先が画面と同じ宛先かを見分ける
 */
const isSameOrigin = (url: string) => new URL(url, location.href).origin === location.origin;

/**
 * 要求のヘッダを作る。Accept、Content-Type、CSRF の対策のヘッダを、今まで使っていた axios と同じに付ける
 */
const buildHeaders = (url: string, init: RequestInit, accept: string | undefined, kind: RequestKind) => {
    const headers = new Headers(init.headers);

    if (accept !== undefined) {
        headers.set("Accept", accept);
    } else if (!headers.has("Accept")) {
        headers.set("Accept", DEFAULT_ACCEPT);
    }

    if (init.body instanceof FormData || init.body === undefined || init.body === null) {
        // FormData はブラウザが boundary 付きの multipart/form-data を付ける。本文が無いときは付けない
        headers.delete("Content-Type");
    } else if (typeof init.body === "string" && !headers.has("Content-Type")) {
        headers.set("Content-Type", "application/json");
    }

    const xsrfToken = readXsrfToken();
    if (xsrfToken && (kind === "protected" || isSameOrigin(url))) {
        headers.set(XSRF_HEADER_NAME, xsrfToken);
    }

    return headers;
};

/**
 * 答えの本文を読む。blob のときは Blob で、そのほかは文字列で読み、JSON として読めれば JSON の値にする
 */
const readBody = async (response: Response, responseType: ApiRequestInit["responseType"]): Promise<unknown> => {
    if (responseType === "blob") {
        return response.blob();
    }
    const text = await response.text();
    if (text === "") {
        return text;
    }
    try {
        return JSON.parse(text) as unknown;
    } catch {
        return text;
    }
};

/**
 * ログインが終わった回数。要求を始めたときから増えていれば、その要求は前のログインのものである
 */
let endedSessions = 0;

/**
 * 動いているトークンの取り直し。動いていないときは null。取り直しが終わるか、ログインが終わったら消す
 */
let refreshing: Promise<void> | null = null;

onUserSessionEnd(() => {
    endedSessions += 1;
    refreshing = null;
});

/**
 * 今のログインを覚え、そのログインが終わったあとに呼ぶと取り消しとして失敗する関数を返す
 */
const watchSession = () => {
    const startedAt = endedSessions;
    return () => {
        if (endedSessions !== startedAt) {
            throw new DOMException("ログインが終わったため、要求を取り消した", "AbortError");
        }
    };
};

/**
 * 要求を1回送り、成功なら答えを返し、失敗なら ApiError を投げる。待つ時間の上限は設けず、送り直さない。
 * ログインが終わったあとに届いた答えと失敗は捨て、取り消しとして失敗する
 */
const send = async <T>(
    path: string,
    options: ApiRequestInit,
    kind: RequestKind,
    assertSameSession = watchSession(),
): Promise<T> => {
    const { accept, responseType, skipAuthRefresh: _skipAuthRefresh, ...init } = options;
    const url = buildUrl(path);
    const headers = buildHeaders(url, init, accept, kind);

    let response: Response;
    let data: unknown;
    try {
        response = await fetch(url, { ...init, headers, credentials: "include" });
        data = await readBody(response, responseType);
    } catch (error) {
        assertSameSession();
        // 本文を読む途中で切れたときも、答えが返らないときと同じに扱う
        if (isAbortError(error)) {
            throw error;
        }
        throw new ApiError(0, undefined, new Headers());
    }

    assertSameSession();
    if (response.status < 200 || response.status > 299) {
        throw new ApiError(response.status, data, response.headers);
    }
    const result: ApiResponse<unknown> = { data, status: response.status, headers: response.headers };
    return result as T;
};

/**
 * 失敗した要求に共通のエラーの扱いを当ててから、誤りを投げ直す
 */
const rethrowWithHandling = async (error: unknown): Promise<never> => {
    await handleApiError(error);
    throw error;
};

/**
 * トークンを取り直す。取り直しが動いていれば、同じ取り直しを待つ。
 * 取り直せなければ、共通のエラーの扱いのあとに、知らせを残し、ログアウトの状態にし、ログインの画面に移り、取り消しとして失敗する
 */
const refreshToken = (): Promise<void> => {
    if (refreshing) return refreshing;
    const current = (async () => {
        try {
            await send(REFRESH_PATH, { method: "POST", body: JSON.stringify(null) }, "public");
        } catch (error) {
            // 取り直している間にログインが終わったときは、知らせも画面の移動も出さない
            if (isAbortError(error)) {
                throw error;
            }
            await handleApiError(error);
            sessionStorage.setItem("global-toast", JSON.stringify({ m: toastMessage.unauthorized, t: "error" }));
            useUserAuthStore.getState().setLogout();
            window.location.replace(paths.login);
            throw new DOMException("トークンを取り直せなかったため、要求を取り消した", "AbortError");
        }
    })().finally(() => {
        // ログインが終わったあとに始まった、次のログインの取り直しは消さない
        if (refreshing === current) refreshing = null;
    });
    refreshing = current;
    return current;
};

/**
 * ログインが要る要求を送る。T は orval が作る関数の戻り値の型(ApiResponse の形)である。
 * 取り直しが動いていれば待ってから送り、401 ならトークンを1回だけ取り直して1回だけ送り直す
 */
export const protectedFetch = async <T = ApiResponse<unknown>>(url: string, options: ApiRequestInit): Promise<T> => {
    const assertSameSession = watchSession();
    if (refreshing) {
        await refreshing;
    }
    try {
        return await send<T>(url, options, "protected", assertSameSession);
    } catch (error) {
        if (!isApiError(error) || error.status !== 401 || options.skipAuthRefresh) {
            return rethrowWithHandling(error);
        }
    }
    await refreshToken();
    return send<T>(url, options, "protected", assertSameSession).catch(rethrowWithHandling);
};

/**
 * ログインが要らない要求を送る。T は orval が作る関数の戻り値の型(ApiResponse の形)である。401 でもトークンを取り直さない
 */
export const publicFetch = <T = ApiResponse<unknown>>(url: string, options: ApiRequestInit): Promise<T> =>
    send<T>(url, options, "public").catch(rethrowWithHandling);
