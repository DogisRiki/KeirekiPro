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

export const XSRF_TOKEN = "regression-xsrf-token";

export const GOOGLE_TAG_ORIGIN = "https://www.googletagmanager.com";

export type ApiReply = {
    status: number;
    /** JSON の本文。指定したときは Content-Type を application/json にする */
    json?: unknown;
    /** JSON でない本文 */
    body?: string | Buffer;
    contentType?: string;
    headers?: Record<string, string>;
};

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

/** 決めた答え。同じ要求の何回目かで答えを変えるときは関数にする */
type Handler = ApiReply | ((call: ApiCall) => ApiReply);

/**
 * - 読んでいないお知らせの数のリクエストは、ログインした画面のヘッダーが送る
 * - ログインしていない人に出すお知らせの要求は、ランディングページとログインの画面が送る
 */
const defaultHandlers: Record<string, Handler> = {
    "GET /api/notices/unread-count": { status: 200, json: { count: 0 } },
    "GET /api/public/notices": { status: 200, json: [] },
};

/**
 * 「メソッド パス」ごとの答えの表から、決めた答えを作る
 * 表にも既定の答えにも無い要求には答えを決めない。その要求を送るとテストが失敗する
 */
export const respond =
    (handlers: Record<string, Handler>): ApiFixture =>
    (call) => {
        const key = `${call.method} ${call.path}`;
        const handler = handlers[key] ?? defaultHandlers[key];
        return typeof handler === "function" ? handler(call) : handler;
    };

/** 呼ばれるたびに、並べた答えを順に返す。並べた数より多く呼ばれたときは、最後の答えを返し続ける */
export const inOrder = (...replies: ApiReply[]): ((call: ApiCall) => ApiReply) => {
    let count = 0;
    return () => replies[Math.min(count++, replies.length - 1)];
};

export const ok: ApiReply = { status: 200, body: "" };

export const noContent: ApiReply = { status: 204, body: "" };

export const unauthorized: ApiReply = { status: 401, json: { message: "Unauthorized" } };

export const unauthenticated: ApiFixture = respond({ "GET /api/users/me": unauthorized });

export const emailPasswordUser = {
    id: "11111111-1111-1111-1111-111111111111",
    email: "user@example.com",
    username: "テスト利用者",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

export const providerOnlyUser = {
    ...emailPasswordUser,
    email: null,
    hasPassword: false,
    authProviders: ["google"],
    emailVerified: false,
};

export const userReply = (user: object = emailPasswordUser): ApiReply => ({ status: 200, json: user });

export const RESUME_ID = "22222222-2222-2222-2222-222222222222";

export const RESUME_NAME = "比べるテストの経歴書";

export const resumeListReply: ApiReply = {
    status: 200,
    json: {
        resumes: [
            {
                id: RESUME_ID,
                resumeName: RESUME_NAME,
                createdAt: "2026-01-01T09:00:00",
                updatedAt: "2026-01-02T09:00:00",
                missingExportItemCount: 0,
            },
        ],
    },
};

export const emptyResumeListReply: ApiReply = { status: 200, json: { resumes: [] } };

export const COMPANY_NAME = "比べるテストの会社";

/** backend は、「会社員」の職歴の就業形態をバックアップのファイルに書かない */
export const resumeBackup = {
    id: RESUME_ID,
    resumeName: RESUME_NAME,
    date: "2026-01-01",
    lastName: "山田",
    firstName: "太郎",
    summary: "Webアプリケーションの開発に従事しています。",
    createdAt: "2026-01-01T09:00:00",
    updatedAt: "2026-01-02T09:00:00",
    careers: [
        {
            id: "33333333-3333-3333-3333-333333333333",
            companyName: COMPANY_NAME,
            startDate: "2020-01",
            endDate: null,
            active: true,
        },
    ],
    projects: [],
    certifications: [],
    portfolios: [],
    snsPlatforms: [],
    selfPromotions: [],
};

export const resumeDetail = {
    ...resumeBackup,
    careers: resumeBackup.careers.map((career) => ({ ...career, contractType: "employee" })),
};

export const resumeReply = (resume: object = resumeDetail): ApiReply => ({ status: 200, json: resume });

export const pdfSettings = {
    layout: "standard",
    companyPageBreak: true,
    fontFamily: "NotoSansJP",
    fontSizes: { title: 16, date: 10, fullName: 10, sectionHeading: 11.5 },
    tableHeaderColor: { hex: "d9d9d9" },
};

/**
 * 名前を渡したときは、backend と同じく、ヘッダ Content-Disposition に UTF-8 の名前を付ける
 */
export const fileReply = (contentType: string, body: string, fileName?: string): ApiReply => ({
    status: 200,
    contentType,
    body,
    headers:
        fileName === undefined
            ? undefined
            : { "content-disposition": `attachment; filename*=UTF-8''${encodeURIComponent(fileName)}` },
});
