import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { AdminListContainer } from "@/features/admin";

export const AdminList = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.admin.root} />
            <Headline text="管理者一覧" />
            <Box sx={{ mt: 4 }}>
                <AdminListContainer />
            </Box>
        </Box>
    );
};
