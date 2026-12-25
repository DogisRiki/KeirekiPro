import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { TemplateEditContainer } from "@/features/admin";

export const AdminTemplateEdit = () => {
    return (
        <Box sx={{ maxWidth: 800, mx: "auto", py: 4 }}>
            <Headline text="メール・お知らせテンプレート" />
            <Box sx={{ mt: 4 }}>
                <TemplateEditContainer />
            </Box>
        </Box>
    );
};
