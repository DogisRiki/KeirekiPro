import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { AnnouncementListContainer } from "@/features/admin";

/**
 * メール・お知らせ配信履歴の画面
 */
export const AdminAnnouncementList = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.admin.root} />
            <Headline text="メール・お知らせ配信履歴" />
            <Box sx={{ mt: 4 }}>
                <AnnouncementListContainer />
            </Box>
        </Box>
    );
};
