import { vi } from "vitest";

import type * as Analytics from "@/lib/analytics";

const MEASUREMENT_ID = "G-TEST123";
const SCRIPT_SRC = `https://www.googletagmanager.com/gtag/js?id=${MEASUREMENT_ID}`;
const origin = window.location.origin;

type GtagWindow = Window & { dataLayer?: ArrayLike<unknown>[] };

/** window.dataLayer に積まれた呼び出しを、引数の配列の並びで読む */
const dataLayer = () => (window as GtagWindow).dataLayer?.map((entry) => Array.from(entry));

/** 足された Google の測定の仕組みの script */
const gtagScripts = () =>
    Array.from(document.querySelectorAll<HTMLScriptElement>("script")).filter((script) =>
        script.src.startsWith("https://www.googletagmanager.com/"),
    );

/** 初期化したかを覚えた状態を捨てるため、テストごとに読み込み直す */
const loadAnalytics = async (): Promise<typeof Analytics> => {
    vi.resetModules();
    return import("@/lib/analytics");
};

describe("analytics", () => {
    afterEach(() => {
        gtagScripts().forEach((script) => script.remove());
        delete (window as GtagWindow).dataLayer;
        window.history.replaceState({}, "", "/");
    });

    describe("initAnalytics", () => {
        it("測定の ID が無ければ何も読み込まない", async () => {
            const { initAnalytics } = await loadAnalytics();

            initAnalytics("");

            expect(gtagScripts()).toEqual([]);
            expect(dataLayer()).toBeUndefined();
        });

        it("script を1つだけ足す", async () => {
            const { initAnalytics } = await loadAnalytics();

            initAnalytics(MEASUREMENT_ID);
            initAnalytics(MEASUREMENT_ID);

            const scripts = gtagScripts();
            expect(scripts).toHaveLength(1);
            expect(scripts[0].src).toBe(SCRIPT_SRC);
            expect(scripts[0].async).toBe(true);
            expect(scripts[0].parentNode).toBe(document.body);
            // 2回目の呼び出しでは、初期化の呼び出しを積み直さない
            expect(dataLayer()).toEqual([
                ["js", expect.any(Date)],
                ["config", MEASUREMENT_ID, { send_page_view: false, page_location: `${origin}/` }],
            ]);
        });

        it("パスワードの再設定の画面で初期化するときは、トークンを置き換えた URL を渡す", async () => {
            const { initAnalytics } = await loadAnalytics();
            window.history.replaceState({}, "", "/password/reset/secret-token?from=mail#top");

            initAnalytics(MEASUREMENT_ID);

            expect(dataLayer()?.[1]).toEqual([
                "config",
                MEASUREMENT_ID,
                { send_page_view: false, page_location: `${origin}/password/reset/:token` },
            ]);
        });
    });

    describe("trackPageView", () => {
        it("set のあとに page_view を送る", async () => {
            const { trackPageView } = await loadAnalytics();

            trackPageView("/resume/list");

            expect(dataLayer()).toEqual([
                ["set", { page_location: `${origin}/resume/list` }],
                ["event", "page_view", { page_path: "/resume/list", page_location: `${origin}/resume/list` }],
            ]);
        });

        it("パスワードの再設定の画面では /password/reset/:token を送る", async () => {
            const { trackPageView } = await loadAnalytics();

            trackPageView("/password/reset/secret-token");

            const location = `${origin}/password/reset/:token`;
            expect(dataLayer()).toEqual([
                ["set", { page_location: location }],
                ["event", "page_view", { page_path: "/password/reset/:token", page_location: location }],
            ]);
            expect(JSON.stringify(dataLayer())).not.toContain("secret-token");
        });
    });

    it("呼び出しを、関数の引数の一覧と同じ形で積む", async () => {
        const { initAnalytics, trackPageView } = await loadAnalytics();

        initAnalytics(MEASUREMENT_ID);
        trackPageView("/login");

        // Google の測定の仕組みは、関数の引数の一覧の形で積んだものだけを命令として読み、ただの配列は読み捨てる
        const entries = (window as GtagWindow).dataLayer ?? [];
        expect(entries).toHaveLength(4);
        entries.forEach((entry) => {
            expect(Object.prototype.toString.call(entry)).toBe("[object Arguments]");
            expect(Array.isArray(entry)).toBe(false);
            // 引数の数は数えられるが、引数の並びとして読まれない
            expect(Object.keys(entry)).toEqual(Array.from(entry, (_, index) => String(index)));
        });
    });
});
