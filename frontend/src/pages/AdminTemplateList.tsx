import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { TemplateListContainer } from "@/features/admin";

export const AdminTemplateList = () => {
    return (
        <Box sx={{ maxWidth: 800, mx: "auto", py: 4 }}>
            <Headline text="メール・お知らせテンプレート" />
            <Box sx={{ mt: 4 }}>
                <TemplateListContainer />
            </Box>
        </Box>
    );
};
