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

    it("外部認証の一覧から、画面が扱わない名前を外す", () => {
        expect(toUser({ ...response, authProviders: ["github", "unknown"] }).authProviders).toEqual(["github"]);
    });
});
