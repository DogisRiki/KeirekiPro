import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { AdminRoleChangeListContainer } from "@/features/admin";

export const AdminRoleChangeList = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.admin.root} />
            <Headline text="権限変更履歴" />
            <Box sx={{ mt: 4 }}>
                <AdminRoleChangeListContainer />
            </Box>
        </Box>
    );
};
