import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { AdminAddContainer } from "@/features/admin";

export const AdminNew = () => {
    return (
        <Box sx={{ maxWidth: 1200, mx: "auto", py: 4 }}>
            <Headline text="管理者を追加" />
            <Box sx={{ mt: 4 }}>
                <AdminAddContainer />
            </Box>
        </Box>
    );
};
