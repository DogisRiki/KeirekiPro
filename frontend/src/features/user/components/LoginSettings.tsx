import KeyIcon from "@mui/icons-material/Key";
import LockOutlinedIcon from "@mui/icons-material/LockOutlined";
import VerifiedUserOutlinedIcon from "@mui/icons-material/VerifiedUserOutlined";
import { Box, Link as MuiLink } from "@mui/material";
import { Link as RouterLink } from "react-router";

import { BrandIcon } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import {
    getPasskeyNote,
    getProviderRemovalRequirement,
    isPasskeyRemovable,
    isTwoFactorDisabled,
    MAX_PASSKEYS,
    PasskeyList,
    SettingButton,
    SettingRow,
    SettingSwitch,
} from "@/features/user";
import { useErrorMessageStore } from "@/stores";
import type { AuthProvider, Passkey, User } from "@/types";

const PROVIDERS: { key: AuthProvider; label: string }[] = [
    { key: "google", label: "Google" },
    { key: "github", label: "GitHub" },
];

export interface LoginSettingsProps {
    user: User;
    twoFactorEnabled: boolean;
    onToggleTwoFactor: (next: boolean) => void;
    passkeySupported: boolean;
    onAddPasskey: () => void;
    onRemovePasskey: (passkey: Passkey) => void;
    /** 最後に解除しようとした連携先。解除を断られた理由を、その行に出す。渡さなければ、理由が見えなくならないように最後の行に出す */
    removingProvider?: AuthProvider;
    onRemoveProvider: (provider: AuthProvider) => void;
    onMoveToProfile: () => void;
    loading: boolean;
}

export const LoginSettings = ({
    user,
    twoFactorEnabled,
    onToggleTwoFactor,
    passkeySupported,
    onAddPasskey,
    onRemovePasskey,
    removingProvider = "github",
    onRemoveProvider,
    onMoveToProfile,
    loading,
}: LoginSettingsProps) => {
    const { errors } = useErrorMessageStore();
    const twoFactorDisabled = isTwoFactorDisabled(user);
    const passkeyCount = user.passkeys.length;
    const isPasskeyFull = passkeyCount >= MAX_PASSKEYS;
    const removalRequirement = getProviderRemovalRequirement(user);

    const profileLink = (label: string) => (
        <MuiLink
            component="button"
            type="button"
            onClick={onMoveToProfile}
            sx={{ verticalAlign: "baseline", fontSize: "inherit" }}
        >
            {label}
        </MuiLink>
    );

    return (
        <Box sx={{ px: 3, py: 1 }}>
            {user.hasPassword && (
                <>
                    <SettingRow
                        icon={<LockOutlinedIcon />}
                        title="パスワード"
                        text="設定済み"
                        action={
                            user.email && (
                                <SettingButton
                                    component={RouterLink}
                                    to={paths.password.change}
                                    aria-label="パスワードを変更する"
                                >
                                    変更
                                </SettingButton>
                            )
                        }
                    />
                    <SettingRow
                        icon={<VerifiedUserOutlinedIcon />}
                        title="二段階認証"
                        text={twoFactorDisabled ? undefined : twoFactorEnabled ? "有効" : "無効"}
                        note={twoFactorDisabled && <>{profileLink("メールアドレスの確認")}が必要</>}
                        errors={errors.twoFactorAuthEnabled}
                        action={
                            <SettingSwitch
                                label="二段階認証"
                                checked={twoFactorEnabled}
                                disabled={twoFactorDisabled}
                                onToggle={onToggleTwoFactor}
                            />
                        }
                    />
                </>
            )}
            <SettingRow
                icon={<KeyIcon />}
                title="パスキー"
                text={passkeyCount > 0 ? `${passkeyCount}個登録済み${isPasskeyFull ? "（上限）" : ""}` : "未登録"}
                note={passkeySupported ? getPasskeyNote(user) : passkeyMessage.unsupported}
                action={
                    passkeySupported &&
                    !isPasskeyFull && (
                        <SettingButton
                            aria-label={passkeyCount > 0 ? "パスキーを追加する" : "パスキーを登録する"}
                            onClick={onAddPasskey}
                            disabled={loading}
                        >
                            {passkeyCount > 0 ? "追加" : "登録"}
                        </SettingButton>
                    )
                }
            >
                {passkeyCount > 0 && (
                    <PasskeyList
                        passkeys={user.passkeys}
                        showRemove={passkeySupported}
                        removable={isPasskeyRemovable(user)}
                        onRemove={onRemovePasskey}
                        loading={loading}
                    />
                )}
            </SettingRow>
            {PROVIDERS.map(({ key, label }) => {
                const isConnected = user.authProviders.includes(key);
                return (
                    <SettingRow
                        key={key}
                        icon={
                            <Box sx={{ display: "flex", opacity: isConnected ? 1 : 0.4 }}>
                                <BrandIcon brand={key} size={22} />
                            </Box>
                        }
                        title={label}
                        text={isConnected ? "連携済み" : "未連携"}
                        note={
                            isConnected &&
                            removalRequirement && (
                                <>
                                    解除には
                                    {removalRequirement.inProfile
                                        ? profileLink(removalRequirement.label)
                                        : removalRequirement.label}
                                    が必要
                                </>
                            )
                        }
                        errors={removingProvider === key ? errors.authProviders : undefined}
                        action={
                            isConnected &&
                            !removalRequirement && (
                                <SettingButton
                                    aria-label={`${label}の連携を解除する`}
                                    onClick={() => onRemoveProvider(key)}
                                    disabled={loading}
                                >
                                    解除
                                </SettingButton>
                            )
                        }
                    />
                );
            })}
        </Box>
    );
};
