import { toAnalyticsLocation, toAnalyticsPath } from "@/utils";

type GtagWindow = Window & { dataLayer?: unknown[] };

const GTAG_SCRIPT_URL = "https://www.googletagmanager.com/gtag/js";

let initialized = false;

/**
 * 引数の並びを、関数の引数の一覧(arguments)と同じ形の物にする。
 * gtag.js は、関数の引数の一覧の形で積んだものだけを命令として読み、ただの配列は読み捨てる。
 * gtag.js は、Object.prototype.toString で "[object Arguments]" になるかで見分けるので、その名前を持たせる
 * (lint が arguments の使用を拒むため、Google の例の書き方は使わない)
 */
const toArgumentsLike = (args: unknown[]): ArrayLike<unknown> =>
    Object.defineProperties(
        { ...args },
        {
            length: { value: args.length },
            [Symbol.toStringTag]: { value: "Arguments" },
        },
    ) as ArrayLike<unknown>;

const gtag = (...args: unknown[]) => {
    const w = window as GtagWindow;
    w.dataLayer = w.dataLayer ?? [];
    w.dataLayer.push(toArgumentsLike(args));
};

/**
 * 画面の表示は trackPageView で送るので、初期化のときには送らない
 */
export const initAnalytics = (measurementId: string) => {
    if (!measurementId || initialized) return;
    initialized = true;

    const script = document.createElement("script");
    script.async = true;
    script.src = `${GTAG_SCRIPT_URL}?id=${encodeURIComponent(measurementId)}`;
    document.body.appendChild(script);

    gtag("js", new Date());
    gtag("config", measurementId, {
        send_page_view: false,
        page_location: toAnalyticsLocation(window.location.origin, window.location.pathname),
    });
};

/**
 * 送るのはページのパスだけで、問い合わせの文字列と # のあとは送らない
 */
export const trackPageView = (pathname: string) => {
    const pagePath = toAnalyticsPath(pathname);
    const pageLocation = toAnalyticsLocation(window.location.origin, pathname);
    gtag("set", { page_location: pageLocation });
    gtag("event", "page_view", { page_path: pagePath, page_location: pageLocation });
};
