/**
 * ユーザー情報
 */
export interface User {
    id: string;
    email: string | null;
    username: string;
    profileImage: string | null;
    twoFactorAuthEnabled: boolean;
    hasPassword: boolean;
    authProviders: AuthProvider[];
    roles: string[];
    /** メールアドレスの確認が済んでいるか */
    emailVerified: boolean;
    /** 確認を待っている、設定待ちのメールアドレス */
    pendingEmail: string | null;
    /** 管理者からの重要な連絡でないメールを受け取るか */
    adminMailOptIn: boolean;
}

/**
 * ユーザー情報更新用
 */
export type UserPatch = Partial<User>;

/**
 * 外部認証プロバイダー
 */
export type AuthProvider = "github" | "google";
