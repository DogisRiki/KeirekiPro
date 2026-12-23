import type { UserInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { AuthProvider, User } from "@/types";

const isAuthProvider = (provider: string): provider is AuthProvider => provider === "google" || provider === "github";

/**
 * API の外部認証の一覧は文字列の一覧か null なので、null を空の一覧にし、画面が扱わない名前を外す
 */
export const toUser = (data: UserInfoResponse): User => ({
    id: data.id,
    email: data.email,
    username: data.username,
    profileImage: data.profileImage,
    twoFactorAuthEnabled: data.twoFactorAuthEnabled,
    hasPassword: data.hasPassword,
    authProviders: (data.authProviders ?? []).filter(isAuthProvider),
    roles: data.roles,
    emailVerified: data.emailVerified,
    pendingEmail: data.pendingEmail,
    adminMailOptIn: data.adminMailOptIn,
    // 出荷の途中は、前の版の backend が passkeys の無い答えを返すことがある
    passkeys: data.passkeys ?? [],
});
