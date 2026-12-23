import type { User } from "@/types";

export const hasVerifiedEmail = (user: User): boolean => Boolean(user.email) && user.emailVerified;

export const isAdmin = (user: User): boolean => user.roles.includes("ADMIN");

/**
 * 確認前のメールアドレスと設定待ちのメールアドレスは、無いものとして扱う
 */
export const isTwoFactorDisabled = (user: User): boolean => !(hasVerifiedEmail(user) && user.hasPassword);

/**
 * パスキーを使えなくなったときにメールで再登録できるように、確認の済んだメールアドレスも求める
 */
export const isProviderRemovable = (user: User): boolean =>
    user.authProviders.length >= 2 || (hasVerifiedEmail(user) && (user.hasPassword || user.passkeys.length > 0));

export const isPasskeyRemovable = (user: User): boolean =>
    user.passkeys.length >= 2 || (!isAdmin(user) && user.authProviders.length > 0);

export const MAX_PASSKEYS = 10;

/**
 * プロフィール画像として受け付けるファイルの種類(サーバーが受け付けるものと同じ)
 */
export const PROFILE_IMAGE_TYPES: readonly string[] = ["image/jpeg", "image/png", "image/gif"];
