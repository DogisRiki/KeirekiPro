import {
    expect,
    test,
    type APIRequestContext,
    type BrowserContext,
    type Page,
    type Request,
    type Route,
} from "@playwright/test";
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { APP_ORIGIN, GOOGLE_TAG_ORIGIN, PREVIEW_ORIGIN, XSRF_TOKEN, type ApiFixture } from "./fixtures";
import { operations } from "./operations";

/**
 * 比べる E2E のテスト
 *
 * 入れ替えの前とあとで、画面が backend に送る要求と Google Analytics に送る情報を操作ごとに記録し、
 * 入れ替えの前の記録 baseline/requests.json と同じかを確かめる。
 * 記録の形は、design.md の「比べる E2E のテストの記録」のとおりである。
 */

type MultipartPart = { name: string; fileName: string | null; type: string | null; value: string };

type RecordedBody =
    | { kind: "none" }
    | { kind: "json"; value: unknown }
    | { kind: "text"; value: string }
    | { kind: "multipart"; parts: MultipartPart[] };

type RecordedRequest = {
    method: string;
    path: string;
    query: string;
    contentType: string | null;
    cookie: string | null;
    xsrfToken: string | null;
    accept: string | null;
    body: RecordedBody;
};

type RecordedOperation = {
    requests: RecordedRequest[];
    analytics: unknown[][];
};

type Baseline = Record<string, RecordedOperation>;

const BASELINE_PATH = fileURLToPath(new URL("./baseline/requests.json", import.meta.url));

/** 基準のファイルを読む。無いときは null を返す */
const loadBaseline = (): Baseline | null =>
    existsSync(BASELINE_PATH) ? (JSON.parse(readFileSync(BASELINE_PATH, "utf8")) as Baseline) : null;

const sha256 = (content: Buffer): string => createHash("sha256").update(content).digest("hex");

/** 中身が空のファイルの SHA-256。ファイルの中身を記録できなかったことを見分けるために使う */
const EMPTY_SHA256 = sha256(Buffer.alloc(0));

/** 画面が Google Analytics に送る情報を、Node.js の側に渡すときに使う名前 */
const ANALYTICS_BINDING = "__regressionRecordAnalytics";

/** 画面から Node.js の側に渡した情報が、すべて届くまで待つ関数の名前 */
const ANALYTICS_FLUSH = "__regressionFlushAnalytics";

/**
 * 画面の中で、ほかのコードより先に動かし、window.dataLayer に入った値を Node.js の側に渡す
 * 画面の移動と読み直しで window.dataLayer が作り直されても記録が続くように、代入されるたびに包む
 * Playwright が関数の本文だけを画面に送るので、外の変数を使わない
 */
const recordAnalyticsInPage = ({ binding, flush }: { binding: string; flush: string }): void => {
    const target = window as unknown as Record<string, unknown>;
    const pending: Promise<unknown>[] = [];
    const send = (entry: unknown): void => {
        // gtag は呼び出しの引数(arguments)を入れる。日時の値は毎回変わるので除く
        const args =
            typeof entry === "object" && entry !== null && "length" in entry
                ? Array.from(entry as ArrayLike<unknown>).filter((value) => !(value instanceof Date))
                : [entry];
        const record = target[binding] as (args: unknown) => Promise<unknown>;
        pending.push(record(JSON.parse(JSON.stringify(args)) as unknown));
    };
    const wrapped = new WeakSet<object>();
    const wrap = (layer: unknown): unknown => {
        if (!Array.isArray(layer) || wrapped.has(layer)) return layer;
        wrapped.add(layer);
        // 代入より前に入っていた値も記録する
        layer.forEach(send);
        const push = Array.prototype.push;
        Object.defineProperty(layer, "push", {
            configurable: true,
            writable: true,
            value: function (this: unknown[], ...items: unknown[]) {
                items.forEach(send);
                return push.apply(this, items);
            },
        });
        return layer;
    };
    let current: unknown;
    Object.defineProperty(window, "dataLayer", {
        configurable: true,
        get: () => current,
        set: (value: unknown) => {
            current = wrap(value);
        },
    });
    target[flush] = () => Promise.all(pending);
};

/** ヘッダ Content-Type から multipart の境界の文字列を取り出す */
const boundaryOf = (contentType: string): string | null => {
    const match = /boundary=(?:"([^"]+)"|([^;]+))/i.exec(contentType);
    return match ? (match[1] ?? match[2]).trim() : null;
};

/**
 * multipart の本文を部分ごとに分ける
 * ファイルの部分は中身を SHA-256 の値にし、境界の文字列は記録しない
 */
const parseMultipart = (buffer: Buffer, boundary: string): MultipartPart[] => {
    const delimiter = Buffer.from(`--${boundary}`);
    const parts: MultipartPart[] = [];
    let start = buffer.indexOf(delimiter);
    while (start !== -1) {
        const next = buffer.indexOf(delimiter, start + delimiter.length);
        if (next === -1) break;
        // 境界の直後の改行と、次の境界の直前の改行を除く
        const segment = buffer.subarray(start + delimiter.length + 2, next - 2);
        const headerEnd = segment.indexOf("\r\n\r\n");
        // ヘッダと値の区切りが無い部分を、取り違えたまま記録しない
        if (headerEnd === -1) throw new Error("multipart の部分に、ヘッダと値を分ける空行が無い");
        const headerText = segment.subarray(0, headerEnd).toString("utf8");
        const content = segment.subarray(headerEnd + 4);
        const disposition = /^content-disposition:(.*)$/im.exec(headerText)?.[1] ?? "";
        const name = /;\s*name="([^"]*)"/i.exec(disposition)?.[1] ?? "";
        const fileName = /;\s*filename="([^"]*)"/i.exec(disposition)?.[1] ?? null;
        const type = /^content-type:\s*(.*)$/im.exec(headerText)?.[1]?.trim() ?? null;
        parts.push({ name, fileName, type, value: fileName === null ? content.toString("utf8") : sha256(content) });
        start = next;
    }
    return parts;
};

/** 要求の本文を、本文の種類ごとの形で記録する */
const recordBody = (request: Request, contentType: string | null): RecordedBody => {
    const buffer = request.postDataBuffer();
    if (!buffer || buffer.length === 0) return { kind: "none" };
    if (contentType?.toLowerCase().startsWith("multipart/")) {
        const boundary = boundaryOf(contentType);
        if (boundary) return { kind: "multipart", parts: parseMultipart(buffer, boundary) };
    }
    const text = buffer.toString("utf8");
    if (contentType?.toLowerCase().includes("application/json")) {
        try {
            return { kind: "json", value: JSON.parse(text) as unknown };
        } catch {
            return { kind: "text", value: text };
        }
    }
    return { kind: "text", value: text };
};

/** ブラウザが送り出した形のまま、要求を1つ記録する */
const recordRequest = async (request: Request): Promise<RecordedRequest> => {
    const headers = await request.allHeaders();
    const url = new URL(request.url());
    const rawContentType = headers["content-type"] ?? null;
    // multipart の境界の文字列は送るたびに変わるので、ヘッダ Content-Type から除く
    const contentType =
        rawContentType && boundaryOf(rawContentType) !== null
            ? rawContentType.replace(/;\s*boundary=(?:"[^"]+"|[^;]+)/i, "")
            : rawContentType;
    return {
        method: request.method(),
        path: url.pathname,
        query: url.search.replace(/^\?/, ""),
        contentType,
        cookie: headers["cookie"] ?? null,
        xsrfToken: headers["x-xsrf-token"] ?? null,
        accept: headers["accept"] ?? null,
        body: recordBody(request, rawContentType),
    };
};

/** 組み立てたあとの画面を配る手元の vite preview から、同じパスの答えを取って返す */
const fulfillFromPreview = async (route: Route, request: APIRequestContext): Promise<void> => {
    const url = new URL(route.request().url());
    const response = await request.get(`${PREVIEW_ORIGIN}${url.pathname}${url.search}`, {
        headers: { accept: (await route.request().allHeaders())["accept"] ?? "*/*" },
    });
    const headers = { ...response.headers() };
    // APIResponse の本文は展開済みなので、圧縮と長さのヘッダを渡さない
    delete headers["content-encoding"];
    delete headers["content-length"];
    delete headers["transfer-encoding"];
    await route.fulfill({ status: response.status(), headers, body: await response.body() });
};

type Recorder = {
    /** 操作が終わったあとに、記録した要求と Google Analytics の情報を返す */
    finish: (page: Page) => Promise<RecordedOperation>;
    /** 決めた答えの無い `/api/` の要求 */
    unhandledApiCalls: string[];
    /** 画面の宛先と Google の測定の仕組みのほかへの要求 */
    unexpectedRequests: string[];
};

/**
 * ブラウザの要求を横取りして記録を始める
 * - Cookie `XSRF-TOKEN` を決めた値で入れておく
 * - 画面の宛先の `/api/` で始まる要求は記録し、決めた答えを返す
 * - 画面の宛先のほかの要求には、手元の vite preview の答えを返す
 * - Google の測定の仕組みの読み込みには空の答えを返す
 * - 画面の移動と読み直しをまたいで、window.dataLayer に入った値を順に記録する
 */
const startRecording = async (
    context: BrowserContext,
    request: APIRequestContext,
    fixture: ApiFixture,
): Promise<Recorder> => {
    await context.addCookies([{ name: "XSRF-TOKEN", value: XSRF_TOKEN, url: APP_ORIGIN }]);

    // 要求の順番を守るため、記録の場所を先に取ってから中身を埋める
    const records: (RecordedRequest | null)[] = [];
    const pending: Promise<void>[] = [];
    const unhandledApiCalls: string[] = [];
    const unexpectedRequests: string[] = [];
    const analytics: unknown[][] = [];

    await context.exposeFunction(ANALYTICS_BINDING, (args: unknown[]) => {
        analytics.push(args);
    });
    await context.addInitScript(recordAnalyticsInPage, { binding: ANALYTICS_BINDING, flush: ANALYTICS_FLUSH });

    await context.route("**/*", async (route) => {
        const routed = route.request();
        const url = new URL(routed.url());

        if (url.origin === APP_ORIGIN && url.pathname.startsWith("/api/")) {
            const index = records.length;
            records.push(null);
            const recording = recordRequest(routed).then((recorded) => {
                records[index] = recorded;
            });
            pending.push(recording);
            await recording;
            const reply = fixture({
                method: routed.method(),
                path: url.pathname,
                query: url.search.replace(/^\?/, ""),
                request: routed,
            });
            if (!reply) {
                unhandledApiCalls.push(`${routed.method()} ${url.pathname}${url.search}`);
                await route.fulfill({ status: 501, json: { message: "比べる E2E のテストに答えが無い要求" } });
                return;
            }
            await route.fulfill({
                status: reply.status,
                headers: reply.headers,
                contentType: reply.contentType,
                ...(reply.json === undefined ? { body: reply.body } : { json: reply.json }),
            });
            return;
        }

        if (url.origin === APP_ORIGIN) {
            await fulfillFromPreview(route, request);
            return;
        }

        if (url.origin === GOOGLE_TAG_ORIGIN) {
            await route.fulfill({ status: 200, contentType: "application/javascript", body: "" });
            return;
        }

        unexpectedRequests.push(routed.url());
        await route.abort();
    });

    const finish = async (page: Page): Promise<RecordedOperation> => {
        await Promise.all(pending);
        // 今の画面から Node.js の側に渡した情報が、すべて届くまで待つ
        await page.evaluate(async (flush) => {
            const wait = (window as unknown as Record<string, unknown>)[flush] as (() => Promise<unknown>) | undefined;
            await wait?.();
        }, ANALYTICS_FLUSH);
        // 基準のファイルと同じく JSON にしたときの値で比べる
        return JSON.parse(
            JSON.stringify({ requests: records.filter((r): r is RecordedRequest => r !== null), analytics }),
        ) as RecordedOperation;
    };

    return { finish, unhandledApiCalls, unexpectedRequests };
};

test.describe("比べる E2E のテスト", () => {
    for (const operation of operations) {
        test(operation.name, async ({ page, context, request }, testInfo) => {
            const recorder = await startRecording(context, request, operation.fixture());

            await operation.run(page);
            // 操作のあとに遅れて送る要求も記録に入れるため、通信が止まるまで待つ
            await page.waitForLoadState("networkidle");
            const recorded = await recorder.finish(page);

            // 基準のファイルが無いときに CI の成果物から基準を作れるように、記録をいつも報告に添える
            await testInfo.attach(`requests-${operation.name}.json`, {
                body: JSON.stringify({ [operation.name]: recorded }, null, 4),
                contentType: "application/json",
            });

            expect(recorder.unexpectedRequests, "画面の宛先と Google の測定の仕組みのほかに要求を送った").toEqual([]);
            expect(recorder.unhandledApiCalls, "fixtures.ts に答えを決めていない要求を送った").toEqual([]);
            // Cookie を記録できなかったときに、基準と記録の null 同士の比べで通らないようにする
            expect(
                recorded.requests
                    .filter((r) => !(r.cookie ?? "").split("; ").includes(`XSRF-TOKEN=${XSRF_TOKEN}`))
                    .map((r) => `${r.method} ${r.path}`),
                "ブラウザが送った Cookie に XSRF-TOKEN が無い要求がある",
            ).toEqual([]);
            // ファイルの中身を記録できなかったときに、基準と記録の空の中身同士の比べで通らないようにする
            expect(
                recorded.requests.flatMap((r) =>
                    r.body.kind === "multipart"
                        ? r.body.parts
                              .filter((part) => part.fileName !== null && part.value === EMPTY_SHA256)
                              .map((part) => `${r.method} ${r.path} ${part.name}`)
                        : [],
                ),
                "multipart の本文に、中身が空のファイルの部分がある",
            ).toEqual([]);

            const expected = loadBaseline()?.[operation.name];
            expect(
                expected,
                `基準のファイル baseline/requests.json に「${operation.name}」の記録が無い。報告に添えた記録から基準を作る`,
            ).toBeDefined();
            expect(recorded).toEqual(expected);
        });
    }
});
