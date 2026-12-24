import { vi } from "vitest";

import type {
    AdminCandidate,
    AdminRoleChange,
    AdminRoleChangePerson,
    AdminSummary,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiRequestInit } from "@/lib/apiClient";
import { createApiResponse } from "@/test";
import type { User } from "@/types";

export const operator: User = {
    id: "admin-1",
    email: "suzuki@example.com",
    username: "鈴木 一郎",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: false,
    authProviders: [],
    roles: ["ADMIN", "USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

export const admin = (overrides: Partial<AdminSummary> = {}): AdminSummary => ({
    id: "admin-2",
    username: "高橋 次郎",
    email: "takahashi@example.com",
    grantedAt: "2026-10-21T09:40:00Z",
    hasPasskey: true,
    ...overrides,
});

export const candidate = (overrides: Partial<AdminCandidate> = {}): AdminCandidate => ({
    id: "user-1",
    username: "山田 太郎",
    email: "yamada@example.com",
    createdAt: "2026-05-12T03:00:00Z",
    hasPasskey: true,
    hasVerifiedEmail: true,
    isAdmin: false,
    ...overrides,
});

export const person = (overrides: Partial<AdminRoleChangePerson> = {}): AdminRoleChangePerson => ({
    kind: "user",
    username: "鈴木 一郎",
    email: "suzuki@example.com",
    ...overrides,
});

export const roleChange = (overrides: Partial<AdminRoleChange> = {}): AdminRoleChange => ({
    id: "change-1",
    type: "grant",
    changedAt: "2026-12-20T06:03:00Z",
    actor: person(),
    target: person({ username: "山田 太郎", email: "yamada@example.com" }),
    ...overrides,
});

/**
 * 「方法 パス」ごとの答えを返す。答えが誤りのときは投げる。答えが関数のときは、要求の URL を渡して呼ぶ
 */
export const respond =
    (answers: Record<string, unknown>) =>
    async (path: string, options: ApiRequestInit): Promise<unknown> => {
        const url = new URL(path, "http://localhost");
        const answer = answers[`${options.method} ${url.pathname}`];
        if (answer === undefined) throw new Error(`答えを決めていない要求: ${options.method} ${path}`);
        if (answer instanceof Error) throw answer;
        return createApiResponse(typeof answer === "function" ? (answer as (url: URL) => unknown)(url) : answer);
    };

export const setNarrow = (narrow: boolean) => {
    vi.spyOn(window, "matchMedia").mockImplementation(
        (query) =>
            ({
                matches: narrow,
                media: query,
                addEventListener: vi.fn(),
                removeEventListener: vi.fn(),
            }) as Partial<MediaQueryList> as MediaQueryList,
    );
};
