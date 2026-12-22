import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { SettingUserContainer } from "@/features/user";

export const SettingUser = () => {
    return (
        <Box sx={{ maxWidth: 600, mx: "auto", py: 4 }}>
            <Headline text="ユーザー設定" />
            <SettingUserContainer />
        </Box>
    );
};
