import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { TemplateListContainer } from "@/features/admin";

/**
 * テンプレートの一覧の画面
 */
export const AdminTemplateList = () => {
    return (
        <Box sx={{ maxWidth: 800, mx: "auto", py: 4 }}>
            <Headline text="テンプレート" />
            <Box sx={{ mt: 4 }}>
                <TemplateListContainer />
            </Box>
        </Box>
    );
};
