import { describe, expect, it } from "vitest";

import { getAwaitingEmail, getPasskeyNote, getProviderRemovalRequirement } from "@/features/user";
import type { Passkey, User } from "@/types";

const passkey: Passkey = {
    id: "passkey-1",
    name: "Windows Hello",
    createdAt: "2026-12-01T09:00:00Z",
    lastUsedAt: null,
};

const createUser = (overrides: Partial<User>): User => ({
    id: "user-1",
    email: "test-user@example.com",
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: false,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
    ...overrides,
});

const noEmail = { email: null, emailVerified: false };

describe("getAwaitingEmail", () => {
    it.each<[string, Partial<User>, string | null]>([
        ["確認済みで設定待ちが無いとき、返さない", {}, null],
        ["メールアドレスが未設定のとき、返さない", noEmail, null],
        ["確認前のとき、今のメールアドレスを返す", { emailVerified: false }, "test-user@example.com"],
        ["設定待ちのとき、設定待ちのほうを返す", { ...noEmail, pendingEmail: "new@example.com" }, "new@example.com"],
        [
            "確認前と設定待ちの両方があるとき、設定待ちのほうを返す",
            { emailVerified: false, pendingEmail: "new@example.com" },
            "new@example.com",
        ],
    ])("%s", (_, overrides, expected) => {
        expect(getAwaitingEmail(createUser(overrides))).toBe(expected);
    });
});

describe("getProviderRemovalRequirement", () => {
    it.each<[string, Partial<User>, { label: string; inProfile: boolean }]>([
        ["メールアドレスが無い", noEmail, { label: "メールアドレスの設定", inProfile: true }],
        [
            "設定したメールアドレスが確認待ちの",
            { ...noEmail, pendingEmail: "new@example.com" },
            { label: "メールアドレスの確認", inProfile: true },
        ],
        [
            "メールアドレスの確認が済んでいない",
            { emailVerified: false, hasPassword: true },
            { label: "メールアドレスの確認", inProfile: true },
        ],
        ["パスキーもパスワードも無い", {}, { label: "パスキーの登録", inProfile: false }],
    ])("外部連携が1つで%sとき、先に済ませることを返す", (_, overrides, expected) => {
        expect(getProviderRemovalRequirement(createUser({ authProviders: ["google"], ...overrides }))).toEqual(
            expected,
        );
    });

    it("解除できるときは、返さない", () => {
        const removable = createUser({ authProviders: ["google"], passkeys: [passkey] });
        expect(getProviderRemovalRequirement(removable)).toBeNull();
    });
});

describe("getPasskeyNote", () => {
    it("管理者の最後のパスキーは、外部連携があっても削除できないことを返す", () => {
        const user = createUser({ roles: ["ADMIN", "USER"], authProviders: ["google"], passkeys: [passkey] });
        expect(getPasskeyNote(user)).toBe("最後の1個は削除できません");
    });

    it("ほかのログイン方法が無い利用者の最後のパスキーは、削除できないことを返す", () => {
        expect(getPasskeyNote(createUser({ passkeys: [passkey] }))).toBe("最後の1個は削除できません");
    });

    it("パスキーが無いときと、削除できるときは、返さない", () => {
        expect(getPasskeyNote(createUser({}))).toBeNull();
        expect(getPasskeyNote(createUser({ passkeys: [passkey], authProviders: ["github"] }))).toBeNull();
    });
});
