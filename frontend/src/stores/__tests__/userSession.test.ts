import { vi } from "vitest";

import { paths } from "@/config/paths";
import { onUserSessionEnd, useThemeStore, useUserAuthStore } from "@/stores";
import type { User } from "@/types";

const userA: User = {
    id: "user-a",
    email: "a@example.com",
    username: "利用者A",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};
const userB: User = { ...userA, id: "user-b", username: "利用者B" };

const saveAuth = (state: unknown) => window.localStorage.setItem("auth-storage", JSON.stringify({ state, version: 0 }));

/** ほかのタブが localStorage に書いて、このタブに知らせが届いたことにする */
const receiveFromOtherTab = (state: unknown) => {
    saveAuth(state);
    window.dispatchEvent(new StorageEvent("storage", { key: "auth-storage" }));
};

describe("利用者のログインの終わり", () => {
    const onEnd = vi.fn();
    let stop: () => void;
    let replace: ReturnType<typeof vi.spyOn>;

    beforeEach(() => {
        useUserAuthStore.setState({ user: null, isAuthenticated: false });
        useThemeStore.setState({ mode: "dark" });
        onEnd.mockReset();
        stop = onUserSessionEnd(onEnd);
        replace = vi.spyOn(window.location, "replace").mockImplementation(() => {});
    });

    afterEach(() => {
        stop();
        vi.restoreAllMocks();
        window.localStorage.clear();
    });

    it("ログアウトの状態になったときに1回だけ動く", () => {
        useUserAuthStore.getState().setLogin(userA);
        expect(onEnd).not.toHaveBeenCalled();

        useUserAuthStore.getState().setLogout();
        useUserAuthStore.getState().setLogout();

        expect(onEnd).toHaveBeenCalledTimes(1);
    });

    it("別の利用者に替わったときに動き、同じ利用者の情報が変わったときは動かない", () => {
        useUserAuthStore.getState().setLogin(userA);
        useUserAuthStore.getState().updateUserInfo({ username: "新しい名前" });
        useUserAuthStore.getState().setLogin({ ...userA, email: "new@example.com" });
        expect(onEnd).not.toHaveBeenCalled();

        useUserAuthStore.getState().setLogin(userB);

        expect(onEnd).toHaveBeenCalledTimes(1);
    });

    it.each([
        ["ログアウトした", { user: null, isAuthenticated: false }],
        ["別の利用者でログインした", { user: userB, isAuthenticated: true }],
    ])("ほかのタブが%sときは、このタブのログインも終えてログインの画面に移る", (_, saved) => {
        useUserAuthStore.getState().setLogin(userA);

        receiveFromOtherTab(saved);

        expect(onEnd).toHaveBeenCalledTimes(1);
        expect(useUserAuthStore.getState().user).toBeNull();
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
        expect(replace).toHaveBeenCalledWith(paths.login);
        // ほかのタブのログインの状態と、明るさの設定を変えない
        expect(JSON.parse(window.localStorage.getItem("auth-storage") ?? "").state).toEqual(saved);
        expect(useThemeStore.getState().mode).toBe("dark");
        expect(window.localStorage.getItem("theme-storage")).toContain("dark");
    });

    it("ほかのタブが同じ利用者の情報を変えたときと、このタブがログインしていないときは、何もしない", () => {
        useUserAuthStore.getState().setLogin(userA);
        receiveFromOtherTab({ user: { ...userA, username: "新しい名前" }, isAuthenticated: true });
        expect(useUserAuthStore.getState().user).toEqual(userA);

        useUserAuthStore.setState({ user: null, isAuthenticated: false });
        onEnd.mockReset();
        receiveFromOtherTab({ user: userB, isAuthenticated: true });

        expect(onEnd).not.toHaveBeenCalled();
        expect(useUserAuthStore.getState().user).toBeNull();
        expect(replace).not.toHaveBeenCalled();
    });

    it("ブラウザが残しておいた画面を出し直したときも、その間に終わったログインを終える", () => {
        useUserAuthStore.getState().setLogin(userA);
        saveAuth({ user: null, isAuthenticated: false });

        window.dispatchEvent(Object.assign(new Event("pageshow"), { persisted: false }));
        expect(onEnd).not.toHaveBeenCalled();

        window.dispatchEvent(Object.assign(new Event("pageshow"), { persisted: true }));
        expect(onEnd).toHaveBeenCalledTimes(1);
        expect(replace).toHaveBeenCalledWith(paths.login);
    });
});
