import { Typography } from "@mui/material";

import { UserRegisterContainer } from "@/features/auth";

/**
 * ユーザー登録画面
 */
export const Register = () => {
    return (
        <>
            <Typography variant="h5" gutterBottom>
                新規登録
            </Typography>
            <UserRegisterContainer />
        </>
    );
};
