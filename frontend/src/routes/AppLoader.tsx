import type { LoaderFunctionArgs } from "react-router";
import { redirect } from "react-router";

import { paths } from "@/config/paths";
import { getUserInfo } from "@/lib/api/generated";
import { useUserAuthStore } from "@/stores";
import type { User } from "@/types";
import { saveLoginReturnPath, takeLoginReturnPath, takeReauthenticationPath, toUser } from "@/utils";

const fetchCurrentUser = async (): Promise<User | null> => {
    try {
        const { data } = await getUserInfo({
            skipAuthRefresh: true, // 未ログイン時に401となってもrefreshさせない
        });
        return toUser(data);
    } catch {
        return null;
    }
};

type LoaderArgs = Pick<LoaderFunctionArgs, "request">;

const loadLogin = async (): Promise<boolean> => {
    if (useUserAuthStore.getState().isAuthenticated) return true;

    // Cookie にトークンはあるがストアが空の場合のみフェッチ
    const user = await fetchCurrentUser();
    if (!user) return false;
    useUserAuthStore.getState().setLogin(user);
    return true;
};

export const PublicLoader = async ({ request }: LoaderArgs) => {
    const { pathname, searchParams } = new URL(request.url);
    const isAuthenticated = await loadLogin();
    // backend は、Google か GitHub から戻った利用者のログインか本人確認が失敗すると、error を付けてログインの画面に戻す
    const reauthenticationPath =
        pathname === paths.login && searchParams.has("error") ? takeReauthenticationPath() : null;

    if (isAuthenticated) {
        throw redirect(reauthenticationPath ?? paths.resume.list);
    }
    if (reauthenticationPath !== null) saveLoginReturnPath(reauthenticationPath);
    return null;
};

export const ProtectedLoader = async ({ request }: LoaderArgs) => {
    const { pathname } = new URL(request.url);

    if (!(await loadLogin())) {
        saveLoginReturnPath(request.url);
        throw redirect(paths.login);
    }

    // パスキー登録の案内は、ログインの続きの画面なので、行き先を残したままにする
    if (pathname === paths.passkey.invite) return null;

    // どの方法でログインしても、終わると職務経歴書の一覧に移る。ほかの画面に移ったときは、残した行き先をもう使わない
    const loginReturnPath = takeLoginReturnPath();
    takeReauthenticationPath();
    if (pathname === paths.resume.list && loginReturnPath !== null) {
        throw redirect(loginReturnPath);
    }
    return null;
};
