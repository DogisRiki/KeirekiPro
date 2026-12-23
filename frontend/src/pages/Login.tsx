import { Typography } from "@mui/material";

import { env } from "@/config/env";
import { LoginContainer } from "@/features/auth";
import { PublicNoticeList } from "@/features/notice";

export const Login = () => {
    return (
        <>
            <Typography variant="h5" gutterBottom>
                {env.APP_NAME}
            </Typography>
            {/* 「全員」宛てのお知らせ。無いときは何も出さない */}
            <PublicNoticeList sx={{ my: 2 }} />
            <div style={{ display: "none" }}>
                <LoginContainer />
            </div>
        </>
    );
};
