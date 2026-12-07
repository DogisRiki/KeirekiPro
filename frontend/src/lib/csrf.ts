/**
 * CSRF の対策のトークンを置く Cookie の名前
 */
const XSRF_COOKIE_NAME = "XSRF-TOKEN";

/**
 * CSRF の対策のヘッダの名前
 */
export const XSRF_HEADER_NAME = "X-XSRF-TOKEN";

/**
 * Cookie の XSRF-TOKEN を名前どおりに読み、URL の符号を戻した値を返す。
 * XSRF-TOKEN で始まる別の名前の Cookie は読まない。無いときと値が空のときは undefined を返す
 */
export const readXsrfToken = (): string | undefined => {
    const prefix = `${XSRF_COOKIE_NAME}=`;
    const entry = document.cookie
        .split(";")
        .map((part) => part.trim())
        .find((part) => part.startsWith(prefix));
    const value = entry?.slice(prefix.length);
    return value ? decodeURIComponent(value) : undefined;
};
