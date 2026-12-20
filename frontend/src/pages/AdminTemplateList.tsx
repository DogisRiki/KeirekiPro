import { Box } from "@mui/material";

import { BackButton, Headline } from "@/components/ui";
import { paths } from "@/config/paths";
import { TemplateListContainer } from "@/features/admin";

/**
 * メール・お知らせテンプレートの一覧の画面
 */
export const AdminTemplateList = () => {
    return (
        <Box sx={{ maxWidth: 800, mx: "auto", py: 4 }}>
            <BackButton fallbackPath={paths.admin.root} />
            <Headline text="メール・お知らせテンプレート" />
            <Box sx={{ mt: 4 }}>
                <TemplateListContainer />
            </Box>
        </Box>
    );
};
