import ArrowBackIcon from "@mui/icons-material/ArrowBack";
import { Box, Button } from "@mui/material";

import { useGoBack } from "@/hooks";

interface BackButtonProps {
    /** アプリの中に1つ前の画面が無いときに移る先 */
    fallbackPath: string;
}

/**
 * 画面の左上に置く「戻る」のボタン
 */
export const BackButton = ({ fallbackPath }: BackButtonProps) => {
    const goBack = useGoBack(fallbackPath);

    return (
        <Box sx={{ display: "flex", mb: 1 }}>
            <Button
                variant="text"
                startIcon={<ArrowBackIcon />}
                onClick={goBack}
                sx={{ ml: -1, textTransform: "none" }}
            >
                戻る
            </Button>
        </Box>
    );
};
