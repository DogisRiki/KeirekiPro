import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { AdminRoleChangeListContainer } from "@/features/admin";

export const AdminRoleChangeList = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <Headline text="権限変更履歴" />
            <Box sx={{ mt: 4 }}>
                <AdminRoleChangeListContainer />
            </Box>
        </Box>
    );
};
