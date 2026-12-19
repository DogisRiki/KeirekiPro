import { renderHook } from "@testing-library/react";

import { useUserAuthStore } from "@/stores";
import type { AuthProvider, User, UserPatch } from "@/types";

/** localStorage の代わりに値を覚えておく場所 */
const saved = new Map<string, string>();

// localStorageのモック(書いた値を覚え、読むときに返す)
const readSaved = (key: string) => saved.get(key) ?? null;
const localStorageMock = {
    getItem: vi.fn(readSaved),
    setItem: vi.fn((key: string, value: string) => {
        saved.set(key, value);
    }),
    removeItem: vi.fn((key: string) => {
        saved.delete(key);
    }),
    clear: vi.fn(() => {
        saved.clear();
    }),
};

/** localStorage を読もうとしたときに投げる例外。null のときは使える */
let localStorageError: Error | null = null;

Object.defineProperty(window, "localStorage", {
    configurable: true,
    get: () => {
        if (localStorageError) throw localStorageError;
        return localStorageMock;
    },
});

/** ブラウザで画面を開き直したときと同じく、状態の置き場を読み込み直す */
const reopenUserAuthStore = async () => {
    vi.resetModules();
    return (await import("@/stores")).useUserAuthStore;
};

describe("useUserAuthStore", () => {
    const mockUser: User = {
        id: "1",
        email: "test-user@example.com",
        username: "test-user",
        profileImage: "https://example.com/avatar.jpg",
        twoFactorAuthEnabled: false,
        hasPassword: true,
        authProviders: ["github"],
        roles: ["USER"],
        emailVerified: true,
        pendingEmail: null,
        adminMailOptIn: true,
    };

    beforeEach(() => {
        // テスト前にストアをリセット
        useUserAuthStore.getState().setLogout();
        // localStorageのモックをリセット
        saved.clear();
        localStorageError = null;
        localStorageMock.getItem.mockImplementation(readSaved);
        vi.clearAllMocks();
    });

    it("初期状態でuserがnull、isAuthenticatedがfalseであること", () => {
        const { user, isAuthenticated } = useUserAuthStore.getState();
        expect(user).toBeNull();
        expect(isAuthenticated).toBe(false);
    });

    it("setLoginでユーザー情報とログイン状態を設定できること", () => {
        // setLoginを実行
        useUserAuthStore.getState().setLogin(mockUser);

        // userとisAuthenticatedが正しく設定されていること
        const { user, isAuthenticated } = useUserAuthStore.getState();
        expect(user).toEqual(mockUser);
        expect(isAuthenticated).toBe(true);
    });

    it("setLogoutでユーザー情報とログイン状態がリセットされること", () => {
        // まずログイン状態にする
        useUserAuthStore.getState().setLogin(mockUser);
        expect(useUserAuthStore.getState().user).toEqual(mockUser);
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);

        // setLogoutを実行
        useUserAuthStore.getState().setLogout();

        // userとisAuthenticatedがリセットされていること
        const { user, isAuthenticated } = useUserAuthStore.getState();
        expect(user).toBeNull();
        expect(isAuthenticated).toBe(false);
    });

    it("setRefreshでisAuthenticatedのみがtrueに設定されること", () => {
        // 初期状態を確認
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
        expect(useUserAuthStore.getState().user).toBeNull();

        // setRefreshを実行
        useUserAuthStore.getState().setRefresh();

        // isAuthenticatedのみがtrueになり、userはnullのまま
        const { user, isAuthenticated } = useUserAuthStore.getState();
        expect(isAuthenticated).toBe(true);
        expect(user).toBeNull();
    });

    it("updateUserInfoでユーザー情報の一部を更新できること", () => {
        // まずユーザーをログイン状態にする
        useUserAuthStore.getState().setLogin(mockUser);

        const patch: UserPatch = {
            username: "updateduser",
            profileImage: "https://example.com/new-avatar.jpg",
            twoFactorAuthEnabled: true,
        };

        // updateUserInfoを実行
        useUserAuthStore.getState().updateUserInfo(patch);

        // ユーザー情報が部分的に更新されていること
        const { user } = useUserAuthStore.getState();
        expect(user).toEqual({
            ...mockUser,
            ...patch,
        });
    });

    it("updateUserInfoでユーザーがnullの場合は何も更新されないこと", () => {
        // ユーザーがnullの状態で実行
        const patch: UserPatch = {
            username: "shouldnotupdate",
        };

        // updateUserInfoを実行
        useUserAuthStore.getState().updateUserInfo(patch);

        // userはnullのまま
        const { user } = useUserAuthStore.getState();
        expect(user).toBeNull();
    });

    it("複数のフィールドを段階的に更新できること", () => {
        // まずユーザーをログイン状態にする
        useUserAuthStore.getState().setLogin(mockUser);

        // 最初の更新
        useUserAuthStore.getState().updateUserInfo({ username: "new-username" });
        expect(useUserAuthStore.getState().user?.username).toBe("new-username");

        // 2回目の更新
        useUserAuthStore.getState().updateUserInfo({ twoFactorAuthEnabled: true });
        expect(useUserAuthStore.getState().user?.twoFactorAuthEnabled).toBe(true);
        expect(useUserAuthStore.getState().user?.username).toBe("new-username"); // 前の更新が保持されている

        // 3回目の更新
        useUserAuthStore.getState().updateUserInfo({ email: "new-email@example.com" });
        const { user } = useUserAuthStore.getState();
        expect(user?.email).toBe("new-email@example.com");
        expect(user?.username).toBe("new-username");
        expect(user?.twoFactorAuthEnabled).toBe(true);
    });

    it("authProvidersの配列も正しく更新できること", () => {
        // まずユーザーをログイン状態にする
        useUserAuthStore.getState().setLogin(mockUser);

        // authProvidersを更新
        const newAuthProviders = ["github", "google"] as AuthProvider[];
        useUserAuthStore.getState().updateUserInfo({ authProviders: newAuthProviders });

        // authProvidersが更新されていること
        const { user } = useUserAuthStore.getState();
        expect(user?.authProviders).toEqual(newAuthProviders);
    });

    describe("ブラウザへの保存", () => {
        afterEach(() => {
            vi.restoreAllMocks();
        });

        it("保存の名前と形が今と同じ", async () => {
            const useReopenedStore = await reopenUserAuthStore();
            useReopenedStore.getState().setLogin(mockUser);
            expect([...saved.keys()]).toEqual(["auth-storage"]);
            expect(JSON.parse(saved.get("auth-storage") ?? "")).toEqual({
                state: { user: mockUser, isAuthenticated: true },
                version: 0,
            });

            // 外から状態を書き換えたときも書く
            useReopenedStore.setState({ user: null, isAuthenticated: false });
            expect(JSON.parse(saved.get("auth-storage") ?? "")).toEqual({
                state: { user: null, isAuthenticated: false },
                version: 0,
            });
        });

        it("保存した値を戻す", async () => {
            saved.set("auth-storage", JSON.stringify({ state: { user: mockUser, isAuthenticated: true }, version: 0 }));

            const useReopenedStore = await reopenUserAuthStore();

            // 読み込んだときに戻っているので、最初の描画から保存した値を使う
            expect(useReopenedStore.getState().user).toEqual(mockUser);
            expect(useReopenedStore.getState().isAuthenticated).toBe(true);
            const renderedStates: boolean[] = [];
            renderHook(() => {
                renderedStates.push(useReopenedStore((state) => state.isAuthenticated));
            });
            expect(renderedStates[0]).toBe(true);
        });

        it.each([
            ["JSON として読めない値", "{"],
            ["version が違う値", JSON.stringify({ state: { user: mockUser, isAuthenticated: true }, version: 1 })],
        ])("読めない値を無視する(%s)", async (_, value) => {
            vi.spyOn(console, "error").mockImplementation(() => undefined);
            saved.set("auth-storage", value);

            const useReopenedStore = await reopenUserAuthStore();

            expect(useReopenedStore.getState().user).toBeNull();
            expect(useReopenedStore.getState().isAuthenticated).toBe(false);
        });

        it("localStorage が使えなくても動く", async () => {
            vi.spyOn(console, "warn").mockImplementation(() => undefined);
            localStorageError = new DOMException("The operation is insecure.", "SecurityError");

            const useReopenedStore = await reopenUserAuthStore();

            expect(useReopenedStore.getState().isAuthenticated).toBe(false);
            expect(() => useReopenedStore.getState().setLogin(mockUser)).not.toThrow();
            expect(useReopenedStore.getState().user).toEqual(mockUser);
            expect(useReopenedStore.getState().isAuthenticated).toBe(true);
            expect(saved.size).toBe(0);
        });

        it("localStorage から読めなくても初めの値で動く", async () => {
            saved.set("auth-storage", JSON.stringify({ state: { user: mockUser, isAuthenticated: true }, version: 0 }));
            localStorageMock.getItem.mockImplementation(() => {
                throw new DOMException("The operation is insecure.", "SecurityError");
            });

            const useReopenedStore = await reopenUserAuthStore();
            localStorageMock.getItem.mockImplementation(readSaved);

            expect(useReopenedStore.getState().user).toBeNull();
            expect(useReopenedStore.getState().isAuthenticated).toBe(false);
            useReopenedStore.getState().setRefresh();
            // 書くことはできるので、変えた値を保存する
            expect(JSON.parse(saved.get("auth-storage") ?? "")).toEqual({
                state: { user: null, isAuthenticated: true },
                version: 0,
            });
        });
    });
});
