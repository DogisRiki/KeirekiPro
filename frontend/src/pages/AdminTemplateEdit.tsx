import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { TemplateEditContainer } from "@/features/admin";

/**
 * テンプレートの作成と編集の画面
 */
export const AdminTemplateEdit = () => {
    return (
        <Box sx={{ maxWidth: 800, mx: "auto", py: 4 }}>
            <Headline text="テンプレート" />
            <Box sx={{ mt: 4 }}>
                <TemplateEditContainer />
            </Box>
        </Box>
    );
};
