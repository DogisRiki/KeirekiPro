import { hasVerifiedEmail, isPasskeyRemovable, isProviderRemovable } from "@/features/user";
import type { User } from "@/types";

/**
 * 確認のメールのリンクが押されるのを待っているメールアドレス。設定し直したアドレスを、今のアドレスより先に見る
 */
export const getAwaitingEmail = ({ email, emailVerified, pendingEmail }: User): string | null =>
    pendingEmail ?? (emailVerified ? null : email);

export interface ProviderRemovalRequirement {
    label: string;
    /** 「プロフィール」で済ませられるか */
    inProfile: boolean;
}

/**
 * 外部連携を解除するために先に済ませること。解除できるなら null
 */
export const getProviderRemovalRequirement = (user: User): ProviderRemovalRequirement | null => {
    if (isProviderRemovable(user)) return null;
    if (!user.email && !user.pendingEmail) return { label: "メールアドレスの設定", inProfile: true };
    if (!hasVerifiedEmail(user)) return { label: "メールアドレスの確認", inProfile: true };
    return { label: "パスキーの登録", inProfile: false };
};

/**
 * パスキーの行に出す注意。伝えることが無ければ null
 */
export const getPasskeyNote = (user: User): string | null =>
    user.passkeys.length > 0 && !isPasskeyRemovable(user) ? "最後の1個は削除できません" : null;
