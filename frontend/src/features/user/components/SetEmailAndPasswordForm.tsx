import { Box } from "@mui/material";

import { Button, PasswordTextField, TextField } from "@/components/ui";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface SetEmailAndPasswordFormProps {
    showEmailField: boolean;
    showCurrentPasswordField?: boolean;
    email: string;
    currentPassword?: string;
    password: string;
    confirmPassword: string;
    onEmailChange: (v: string) => void;
    onCurrentPasswordChange?: (v: string) => void;
    onPasswordChange: (v: string) => void;
    onConfirmPasswordChange: (v: string) => void;
    onSubmit: () => void;
    loading?: boolean;
}

/**
 * メールアドレス+パスワード設定フォーム
 */
export const SetEmailAndPasswordForm = ({
    showEmailField,
    showCurrentPasswordField = false,
    email,
    currentPassword = "",
    password,
    confirmPassword,
    onEmailChange,
    onCurrentPasswordChange,
    onPasswordChange,
    onConfirmPasswordChange,
    onSubmit,
    loading = false,
}: SetEmailAndPasswordFormProps) => {
    const { errors } = useErrorMessageStore();

    return (
        <Box
            component="form"
            sx={{ display: "flex", flexDirection: "column", justifyContent: "center" }}
            onSubmit={(e) => {
                e.preventDefault();
                onSubmit();
            }}
        >
            {showEmailField && (
                <TextField
                    type="email"
                    label="メールアドレス"
                    fullWidth
                    required
                    value={email}
                    onChange={(e) => onEmailChange(e.target.value)}
                    error={!!errors.email?.length}
                    helperText={stringListToBulletList(errors.email)}
                    slotProps={{
                        inputLabel: { shrink: true },
                        htmlInput: {
                            maxLength: 255,
                        },
                        formHelperText: { sx: { whiteSpace: "pre-line" } },
                    }}
                    margin="normal"
                    sx={{ mb: 4 }}
                />
            )}
            {showCurrentPasswordField && (
                <PasswordTextField
                    label="現在のパスワード"
                    fullWidth
                    required
                    value={currentPassword}
                    onChange={(e) => onCurrentPasswordChange?.(e.target.value)}
                    error={!!errors.currentPassword?.length}
                    helperText={stringListToBulletList(errors.currentPassword)}
                    slotProps={{
                        formHelperText: { sx: { whiteSpace: "pre-line" } },
                    }}
                    margin="normal"
                    sx={{ mb: 4 }}
                />
            )}
            <PasswordTextField
                label="パスワード"
                fullWidth
                required
                value={password}
                onChange={(e) => onPasswordChange(e.target.value)}
                error={!!errors.password?.length}
                helperText={stringListToBulletList(errors.password)}
                slotProps={{
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                margin="normal"
                sx={{ mb: 4 }}
            />
            <PasswordTextField
                label="パスワード（確認）"
                fullWidth
                required
                value={confirmPassword}
                onChange={(e) => onConfirmPasswordChange(e.target.value)}
                error={!!errors.confirmPassword?.length}
                helperText={stringListToBulletList(errors.confirmPassword)}
                slotProps={{
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                margin="normal"
                sx={{ mb: 4 }}
            />
            <Button type="submit" sx={{ width: 240, mx: "auto" }} disabled={loading}>
                設定
            </Button>
        </Box>
    );
};
