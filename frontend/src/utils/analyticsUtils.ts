import { matchPath } from "react-router";

import { paths } from "@/config/paths";

const TOKEN_PATHS = [paths.password.reset, paths.passkey.reset];

/** トークンをアクセス解析に送らないため、固定の文字列に置き換える */
export const toAnalyticsPath = (pathname: string): string =>
    TOKEN_PATHS.find((path) => matchPath(path, pathname)) ?? pathname;

/**
 * アクセス解析に送るページのURLを作る(クエリ文字列とハッシュを含まない)
 */
export const toAnalyticsLocation = (origin: string, pathname: string): string => origin + toAnalyticsPath(pathname);
