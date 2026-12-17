import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { AnnouncementListContainer } from "@/features/admin";

/**
 * 配信履歴の画面
 */
export const AdminAnnouncementList = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <Headline text="配信履歴" />
            <Box sx={{ mt: 4 }}>
                <AnnouncementListContainer />
            </Box>
        </Box>
    );
};
