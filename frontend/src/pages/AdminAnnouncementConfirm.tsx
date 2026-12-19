import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { AnnouncementConfirmContainer } from "@/features/admin";

/**
 * 配信内容の確認の画面
 */
export const AdminAnnouncementConfirm = () => {
    return (
        <Box sx={{ maxWidth: 760, mx: "auto", py: 4 }}>
            <Headline text="配信内容の確認" />
            <Box sx={{ mt: 4 }}>
                <AnnouncementConfirmContainer />
            </Box>
        </Box>
    );
};
