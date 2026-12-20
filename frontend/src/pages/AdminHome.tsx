import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { AdminMenuContainer } from "@/features/admin";

/**
 * 管理の画面。メニューの「管理」を押すと開く
 */
export const AdminHome = () => {
    return (
        <Box sx={{ maxWidth: 800, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.resume.list} />
            <Headline text="管理" />
            <Box sx={{ mt: 4 }}>
                <AdminMenuContainer />
            </Box>
        </Box>
    );
};
