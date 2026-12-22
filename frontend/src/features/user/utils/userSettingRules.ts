import type { User } from "@/types";

/**
 * 確認前のメールアドレスと設定待ちのメールアドレスは、無いものとして扱う
 */
const hasVerifiedEmailAndPassword = (user: User | null): boolean => Boolean(user?.emailVerified && user.hasPassword);

export const isTwoFactorDisabled = (user: User | null): boolean => !hasVerifiedEmailAndPassword(user);

export const isProviderRemovable = (user: User | null): boolean => {
    if (hasVerifiedEmailAndPassword(user)) {
        return true;
    }
    const count = Array.isArray(user?.authProviders) ? user.authProviders.length : 0;
    return count >= 2;
};

/**
 * プロフィール画像として受け付けるファイルの種類(サーバーが受け付けるものと同じ)
 */
export const PROFILE_IMAGE_TYPES: readonly string[] = ["image/jpeg", "image/png", "image/gif"];
