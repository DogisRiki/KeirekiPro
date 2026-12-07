import { useEffect } from "react";
import { useLocation } from "react-router";

import { env } from "@/config/env";
import { trackPageView } from "@/lib/analytics";

/**
 * Google Analyticsによるページ遷移を追跡するカスタムフック
 * 送るのはページのパスだけで、クエリ文字列とハッシュは送らない
 */
export const useGoogleAnalytics = () => {
    const { pathname } = useLocation();

    useEffect(() => {
        if (!env.GA_MEASUREMENT_ID) return;
        trackPageView(pathname);
    }, [pathname]);
};

export const GoogleAnalytics = () => {
    useGoogleAnalytics();
    return null;
};
