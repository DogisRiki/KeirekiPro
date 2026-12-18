import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { AnnouncementDetailContainer } from "@/features/admin";

/**
 * 配信詳細の画面
 */
export const AdminAnnouncementDetail = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <Headline text="配信詳細" />
            <Box sx={{ mt: 4 }}>
                <AnnouncementDetailContainer />
            </Box>
        </Box>
    );
};
