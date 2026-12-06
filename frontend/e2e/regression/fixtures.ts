import type { Request } from "@playwright/test";

/**
 * 比べる E2E のテストが使う宛先と、backend の代わりに返す決めた答え
 *
 * 画面は、本番と同じ宛先で開き、画面と API を同じ宛先に置く。
 * CSRF の対策のヘッダの付き方を本番と同じにするためである。
 */

/** 画面を開く宛先。本番と同じ宛先にする */
export const APP_ORIGIN = "https://app.keirekipro.click";

/** 組み立てたあとの画面を配る、手元の vite preview の宛先(playwright.config.ts の webServer が動かす) */
export const PREVIEW_ORIGIN = "http://localhost:4173";

/** Cookie `XSRF-TOKEN` に入れておく決めた値 */
export const XSRF_TOKEN = "regression-xsrf-token";

/** Google の測定の仕組みを読み込む宛先 */
export const GOOGLE_TAG_ORIGIN = "https://www.googletagmanager.com";

/** backend の代わりに返す答え */
export type ApiReply = {
    status: number;
    /** JSON の本文。指定したときは Content-Type を application/json にする */
    json?: unknown;
    /** JSON でない本文 */
    body?: string | Buffer;
    contentType?: string;
    headers?: Record<string, string>;
};

/** 画面が送った `/api/` で始まる要求 */
export type ApiCall = {
    method: string;
    /** `/api/` から始まるパス */
    path: string;
    /** 問い合わせの文字列。先頭の `?` を除く。無いときは空 */
    query: string;
    request: Request;
};

/** 操作ごとの決めた答え。答えを決めていない要求には undefined を返す */
export type ApiFixture = (call: ApiCall) => ApiReply | undefined;

/** ログインしていないことを示す 401 の答え */
const unauthorizedReply: ApiReply = { status: 401, json: { message: "Unauthorized" } };

/** ログインしていない利用者として、ログインの確認の要求(GET /api/users/me)に 401 を返す */
export const unauthenticated: ApiFixture = ({ method, path }) =>
    method === "GET" && path === "/api/users/me" ? unauthorizedReply : undefined;
