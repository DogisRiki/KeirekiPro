import { Box, FormControl, FormHelperText, useMediaQuery, type Theme } from "@mui/material";

import { Button, TextField } from "@/components/ui";
import {
    getAwaitingEmail,
    ProfileImageField,
    SettingButton,
    SettingNote,
    useSendEmailVerification,
} from "@/features/user";
import { useErrorMessageStore } from "@/stores";
import type { User } from "@/types";
import { stringListToBulletList } from "@/utils";

export interface ProfileSettingsProps {
    user: User;
    username: string;
    onUsernameChange: (username: string) => void;
    profileImageUrl: string | null;
    onProfileImageChange: (file: File | null) => void;
    onSetEmail: () => void;
    onSave: () => void;
    loading: boolean;
}

const getEmailLabel = (awaiting: boolean, email: string | null): string => {
    if (awaiting) return "メールアドレス（確認待ち）";
    return email ? "メールアドレス（変更できません）" : "メールアドレス";
};

export const ProfileSettings = ({
    user,
    username,
    onUsernameChange,
    profileImageUrl,
    onProfileImageChange,
    onSetEmail,
    onSave,
    loading,
}: ProfileSettingsProps) => {
    const { errors } = useErrorMessageStore();
    const sendEmailVerificationMutation = useSendEmailVerification();
    const isWide = useMediaQuery<Theme>((theme) => theme.breakpoints.up("md"));

    const awaitingEmail = getAwaitingEmail(user);
    const canSetEmail = !user.email;
    // 狭い画面では、確認待ちのボタンが欄の中に収まらないので、欄の下に置く
    const buttonsInField = isWide || !awaitingEmail;

    const emailButtons = (
        <>
            {awaitingEmail && (
                <SettingButton
                    onClick={() => sendEmailVerificationMutation.mutate()}
                    disabled={sendEmailVerificationMutation.isPending}
                >
                    確認メールを送る
                </SettingButton>
            )}
            {canSetEmail && (
                <SettingButton
                    aria-label={awaitingEmail ? "メールアドレスを変更する" : "メールアドレスを設定する"}
                    onClick={onSetEmail}
                >
                    {awaitingEmail ? "変更" : "設定"}
                </SettingButton>
            )}
        </>
    );

    const emailHelperText = errors.email?.length
        ? stringListToBulletList(errors.email)
        : awaitingEmail && <SettingNote>確認メールのリンクを開くと完了します</SettingNote>;

    return (
        <Box
            component="form"
            onSubmit={(e) => {
                e.preventDefault();
                onSave();
            }}
            sx={{ p: 3, maxWidth: 600, mx: "auto", display: "flex", flexDirection: "column", gap: 2.5 }}
        >
            <FormControl fullWidth error={!!errors.profileImage?.length}>
                <ProfileImageField currentImage={profileImageUrl} onChange={onProfileImageChange} />
                {!!errors.profileImage?.length && (
                    <FormHelperText sx={{ whiteSpace: "pre-line" }}>
                        {stringListToBulletList(errors.profileImage)}
                    </FormHelperText>
                )}
            </FormControl>

            <TextField
                label="ユーザー名"
                fullWidth
                required
                value={username}
                onChange={(e) => onUsernameChange(e.target.value)}
                error={!!errors.username?.length}
                helperText={stringListToBulletList(errors.username)}
                slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
            />

            <Box>
                <TextField
                    label={getEmailLabel(awaitingEmail !== null, user.email)}
                    value={awaitingEmail ?? user.email ?? "未設定"}
                    fullWidth
                    disabled
                    error={!!errors.email?.length}
                    helperText={emailHelperText}
                    slotProps={{
                        formHelperText: {
                            sx: {
                                mx: 0,
                                whiteSpace: "pre-line",
                                "&.Mui-disabled:not(.Mui-error)": { color: "text.primary" },
                            },
                        },
                        input: {
                            endAdornment: buttonsInField && <Box sx={{ display: "flex", gap: 1 }}>{emailButtons}</Box>,
                        },
                    }}
                />
                {!buttonsInField && <Box sx={{ display: "flex", gap: 1, mt: 1 }}>{emailButtons}</Box>}
            </Box>

            <Button type="submit" sx={{ width: 240, mx: "auto" }} disabled={loading}>
                保存
            </Button>
        </Box>
    );
};
