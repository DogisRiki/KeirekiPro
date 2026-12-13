import { Box } from "@mui/material";

import { Button, PasswordTextField, TextField } from "@/components/ui";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface CompleteRegistrationFormProps {
    username: string;
    password: string;
    confirmPassword: string;
    onUsernameChange: (v: string) => void;
    onPasswordChange: (v: string) => void;
    onConfirmPasswordChange: (v: string) => void;
    onSubmit: () => void;
    loading?: boolean;
}

/**
 * 新規登録の仕上げフォーム
 */
export const CompleteRegistrationForm = ({
    username,
    password,
    confirmPassword,
    onUsernameChange,
    onPasswordChange,
    onConfirmPasswordChange,
    onSubmit,
    loading = false,
}: CompleteRegistrationFormProps) => {
    const { errors } = useErrorMessageStore();

    return (
        <Box
            component="form"
            onSubmit={(e) => {
                e.preventDefault();
                onSubmit();
            }}
        >
            <TextField
                label="ユーザー名"
                fullWidth
                required
                value={username}
                onChange={(e) => onUsernameChange(e.target.value)}
                error={!!errors.username?.length}
                helperText={stringListToBulletList(errors.username)}
                margin="normal"
                slotProps={{
                    inputLabel: { shrink: true },
                    htmlInput: {
                        maxLength: 50,
                    },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
            />
            <PasswordTextField
                label="パスワード"
                fullWidth
                required
                value={password}
                onChange={(e) => onPasswordChange(e.target.value)}
                error={!!errors.password?.length}
                helperText={stringListToBulletList(errors.password)}
                margin="normal"
                slotProps={{
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
            />
            <PasswordTextField
                label="パスワード（確認）"
                fullWidth
                required
                value={confirmPassword}
                onChange={(e) => onConfirmPasswordChange(e.target.value)}
                error={!!errors.confirmPassword?.length}
                helperText={stringListToBulletList(errors.confirmPassword)}
                margin="normal"
                slotProps={{
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
            />
            <Button type="submit" sx={{ width: "240px", mt: 2 }} disabled={loading}>
                登録
            </Button>
        </Box>
    );
};
