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
 * ユーザー認証ストア。ブラウザの localStorage に `auth-storage` の名前で保存する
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
);
