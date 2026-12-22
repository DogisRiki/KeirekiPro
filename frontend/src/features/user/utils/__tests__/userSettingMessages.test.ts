import { describe, expect, it } from "vitest";

import { createUserSettingMessages } from "@/features/user";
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

describe("createUserSettingMessages の credentialStatus", () => {
    it("メールアドレスとパスワードがあるとき、パスワードの変更の画面へのリンクを返す", () => {
        expect(createUserSettingMessages(createUser({ hasPassword: true })).credentialStatus).toEqual({
            label: "パスワード設定済み",
            navigationMessage: "パスワードの変更はこちら",
            isWarning: false,
            linkTo: "changePassword",
        });
    });

    it("メールアドレスとパスワードのほかに外部連携もあるとき、両方が設定済みであることを返す", () => {
        const user = createUser({ hasPassword: true, authProviders: ["google"] });
        expect(createUserSettingMessages(user).credentialStatus?.label).toBe("メールアドレス+パスワードは設定済み");
    });

    it("メールアドレスがあってパスワードが無いとき、パスワードの設定を求めない", () => {
        expect(createUserSettingMessages(createUser({ passkeys: [passkey] })).credentialStatus).toBeNull();
        expect(createUserSettingMessages(createUser({ authProviders: ["google"] })).credentialStatus).toBeNull();
    });

    it("メールアドレスが無いとき、メールアドレスの設定へ進む警告を返す", () => {
        expect(
            createUserSettingMessages(createUser({ ...noEmail, authProviders: ["google"] })).credentialStatus,
        ).toEqual({
            label: "メールアドレスが未設定",
            navigationMessage: "メールアドレスの設定はこちら",
            isWarning: true,
            linkTo: "setEmail",
        });
    });

    it("パスワードがあってメールアドレスが無いとき、メールアドレスが確認待ちであることを返す", () => {
        const user = createUser({ ...noEmail, hasPassword: true, authProviders: ["google"] });
        expect(createUserSettingMessages(user).credentialStatus).toMatchObject({
            label: "パスワードは設定済み、メールアドレスは確認待ち",
            linkTo: "setEmail",
        });
    });
});

describe("createUserSettingMessages の providerMessage", () => {
    it.each<[string, Partial<User>, string]>([
        ["メールアドレスが無い", noEmail, "メールアドレスが未設定のため、連携を解除できません。"],
        [
            "メールアドレスの確認が済んでいない",
            { emailVerified: false, hasPassword: true },
            "メールアドレスの確認が済んでいないため、連携を解除できません。",
        ],
        ["パスキーもパスワードも無い", {}, "パスキーが未登録のため、連携を解除できません。"],
    ])("外部連携が1つで%sとき、解除できない理由を返す", (_, overrides, message) => {
        const user = createUser({ authProviders: ["google"], ...overrides });
        expect(createUserSettingMessages(user).providerMessage).toBe(message);
    });

    it("解除できるときと、外部連携が無いときは、返さない", () => {
        const removable = createUser({ authProviders: ["google"], passkeys: [passkey] });
        expect(createUserSettingMessages(removable).providerMessage).toBeNull();
        expect(createUserSettingMessages(createUser({ authProviders: [] })).providerMessage).toBeNull();
    });
});

describe("createUserSettingMessages の passkeyMessage", () => {
    it("管理者の最後のパスキーは、外部連携があっても削除できないことを返す", () => {
        const user = createUser({ roles: ["ADMIN", "USER"], authProviders: ["google"], passkeys: [passkey] });
        expect(createUserSettingMessages(user).passkeyMessage).toBe("管理者は、最後のパスキーを削除できません。");
    });

    it("ほかのログイン方法が無い利用者の最後のパスキーは、削除できないことを返す", () => {
        expect(createUserSettingMessages(createUser({ passkeys: [passkey] })).passkeyMessage).toBe(
            "ほかのログイン方法がないため、最後のパスキーは削除できません。",
        );
    });

    it("パスキーが無いときと、削除できるときは、返さない", () => {
        expect(createUserSettingMessages(createUser({})).passkeyMessage).toBeNull();
        const removable = createUser({ passkeys: [passkey], authProviders: ["github"] });
        expect(createUserSettingMessages(removable).passkeyMessage).toBeNull();
    });
});
