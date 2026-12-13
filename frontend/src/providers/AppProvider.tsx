import { CssBaseline, ThemeProvider } from "@mui/material";
import { LocalizationProvider } from "@mui/x-date-pickers";
import { AdapterDayjs } from "@mui/x-date-pickers/AdapterDayjs";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { ReactQueryDevtools } from "@tanstack/react-query-devtools";
import dayjs from "dayjs";
import { useEffect, useState, type ReactNode } from "react";

import { ErrorBanner, ErrorBoundary } from "@/components/errors";
import { env } from "@/config/env";
import { darkTheme, lightTheme } from "@/config/theme";
import { queryConfig } from "@/lib";
import { initAnalytics } from "@/lib/analytics";
import "dayjs/locale/ja";

import { NotificationProvider } from "@/providers/NotificationProvider";
import { onUserSessionEnd, useThemeStore, useUserAuthStore } from "@/stores";

/**
 * ロケールを日本に変更
 */
dayjs.locale("ja");

/**
 * Google Analytics初期化
 * ページの表示は useGoogleAnalytics が送るので、初期化のときには送らない
 */
if (env.GA_MEASUREMENT_ID) {
    initAnalytics(env.GA_MEASUREMENT_ID);
}

/**
 * アプリケーション全体のProvider
 */
export const AppProvider = ({ children }: { children: ReactNode }) => {
    const [queryClient] = useState(() => new QueryClient({ defaultOptions: queryConfig }));
    const mode = useThemeStore((state) => state.mode);
    const isAuthenticated = useUserAuthStore((state) => state.isAuthenticated);
    const theme = isAuthenticated ? (mode === "light" ? lightTheme : darkTheme) : lightTheme;

    // ログインが終わったら、API から取得したデータと送ったデータをメモリから消す
    useEffect(() => onUserSessionEnd(() => queryClient.clear()), [queryClient]);

    return (
        <ThemeProvider theme={theme}>
            <CssBaseline />
            <LocalizationProvider dateAdapter={AdapterDayjs} adapterLocale="ja">
                <ErrorBoundary>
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
