import { describe, expect, it } from "vitest";

import type { UserInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { User } from "@/types";
import { toUser } from "@/utils";

const response: UserInfoResponse = {
    id: "user-1",
    email: "user@example.com",
    username: "current-user",
    hasPassword: true,
    profileImage: "https://example.com/me.png",
    twoFactorAuthEnabled: true,
    authProviders: ["google", "github"],
    roles: ["admin"],
    emailVerified: false,
    pendingEmail: "new@example.com",
    adminMailOptIn: true,
    passkeys: [],
};

describe("toUser", () => {
    it("利用者の情報の答えの欄を、そのままストアの利用者の情報に写す", () => {
        const expected: User = {
            id: "user-1",
            email: "user@example.com",
            username: "current-user",
            hasPassword: true,
            profileImage: "https://example.com/me.png",
            twoFactorAuthEnabled: true,
            authProviders: ["google", "github"],
            roles: ["admin"],
            emailVerified: false,
            pendingEmail: "new@example.com",
            adminMailOptIn: true,
            passkeys: [],
        };

        expect(toUser(response)).toEqual(expected);
    });

    it("adminMailOptIn を詰め替える", () => {
        expect(toUser({ ...response, adminMailOptIn: false }).adminMailOptIn).toBe(false);
        expect(toUser({ ...response, adminMailOptIn: true }).adminMailOptIn).toBe(true);
    });

    it("外部認証の一覧が null のときは、空の一覧にする", () => {
        expect(toUser({ ...response, authProviders: null }).authProviders).toEqual([]);
    });

    it("パスキーの一覧を写し、一覧の無い答えのときは空の一覧にする", () => {
        const passkeys = [
            { id: "passkey-1", name: "Windows Hello", createdAt: "2026-12-01T09:00:00Z", lastUsedAt: null },
        ];
        expect(toUser({ ...response, passkeys }).passkeys).toEqual(passkeys);

        const { passkeys: _, ...oldResponse } = response;
        expect(toUser(oldResponse as UserInfoResponse).passkeys).toEqual([]);
    });

    it("外部認証の一覧から、画面が扱わない名前を外す", () => {
        expect(toUser({ ...response, authProviders: ["github", "unknown"] }).authProviders).toEqual(["github"]);
    });
});
