import { describe, expect, it } from "vitest";

import { isPasskeyRemovable, isProviderRemovable, isTwoFactorDisabled } from "@/features/user";
import type { AuthProvider, Passkey, User } from "@/types";

const createPasskey = (id: string): Passkey => ({
    id,
    name: "Windows Hello",
    createdAt: "2026-12-01T09:00:00Z",
    lastUsedAt: null,
});

const createUser = (overrides: Partial<User>): User => ({
    id: "user-1",
    email: "test-user@example.com",
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
    ...overrides,
});

describe("isTwoFactorDisabled", () => {
    it("確認済みのメールアドレスとパスワードがあり、外部連携が無いとき、二段階認証設定は切り替え可能(false)であることを検証", () => {
        expect(isTwoFactorDisabled(createUser({}))).toBe(false);
    });
    it("確認済みのメールアドレスとパスワードと外部連携があるとき、二段階認証設定は切り替え可能(false)であることを検証", () => {
        expect(isTwoFactorDisabled(createUser({ authProviders: ["github", "google"] }))).toBe(false);
    });
    it("パスワードが無いとき、二段階認証設定は切り替え不可(true)であることを検証", () => {
        expect(isTwoFactorDisabled(createUser({ hasPassword: false, authProviders: ["github"] }))).toBe(true);
        expect(isTwoFactorDisabled(createUser({ email: null, hasPassword: false, authProviders: ["google"] }))).toBe(
            true,
        );
    });
    it("emailVerified が false なら isTwoFactorDisabled が true を返す", () => {
        expect(isTwoFactorDisabled(createUser({ emailVerified: false }))).toBe(true);
        expect(
            isTwoFactorDisabled(
                createUser({
                    email: null,
                    emailVerified: false,
                    pendingEmail: "pending@example.com",
                    authProviders: ["google"],
                }),
            ),
        ).toBe(true);
    });
});

describe("isProviderRemovable", () => {
    it("確認済みのメールアドレスとパスワードがあるとき、プロバイダー数にかかわらず外部連携は解除可能(true)であることを検証", () => {
        expect(isProviderRemovable(createUser({ authProviders: [] as AuthProvider[] }))).toBe(true);
        expect(isProviderRemovable(createUser({ authProviders: ["github"] }))).toBe(true);
        expect(isProviderRemovable(createUser({ authProviders: ["github", "google"] }))).toBe(true);
    });

    it("パスワードが無く providerCount < 2 のとき、外部連携は解除不可(false)であることを検証", () => {
        expect(isProviderRemovable(createUser({ hasPassword: false, authProviders: ["github"] }))).toBe(false);
    });
    it("メールアドレスとパスワードが無く providerCount < 2 のとき、外部連携は解除不可(false)であることを検証", () => {
        expect(isProviderRemovable(createUser({ email: null, hasPassword: false, authProviders: ["google"] }))).toBe(
            false,
        );
    });

    it("パスワードが無く providerCount >= 2 のとき、外部連携は解除可能(true)であることを検証", () => {
        expect(isProviderRemovable(createUser({ hasPassword: false, authProviders: ["github", "google"] }))).toBe(true);
    });
    it("メールアドレスとパスワードが無く providerCount >= 2 のとき、外部連携は解除可能(true)であることを検証", () => {
        expect(
            isProviderRemovable(createUser({ email: null, hasPassword: false, authProviders: ["github", "google"] })),
        ).toBe(true);
    });

    it("emailVerified が false で外部連携が1つなら isProviderRemovable が false を返す", () => {
        expect(isProviderRemovable(createUser({ emailVerified: false, authProviders: ["github"] }))).toBe(false);
        expect(
            isProviderRemovable(
                createUser({
                    email: null,
                    emailVerified: false,
                    pendingEmail: "pending@example.com",
                    authProviders: ["google"],
                }),
            ),
        ).toBe(false);
    });

    it("emailVerified が false でも外部連携が2つ以上なら外部連携は解除可能(true)であることを検証", () => {
        expect(isProviderRemovable(createUser({ emailVerified: false, authProviders: ["github", "google"] }))).toBe(
            true,
        );
    });

    it("外部連携が1つでも、確認済みのメールアドレスとパスキーがあれば解除可能(true)で、確認前なら解除不可(false)であることを検証", () => {
        const user = createUser({
            hasPassword: false,
            authProviders: ["google"],
            passkeys: [createPasskey("passkey-1")],
        });
        expect(isProviderRemovable(user)).toBe(true);
        expect(isProviderRemovable({ ...user, emailVerified: false })).toBe(false);
        expect(isProviderRemovable({ ...user, email: null })).toBe(false);
    });
});

describe("isPasskeyRemovable", () => {
    const passkeys = [createPasskey("passkey-1"), createPasskey("passkey-2")];

    it("パスキーが2つ以上なら、管理者でも削除できる", () => {
        expect(isPasskeyRemovable(createUser({ hasPassword: false, passkeys }))).toBe(true);
        expect(isPasskeyRemovable(createUser({ hasPassword: false, passkeys, roles: ["ADMIN", "USER"] }))).toBe(true);
    });

    it("最後のパスキーは、外部連携のある管理者でない利用者だけが削除できる", () => {
        const user = createUser({ hasPassword: false, passkeys: passkeys.slice(0, 1) });
        expect(isPasskeyRemovable(user)).toBe(false);
        expect(isPasskeyRemovable({ ...user, authProviders: ["google"] })).toBe(true);
        expect(isPasskeyRemovable({ ...user, authProviders: ["google"], roles: ["ADMIN", "USER"] })).toBe(false);
    });
});
