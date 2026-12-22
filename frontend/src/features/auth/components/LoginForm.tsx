import { Box, Link as MuiLink } from "@mui/material";

import { Button, Link, PasswordTextField, TextField } from "@/components/ui";
import { paths } from "@/config/paths";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface LoginFormProps {
    email: string;
    password: string;
    onEmailChange: (v: string) => void;
    onPasswordChange: (v: string) => void;
    onSubmit: () => void;
    onUseOtherMethods: () => void;
    loading?: boolean;
}

export const LoginForm = ({
    email,
    password,
    onEmailChange,
    onPasswordChange,
    onSubmit,
    onUseOtherMethods,
    loading = false,
}: LoginFormProps) => {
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
                type="email"
                label="メールアドレス"
                variant="standard"
                fullWidth
                margin="normal"
                value={email}
                onChange={(e) => onEmailChange(e.target.value)}
                error={!!errors.email?.length}
                helperText={stringListToBulletList(errors.email)}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                sx={{ mb: 2 }}
            />
            <PasswordTextField
                label="パスワード"
                variant="standard"
                fullWidth
                margin="normal"
                value={password}
                onChange={(e) => onPasswordChange(e.target.value)}
                error={!!errors.password?.length}
                helperText={stringListToBulletList(errors.password)}
                slotProps={{
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
            />
            <Box
                sx={{
                    display: "flex",
                    flexDirection: "column",
                    alignItems: "center",
                    mt: 1,
                }}
            >
                <Link to={paths.password.resetRequest} variant="caption" sx={{ alignSelf: "flex-start", mb: 2 }}>
                    パスワードをお忘れですか？
                </Link>
                <Button type="submit" sx={{ width: "240px", mb: 2 }} disabled={loading}>
                    ログイン
                </Button>
                <MuiLink component="button" type="button" variant="body2" sx={{ mb: 1.5 }} onClick={onUseOtherMethods}>
                    ほかの方法でログイン
                </MuiLink>
                <Link to={paths.register} variant="body2">
                    新規登録はこちら
                </Link>
            </Box>
        </Box>
    );
};
