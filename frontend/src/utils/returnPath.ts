import { paths } from "@/config/paths";

// 外の画面へ移ると画面の状態は消えるので、行き先は、タブを閉じるまで残る sessionStorage に置く
const LOGIN_RETURN_KEY = "login-return-path";
const REAUTHENTICATION_KEY = "reauthentication-path";

const take = (key: string): string | null => {
    const value = sessionStorage.getItem(key);
    sessionStorage.removeItem(key);
    return value;
};

/** ログインしていない利用者が開いた URL がユーザー設定なら、ログインのあとに出す種類を残す */
export const saveLoginReturnPath = (url: string): void => {
    const { pathname, searchParams } = new URL(url, window.location.origin);
    if (pathname !== paths.user) return;
    // URL のほかの項目は、ログインの前の操作の結果なので引き継がない
    const tab = searchParams.get("tab");
    const query = tab === null ? "" : `?${new URLSearchParams({ tab }).toString()}`;
    sessionStorage.setItem(LOGIN_RETURN_KEY, `${paths.user}${query}`);
};

export const takeLoginReturnPath = (): string | null => take(LOGIN_RETURN_KEY);

/**
 * Google か GitHub へ本人確認に移る前に、戻る種類を残す。
 * backend は、本人確認の記録が期限で消えると、何のための確認だったかが分からず、ログインの画面に戻すためである
 */
export const saveReauthenticationTab = (tab: string | null): void => {
    const query = new URLSearchParams(tab === null ? {} : { tab });
    query.set("reauthentication", "failed");
    sessionStorage.setItem(REAUTHENTICATION_KEY, `${paths.user}?${query.toString()}`);
};

export const takeReauthenticationPath = (): string | null => take(REAUTHENTICATION_KEY);
