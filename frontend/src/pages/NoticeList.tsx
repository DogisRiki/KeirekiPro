import { Box } from "@mui/material";

import { Headline } from "@/components/ui";
import { NoticeListContainer } from "@/features/notice";

/**
 * お知らせの一覧の画面
 */
export const NoticeList = () => {
    return (
        <Box sx={{ maxWidth: 900, mx: "auto", py: 4 }}>
            <Headline text="お知らせ" />
            <Box sx={{ mt: 4 }}>
                <NoticeListContainer />
            </Box>
        </Box>
    );
};
