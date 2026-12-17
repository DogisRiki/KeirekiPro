import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { NoticeDetailContainer } from "@/features/notice";

/**
 * お知らせを開いた画面
 */
export const NoticeDetail = () => {
    return (
        <Box sx={{ maxWidth: 900, mx: "auto", py: 4 }}>
            <Headline text="お知らせ" />
            <Box sx={{ mt: 4 }}>
                <NoticeDetailContainer />
            </Box>
        </Box>
    );
};
