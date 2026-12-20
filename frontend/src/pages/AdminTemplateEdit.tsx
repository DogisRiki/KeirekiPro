import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { TemplateEditContainer } from "@/features/admin";

/**
 * テンプレートの作成と編集の画面
 */
export const AdminTemplateEdit = () => {
    return (
        <Box sx={{ maxWidth: 800, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.admin.root} />
            <Headline text="メール・お知らせテンプレート" />
            <Box sx={{ mt: 4 }}>
                <TemplateEditContainer />
            </Box>
        </Box>
    );
};
