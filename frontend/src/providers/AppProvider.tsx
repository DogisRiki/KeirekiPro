import { CssBaseline, ThemeProvider } from "@mui/material";
import { LocalizationProvider } from "@mui/x-date-pickers";
import { AdapterDayjs } from "@mui/x-date-pickers/AdapterDayjs";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { ReactQueryDevtools } from "@tanstack/react-query-devtools";
import dayjs from "dayjs";
import { useState, type ReactNode } from "react";
import { ErrorBoundary } from "react-error-boundary";
import ReactGA from "react-ga4";

import { ErrorBanner, ErrorFallback } from "@/components/errors";
import { env } from "@/config/env";
import { darkTheme, lightTheme } from "@/config/theme";
import { queryConfig } from "@/lib";
import "dayjs/locale/ja";

import { NotificationProvider } from "@/providers/NotificationProvider";
import { useThemeStore, useUserAuthStore } from "@/stores";
import { toAnalyticsLocation } from "@/utils";

/**
 * ロケールを日本に変更
 */
dayjs.locale("ja");

/**
 * Google Analytics初期化
 * ページの表示は useGoogleAnalytics が送るので、初期化のときには送らない
 */
if (env.GA_MEASUREMENT_ID) {
    ReactGA.initialize(env.GA_MEASUREMENT_ID, {
        gtagOptions: {
            send_page_view: false,
            page_location: toAnalyticsLocation(window.location.origin, window.location.pathname),
        },
    });
}

/**
 * アプリケーション全体のProvider
 */
export const AppProvider = ({ children }: { children: ReactNode }) => {
    const [queryClient] = useState(() => new QueryClient({ defaultOptions: queryConfig }));
    const mode = useThemeStore((state) => state.mode);
    const isAuthenticated = useUserAuthStore((state) => state.isAuthenticated);
    const theme = isAuthenticated ? (mode === "light" ? lightTheme : darkTheme) : lightTheme;

    return (
        <ThemeProvider theme={theme}>
            <CssBaseline />
            <LocalizationProvider dateAdapter={AdapterDayjs} adapterLocale="ja">
                <ErrorBoundary FallbackComponent={ErrorFallback}>
                    <QueryClientProvider client={queryClient}>
                        <NotificationProvider />
                        <ErrorBanner />
                        {children}
                        <ReactQueryDevtools initialIsOpen={false} />
                    </QueryClientProvider>
                </ErrorBoundary>
            </LocalizationProvider>
        </ThemeProvider>
    );
};
