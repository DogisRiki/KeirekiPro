import { paths } from "@/config/paths";
import type { SettingMessages } from "@/features/user";
import { UserState } from "@/features/user";

export const createUserSettingMessages = (
    state: UserState,
    providerCount: number,
    emailVerified: boolean,
): SettingMessages => {
    const { emailPasswordStatusLabel, emailPasswordNavigationMessage, emailPasswordIsWarning, emailPasswordLinkPath } =
        (() => {
            switch (state) {
                case UserState.EMAIL_PASSWORD:
                    return {
                        emailPasswordStatusLabel: "パスワード設定済み",
                        emailPasswordNavigationMessage: "パスワードの変更はこちら",
                        emailPasswordIsWarning: false,
                        emailPasswordLinkPath: paths.password.change,
                    };
                case UserState.EMAIL_PASSWORD_WITH_PROVIDER:
                    return {
                        emailPasswordStatusLabel: "メールアドレス+パスワードは設定済み",
                        emailPasswordNavigationMessage: "パスワードの変更はこちら",
                        emailPasswordIsWarning: false,
                        emailPasswordLinkPath: paths.password.change,
                    };
                case UserState.EMAIL_WITH_PROVIDER:
                    return {
                        emailPasswordStatusLabel: "パスワードが未設定",
                        emailPasswordNavigationMessage: "パスワードの設定はこちら",
                        emailPasswordIsWarning: true,
                        emailPasswordLinkPath: paths.emailPassword.set,
                    };
                case UserState.PROVIDER_ONLY:
                    return {
                        emailPasswordStatusLabel: "メールアドレス+パスワードが未設定",
                        emailPasswordNavigationMessage: "パスワードとメールアドレスの設定はこちら",
                        emailPasswordIsWarning: true,
                        emailPasswordLinkPath: paths.emailPassword.set,
                    };
                case UserState.PASSWORD_WITH_PROVIDER:
                    return {
                        emailPasswordStatusLabel: "パスワードは設定済み、メールアドレスは確認待ち",
                        emailPasswordNavigationMessage: "メールアドレスの設定はこちら",
                        emailPasswordIsWarning: true,
                        emailPasswordLinkPath: paths.emailPassword.set,
                    };
                default:
                    return {
                        emailPasswordStatusLabel: "",
                        emailPasswordNavigationMessage: "",
                        emailPasswordIsWarning: false,
                        emailPasswordLinkPath: paths.user,
                    };
            }
        })();

    const providerMessage = (() => {
        if (providerCount > 1) return null;
        switch (state) {
            case UserState.EMAIL_WITH_PROVIDER:
                return "パスワードが未設定のため、連携を解除できません。";
            case UserState.PROVIDER_ONLY:
                return "メールアドレスとパスワードが未設定のため、連携を解除できません。";
            // メールアドレスの確認が済むまでは、パスワードがあっても解除できない
            case UserState.PASSWORD_WITH_PROVIDER:
            case UserState.EMAIL_PASSWORD_WITH_PROVIDER:
                return emailVerified ? null : "メールアドレスの確認が済んでいないため、連携を解除できません。";
            default:
                return null;
        }
    })();

    return {
        emailPasswordStatusLabel,
        emailPasswordNavigationMessage,
        emailPasswordIsWarning,
        emailPasswordLinkPath,
        providerMessage,
    };
};
