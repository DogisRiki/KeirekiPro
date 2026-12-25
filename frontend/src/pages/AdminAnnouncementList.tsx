import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { AnnouncementListContainer } from "@/features/admin";

export const AdminAnnouncementList = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <Headline text="メール・お知らせ配信履歴" />
            <Box sx={{ mt: 4 }}>
                <AnnouncementListContainer />
            </Box>
        </Box>
    );
};
