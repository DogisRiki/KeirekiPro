import { paths } from "@/config/paths";
import { createStore, persist } from "@/lib/store";
import type { User, UserPatch } from "@/types";

interface UserAuthState {
    user: User | null;
    isAuthenticated: boolean;
    setLogin: (user: User) => void;
    setLogout: () => void;
    setRefresh: () => void;
    updateUserInfo: (patch: UserPatch) => void;
}

/**
 * ユーザー認証ストア。ブラウザの localStorage に `auth-storage` の名前で保存する。
 * ほかのタブがログアウトするか、別の利用者でログインしたときは、このタブもログアウトの状態にしてログインの画面に移る
 */
export const useUserAuthStore = persist(
    "auth-storage",
    createStore<UserAuthState>((set) => ({
        user: null,
        isAuthenticated: false,
        setLogin: (user) => set({ user, isAuthenticated: true }),
        setLogout: () => set({ user: null, isAuthenticated: false }),
        setRefresh: () => set({ isAuthenticated: true }),
        updateUserInfo: (patch) =>
            set((state) => ({
                user: state.user ? { ...state.user, ...patch } : null,
            })),
    })),
    (state) => ({ user: state.user, isAuthenticated: state.isAuthenticated }),
    (saved, state, applyWithoutSaving) => {
        if (!state.isAuthenticated) return;
        const savedUser = saved?.isAuthenticated === true ? (saved.user as User | null) : null;
        if (savedUser && savedUser.id === state.user?.id) return;
        applyWithoutSaving({ user: null, isAuthenticated: false });
        window.location.replace(paths.login);
    },
);

/**
 * ログインが終わったとき(ログアウト、退会、期限切れなど)と、利用者が別の利用者に替わったときに、関数を動かす。
 * 利用者のデータを持つところは、ここに渡す関数で自分のデータを消す
 * @param handler 動かす関数
 * @returns 動かすのをやめる関数
 */
export const onUserSessionEnd = (handler: () => void) =>
    useUserAuthStore.subscribe((state, previous) => {
        if (!previous.isAuthenticated) return;
        if (!state.isAuthenticated || state.user?.id !== previous.user?.id) handler();
    });
