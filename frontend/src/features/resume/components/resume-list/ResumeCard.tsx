import { Box, Typography } from "@mui/material";
import { styled } from "@mui/material/styles";

import { ResumeCardMenu } from "@/features/resume";
import { formatDateJa } from "@/utils";

interface resumeCardProps {
    resumeId: string;
    resumeName: string;
    updatedAt: string;
    onClick?: () => void;
}

/**
 * 決めた行数を超えた分を「…」にする名前
 * 行数で切るには -webkit-box-orient が要る。型では廃止の扱いなので、オブジェクトの形では書けない
 */
const ClampedName = styled("h2")`
    margin: 0;
    overflow: hidden;
    overflow-wrap: anywhere;
    display: -webkit-box;
    -webkit-box-orient: vertical;
`;

export const ResumeCard = ({ resumeId, resumeName, updatedAt, onClick }: resumeCardProps) => {
    return (
        <Box
            // ResumeCardMenu が、このクラスのホバーとフォーカスを見て操作の列を出す
            className="resume-card"
            onClick={onClick}
            sx={(theme) => ({
                position: "relative",
                aspectRatio: "210 / 290",
                display: "flex",
                flexDirection: "column",
                p: { xs: "16px 14px 6px", sm: "22px 18px 8px" },
                cursor: "pointer",
                bgcolor: "background.paper",
                border: 1,
                borderColor: "divider",
                boxShadow: `0 1px 3px rgba(0, 0, 0, ${theme.palette.mode === "dark" ? 0.3 : 0.12})`,
                transition: "transform 0.2s ease-out, box-shadow 0.2s ease-out",
                // タッチの端末では、押したあとも浮いたまま残るので、マウスを使える端末だけにする
                "@media (hover: hover)": {
                    "&:is(:hover, :has(:focus-visible))": {
                        // 操作の列を、隣と下のカードより手前に出す
                        zIndex: 1,
                        transform: "translateY(-4px)",
                        boxShadow: `0 10px 22px rgba(0, 0, 0, ${theme.palette.mode === "dark" ? 0.55 : 0.24})`,
                    },
                },
            })}
        >
            <Typography
                variant="caption"
                color="textSecondary"
                sx={{ textAlign: "center", pb: 1.25, mb: 2, borderBottom: 1, borderColor: "primary.main" }}
            >
                職務経歴書
            </Typography>
            <ClampedName
                sx={{
                    typography: "body1",
                    fontSize: { xs: 15, sm: 16 },
                    fontWeight: "bold",
                    lineHeight: 1.6,
                    WebkitLineClamp: { xs: 4, sm: 5 },
                }}
            >
                {resumeName}
            </ClampedName>
            <Box
                sx={{
                    display: "flex",
                    justifyContent: "space-between",
                    alignItems: "flex-end",
                    mt: "auto",
                    mr: -1.25,
                }}
            >
                <Typography variant="caption" color="textSecondary" sx={{ mb: 0.75 }}>
                    更新
                    <br />
                    {formatDateJa(updatedAt)}
                </Typography>
                <ResumeCardMenu resumeId={resumeId} resumeName={resumeName} />
            </Box>
        </Box>
    );
};
