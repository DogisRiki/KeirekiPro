import { renderHook } from "@testing-library/react";

import { useUserAuthStore } from "@/stores";
import type { AuthProvider, User, UserPatch } from "@/types";

const saved = new Map<string, string>();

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
        passkeys: [],
    };

    beforeEach(() => {
        useUserAuthStore.getState().setLogout();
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
        useUserAuthStore.getState().setLogin(mockUser);

        const { user, isAuthenticated } = useUserAuthStore.getState();
        expect(user).toEqual(mockUser);
        expect(isAuthenticated).toBe(true);
    });

    it("setLogoutでユーザー情報とログイン状態がリセットされること", () => {
        useUserAuthStore.getState().setLogin(mockUser);
        expect(useUserAuthStore.getState().user).toEqual(mockUser);
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);

        useUserAuthStore.getState().setLogout();

        const { user, isAuthenticated } = useUserAuthStore.getState();
        expect(user).toBeNull();
        expect(isAuthenticated).toBe(false);
    });

    it("setRefreshでisAuthenticatedのみがtrueに設定されること", () => {
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
        expect(useUserAuthStore.getState().user).toBeNull();

        useUserAuthStore.getState().setRefresh();

        const { user, isAuthenticated } = useUserAuthStore.getState();
        expect(isAuthenticated).toBe(true);
        expect(user).toBeNull();
    });

    it("updateUserInfoでユーザー情報の一部を更新できること", () => {
        useUserAuthStore.getState().setLogin(mockUser);

        const patch: UserPatch = {
            username: "updateduser",
            profileImage: "https://example.com/new-avatar.jpg",
            twoFactorAuthEnabled: true,
        };

        useUserAuthStore.getState().updateUserInfo(patch);

        const { user } = useUserAuthStore.getState();
        expect(user).toEqual({
            ...mockUser,
            ...patch,
        });
    });

    it("updateUserInfoでユーザーがnullの場合は何も更新されないこと", () => {
        const patch: UserPatch = {
            username: "shouldnotupdate",
        };

        useUserAuthStore.getState().updateUserInfo(patch);

        const { user } = useUserAuthStore.getState();
        expect(user).toBeNull();
    });

    it("複数のフィールドを段階的に更新できること", () => {
        useUserAuthStore.getState().setLogin(mockUser);

        useUserAuthStore.getState().updateUserInfo({ username: "new-username" });
        expect(useUserAuthStore.getState().user?.username).toBe("new-username");

        useUserAuthStore.getState().updateUserInfo({ twoFactorAuthEnabled: true });
        expect(useUserAuthStore.getState().user?.twoFactorAuthEnabled).toBe(true);
        expect(useUserAuthStore.getState().user?.username).toBe("new-username"); // 前の更新が保持されている

        useUserAuthStore.getState().updateUserInfo({ email: "new-email@example.com" });
        const { user } = useUserAuthStore.getState();
        expect(user?.email).toBe("new-email@example.com");
        expect(user?.username).toBe("new-username");
        expect(user?.twoFactorAuthEnabled).toBe(true);
    });

    it("authProvidersの配列も正しく更新できること", () => {
        useUserAuthStore.getState().setLogin(mockUser);

        const newAuthProviders = ["github", "google"] as AuthProvider[];
        useUserAuthStore.getState().updateUserInfo({ authProviders: newAuthProviders });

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

        it("パスキーの一覧が無い形で保存した利用者には、空の一覧を足す", async () => {
            const { passkeys: _, ...savedUser } = mockUser;
            saved.set(
                "auth-storage",
                JSON.stringify({ state: { user: savedUser, isAuthenticated: true }, version: 0 }),
            );

            const useReopenedStore = await reopenUserAuthStore();

            expect(useReopenedStore.getState().user).toEqual({ ...mockUser, passkeys: [] });
            expect(useReopenedStore.getState().isAuthenticated).toBe(true);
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
