export interface Passkey {
    id: string;
    name: string;
    createdAt: string;
    /** まだ使っていなければ null */
    lastUsedAt: string | null;
}

export interface User {
    id: string;
    email: string | null;
    username: string;
    profileImage: string | null;
    twoFactorAuthEnabled: boolean;
    hasPassword: boolean;
    authProviders: AuthProvider[];
    roles: string[];
    emailVerified: boolean;
    /** 確認を待っている、設定待ちのメールアドレス */
    pendingEmail: string | null;
    /** 管理者からの重要な連絡でないメールを受け取るか */
    adminMailOptIn: boolean;
    /** 登録した順に並ぶ */
    passkeys: Passkey[];
}

export type UserPatch = Partial<User>;

export type AuthProvider = "github" | "google";
