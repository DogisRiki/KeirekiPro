import { hasVerifiedEmail, isPasskeyRemovable, isProviderRemovable } from "@/features/user";
import type { User } from "@/types";

/**
 * 確認のメールのリンクが押されるのを待っているメールアドレス
 */
export const getAwaitingEmail = ({ email, emailVerified, pendingEmail }: User): string | null =>
    pendingEmail ?? (emailVerified ? null : email);

export interface ProviderRemovalRequirement {
    label: string;
    /** 「プロフィール」で済ませられるか */
    inProfile: boolean;
}

export const getProviderRemovalRequirement = (user: User): ProviderRemovalRequirement | null => {
    if (isProviderRemovable(user)) return null;
    if (!user.email && !user.pendingEmail) return { label: "メールアドレスの設定", inProfile: true };
    if (!hasVerifiedEmail(user)) return { label: "メールアドレスの確認", inProfile: true };
    return { label: "パスキーの登録", inProfile: false };
};

export const getPasskeyNote = (user: User): string | null =>
    user.passkeys.length > 0 && !isPasskeyRemovable(user) ? "最後の1個は削除できません" : null;
