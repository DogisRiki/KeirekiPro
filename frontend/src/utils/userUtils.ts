import type { UserInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { AuthProvider, User } from "@/types";

/**
 * 画面が扱う外部認証の名前かを判定する
 * @param provider 外部認証の名前
 * @returns 画面が扱う名前なら true
 */
const isAuthProvider = (provider: string): provider is AuthProvider => provider === "google" || provider === "github";

/**
 * API が返した利用者の情報を、ストアに置く利用者の情報に直す
 *
 * API の外部認証の一覧は文字列の一覧か null なので、null を空の一覧にし、画面が扱わない名前を外す
 * @param data API が返した利用者の情報
 * @returns ストアに置く利用者の情報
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
});
