import { Box, Typography } from "@mui/material";

import { Button } from "@/components/ui";

export const ServerError = () => {
    return (
        <Box
            sx={{
                display: "flex",
                flexDirection: "column",
                alignItems: "center",
                justifyContent: "center",
                height: "100vh",
                textAlign: "center",
            }}
        >
            <Typography variant="h4" gutterBottom>
                サーバーで問題が発生しました
            </Typography>
            <Typography variant="body1" sx={{ mb: 4 }}>
                大変恐れ入りますが、時間を置いて再度お試しください。
            </Typography>
            <Button
                onClick={() => {
                    window.history.back();
                }}
            >
                再読み込み
            </Button>
        </Box>
    );
};
