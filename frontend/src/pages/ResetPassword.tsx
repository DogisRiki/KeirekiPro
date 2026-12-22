import { Typography } from "@mui/material";

import { ResetPasswordContainer } from "@/features/auth";

export const ResetPassword = () => {
    return (
        <>
            <Typography variant="h5" gutterBottom sx={{ mb: 4 }}>
                パスワード再設定
            </Typography>
            <Typography variant="body1" gutterBottom sx={{ mb: 4 }}>
                新しいパスワードを設定してください。
            </Typography>
            <ResetPasswordContainer />
        </>
    );
};
