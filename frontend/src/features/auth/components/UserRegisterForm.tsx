import { Box, FormControlLabel, FormGroup, Typography } from "@mui/material";
import { useState } from "react";

import { Button, Checkbox, Link, TextField } from "@/components/ui";
import { paths } from "@/config/paths";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface UserRegisterFormProps {
    email: string;
    onEmailChange: (v: string) => void;
    adminMailOptIn: boolean;
    onAdminMailOptInChange: (v: boolean) => void;
    onSubmit: () => void;
    loading?: boolean;
}

/**
 * ユーザー新規登録フォーム
 *
 * 運営からのお知らせメールを受け取るかどうかのチェックは、登録のボタンを押せるかどうかに関わらない
 */
export const UserRegisterForm = ({
    email,
    onEmailChange,
    adminMailOptIn,
    onAdminMailOptInChange,
    onSubmit,
    loading = false,
}: UserRegisterFormProps) => {
    const [isChecked, setIsChecked] = useState({ terms: false, privacy: false });
    const { errors } = useErrorMessageStore();

    const handleCheck = (event: React.ChangeEvent<HTMLInputElement>) => {
        const { name, checked } = event.target;
        setIsChecked((prev) => ({
            ...prev,
            [name]: checked,
        }));
    };

    const buttonStyle = {
        width: "240px",
    };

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
                fullWidth
                required
                value={email}
                onChange={(e) => onEmailChange(e.target.value)}
                error={!!errors.email?.length}
                helperText={stringListToBulletList(errors.email)}
                margin="normal"
                slotProps={{
                    inputLabel: { shrink: true },
                    htmlInput: {
                        maxLength: 255,
                    },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                sx={{ mb: 2 }}
            />
            <FormGroup sx={{ mt: 1 }}>
                <FormControlLabel
                    control={<Checkbox name="terms" required checked={isChecked.terms} onChange={handleCheck} />}
                    label={
                        <Box component="span" sx={{ typography: "body2" }}>
                            <Link
                                to={paths.terms}
                                target="_blank"
                                rel="noopener noreferrer"
                                sx={{ typography: "body2" }}
                            >
                                利用規約
                            </Link>
                            に同意します。
                        </Box>
                    }
                />
                <FormControlLabel
                    control={<Checkbox name="privacy" required checked={isChecked.privacy} onChange={handleCheck} />}
                    label={
                        <Box component="span" sx={{ typography: "body2" }}>
                            <Link
                                to={paths.privacy}
                                target="_blank"
                                rel="noopener noreferrer"
                                sx={{ typography: "body2" }}
                            >
                                プライバシーポリシー
                            </Link>
                            に同意します。
                        </Box>
                    }
                />
                <FormControlLabel
                    control={
                        <Checkbox
                            name="adminMailOptIn"
                            checked={adminMailOptIn}
                            onChange={(e) => onAdminMailOptInChange(e.target.checked)}
                        />
                    }
                    label={
                        <Box component="span" sx={{ typography: "body2" }}>
                            運営からのお知らせメールを受け取る
                        </Box>
                    }
                />
                <Typography variant="caption" color="text.secondary" sx={{ display: "block", pl: 4 }}>
                    ※サービス終了などの重要なお知らせは、この設定にかかわらず送信されます。設定はユーザー設定からいつでも変更できます。
                </Typography>
            </FormGroup>
            <Box
                sx={{
                    display: "flex",
                    flexDirection: "column",
                    alignItems: "center",
                    mt: 2,
                }}
            >
                <Button
                    type="submit"
                    sx={{ ...buttonStyle, mb: 2 }}
                    disabled={!(isChecked.terms && isChecked.privacy) || loading}
                >
                    登録
                </Button>
                <Link to={paths.login} variant="body2">
                    アカウントをお持ちの方はこちら
                </Link>
            </Box>
        </Box>
    );
};
