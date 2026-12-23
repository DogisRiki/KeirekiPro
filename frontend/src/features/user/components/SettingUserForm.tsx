import { Box, FormControl, FormHelperText } from "@mui/material";
import { useState } from "react";

import { Button, Dialog, TextField } from "@/components/ui";
import type { SettingMessages } from "@/features/user";
import {
    AdminMailOptInSwitch,
    AuthProviderField,
    EmailVerificationStatus,
    PasskeyBox,
    PasswordStatusBox,
    ProfileImageField,
    SettingWarning,
    TwoFactorSwitch,
} from "@/features/user";
import { useErrorMessageStore } from "@/stores";
import type { AuthProvider, Passkey } from "@/types";
import { stringListToBulletList } from "@/utils";

export interface SettingUserFormProps {
    email: string | null;
    emailVerified: boolean;
    pendingEmail: string | null;
    username: string;
    onUsernameChange: (v: string) => void;
    profileImageUrl: string | null;
    onProfileImageChange: (file: File | null) => void;
    /** 二段階認証はパスワードでのログインにだけ使うので、パスワードを持つ利用者にだけ出す */
    showTwoFactor: boolean;
    twoFactorEnabled: boolean;
    twoFactorDisabled: boolean;
    onToggleTwoFactor: (v: boolean) => void;
    adminMailOptIn: boolean;
    onToggleAdminMailOptIn: (v: boolean) => void;
    onSetEmail: () => void;
    passkeys: Passkey[];
    passkeySupported: boolean;
    canRemovePasskey: boolean;
    onAddPasskey: () => void;
    onRemovePasskey: (passkey: Passkey) => void;
    authProviders: AuthProvider[];
    canRemoveProvider: boolean;
    onRemoveProvider: (p: AuthProvider) => void;
    messages: SettingMessages;
    onSave: () => void;
    onDelete: () => void;
    loading?: boolean;
}

export const SettingUserForm = ({
    email,
    emailVerified,
    pendingEmail,
    username,
    onUsernameChange,
    profileImageUrl,
    onProfileImageChange,
    showTwoFactor,
    twoFactorEnabled,
    twoFactorDisabled,
    onToggleTwoFactor,
    adminMailOptIn,
    onToggleAdminMailOptIn,
    onSetEmail,
    passkeys,
    passkeySupported,
    canRemovePasskey,
    onAddPasskey,
    onRemovePasskey,
    authProviders,
    canRemoveProvider,
    onRemoveProvider,
    messages,
    onSave,
    onDelete,
    loading = false,
}: SettingUserFormProps) => {
    const { errors } = useErrorMessageStore();
    const [dialogOpen, setDialogOpen] = useState(false);

    const handleDeleteClick = () => {
        setDialogOpen(true);
    };

    const handleDialogClose = (confirmed: boolean) => {
        setDialogOpen(false);
        if (confirmed) {
            onDelete();
        }
    };

    return (
        <>
            <Box
                component="form"
                onSubmit={(e) => {
                    e.preventDefault();
                    onSave();
                }}
                sx={{ position: "relative", width: "fit-content", mx: "auto", my: 4 }}
            >
                <FormControl fullWidth error={!!errors.profileImage?.length}>
                    <ProfileImageField currentImage={profileImageUrl} onChange={onProfileImageChange} />
                    <FormHelperText sx={{ whiteSpace: "pre-line" }}>
                        {stringListToBulletList(errors.profileImage)}
                    </FormHelperText>
                </FormControl>

                <TextField
                    type="email"
                    label={email ? "メールアドレス（変更できません）" : "メールアドレスが設定されていません"}
                    value={email ?? ""}
                    fullWidth
                    disabled
                    margin="normal"
                    error={!!errors.email?.length}
                    helperText={stringListToBulletList(errors.email)}
                    slotProps={{
                        formHelperText: { sx: { whiteSpace: "pre-line" } },
                    }}
                    sx={{ mt: 4, mb: 4 }}
                />

                <EmailVerificationStatus email={email} emailVerified={emailVerified} pendingEmail={pendingEmail} />

                <TextField
                    label="ユーザー名"
                    fullWidth
                    required
                    value={username}
                    onChange={(e) => onUsernameChange(e.target.value)}
                    error={!!errors.username?.length}
                    helperText={stringListToBulletList(errors.username)}
                    slotProps={{
                        formHelperText: { sx: { whiteSpace: "pre-line" } },
                    }}
                    margin="normal"
                    sx={{ mb: 4 }}
                />

                {showTwoFactor && (
                    <FormControl fullWidth sx={{ mb: 4 }} error={!!errors.twoFactorAuthEnabled?.length}>
                        <TwoFactorSwitch
                            enabled={twoFactorEnabled}
                            disabled={twoFactorDisabled}
                            onToggle={onToggleTwoFactor}
                        />
                        <FormHelperText sx={{ whiteSpace: "pre-line" }}>
                            {stringListToBulletList(errors.twoFactorAuthEnabled)}
                        </FormHelperText>
                    </FormControl>
                )}

                <FormControl fullWidth sx={{ mb: 4 }} error={!!errors.adminMailOptIn?.length}>
                    <AdminMailOptInSwitch enabled={adminMailOptIn} onToggle={onToggleAdminMailOptIn} />
                    <FormHelperText sx={{ whiteSpace: "pre-line" }}>
                        {stringListToBulletList(errors.adminMailOptIn)}
                    </FormHelperText>
                </FormControl>

                {messages.credentialStatus && (
                    <PasswordStatusBox status={messages.credentialStatus} onSetEmail={onSetEmail} />
                )}

                <PasskeyBox
                    passkeys={passkeys}
                    passkeySupported={passkeySupported}
                    removable={canRemovePasskey}
                    onAdd={onAddPasskey}
                    onRemove={onRemovePasskey}
                    loading={loading}
                />

                <SettingWarning message={messages.passkeyMessage} />

                <SettingWarning message={messages.providerMessage} />

                <FormControl fullWidth sx={{ mb: 4 }} error={!!errors.authProviders?.length}>
                    <AuthProviderField
                        connected={authProviders}
                        canRemoveProvider={canRemoveProvider}
                        onRemove={onRemoveProvider}
                    />
                    <FormHelperText sx={{ whiteSpace: "pre-line" }}>
                        {stringListToBulletList(errors.authProviders)}
                    </FormHelperText>
                </FormControl>

                <Box sx={{ display: "flex", justifyContent: "center", mb: 4 }}>
                    <Button type="submit" sx={{ width: 240 }} disabled={loading}>
                        保存
                    </Button>
                </Box>

                <Box sx={{ display: "flex", justifyContent: "center" }}>
                    <Button
                        color="error"
                        variant="outlined"
                        sx={{
                            width: 240,
                            "&:hover": {
                                bgcolor: "error.main",
                                color: "error.contrastText",
                                borderColor: "error.main",
                            },
                        }}
                        onClick={handleDeleteClick}
                    >
                        退会
                    </Button>
                </Box>
            </Box>

            <Dialog
                open={dialogOpen}
                variant="confirm"
                title="退会のご確認"
                description="本当に退会しますか？この操作は取り消せません。"
                onClose={handleDialogClose}
            />
        </>
    );
};
