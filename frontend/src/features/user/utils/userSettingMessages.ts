import type { CredentialStatus, SettingMessages } from "@/features/user";
import { isAdmin, isPasskeyRemovable, isProviderRemovable } from "@/features/user";
import type { User } from "@/types";

const getCredentialStatus = ({ email, hasPassword, authProviders }: User): CredentialStatus | null => {
    if (hasPassword && email) {
        return {
            label: authProviders.length > 0 ? "メールアドレス+パスワードは設定済み" : "パスワード設定済み",
            navigationMessage: "パスワードの変更はこちら",
            isWarning: false,
            linkTo: "changePassword",
        };
    }
    if (email) return null;
    return {
        label: hasPassword ? "パスワードは設定済み、メールアドレスは確認待ち" : "メールアドレスが未設定",
        navigationMessage: "メールアドレスの設定はこちら",
        isWarning: true,
        linkTo: "setEmail",
    };
};

const getProviderMessage = (user: User): string | null => {
    if (user.authProviders.length === 0 || isProviderRemovable(user)) return null;
    if (!user.email && !user.hasPassword) return "メールアドレスが未設定のため、連携を解除できません。";
    if (!user.emailVerified) return "メールアドレスの確認が済んでいないため、連携を解除できません。";
    return "パスキーが未登録のため、連携を解除できません。";
};

const getPasskeyMessage = (user: User): string | null => {
    if (user.passkeys.length === 0 || isPasskeyRemovable(user)) return null;
    return isAdmin(user)
        ? "管理者は、最後のパスキーを削除できません。"
        : "ほかのログイン方法がないため、最後のパスキーは削除できません。";
};

export const createUserSettingMessages = (user: User): SettingMessages => ({
    credentialStatus: getCredentialStatus(user),
    providerMessage: getProviderMessage(user),
    passkeyMessage: getPasskeyMessage(user),
});
