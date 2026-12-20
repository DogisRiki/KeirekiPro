import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { AnnouncementComposeContainer } from "@/features/admin";

/**
 * 新規配信の画面
 */
export const AdminAnnouncementNew = () => {
    return (
        <Box sx={{ maxWidth: 760, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.admin.root} />
            <Headline text="新規配信" />
            <Box sx={{ mt: 4 }}>
                <AnnouncementComposeContainer />
            </Box>
        </Box>
    );
};
