import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { AdminAddContainer } from "@/features/admin";

export const AdminNew = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.admin.root} />
            <Headline text="管理者を追加" />
            <Box sx={{ mt: 4 }}>
                <AdminAddContainer />
            </Box>
        </Box>
    );
};
