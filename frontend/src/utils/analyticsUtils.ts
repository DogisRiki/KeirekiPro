import { matchPath } from "react-router";

import { paths } from "@/config/paths";

/**
 * パスワード再設定ページのパスに含まれるトークンは、固定の文字列に置き換える
 */
export const toAnalyticsPath = (pathname: string): string => {
    if (matchPath(paths.password.reset, pathname)) {
        return paths.password.reset;
    }
    return pathname;
};

/**
 * アクセス解析に送るページのURLを作る(クエリ文字列とハッシュを含まない)
 */
export const toAnalyticsLocation = (origin: string, pathname: string): string => origin + toAnalyticsPath(pathname);
