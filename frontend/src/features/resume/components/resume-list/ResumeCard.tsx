import { alpha, Box, Typography, useTheme } from "@mui/material";
import { styled } from "@mui/material/styles";

import { getEditScreenColors, ResumeCardMenu } from "@/features/resume";
import { formatDateJa } from "@/utils";

interface resumeCardProps {
    resumeId: string;
    resumeName: string;
    updatedAt: string;
    missingExportItemCount: number;
    onClick?: () => void;
}

/**
 * 行数で切るには -webkit-box-orient が要る。型では廃止の扱いなので、オブジェクトの形では書けない
 */
const ClampedName = styled("h2")`
    margin: 0;
    overflow: hidden;
    overflow-wrap: anywhere;
    display: -webkit-box;
    -webkit-box-orient: vertical;
`;

const ExportStatusLabel = ({ missingItemCount }: { missingItemCount: number }) => {
    const theme = useTheme();
    const isDark = theme.palette.mode === "dark";
    const isReady = missingItemCount === 0;
    const { success } = getEditScreenColors(theme);

    return (
        <Box
            component="span"
            sx={{
                px: 1.25,
                borderRadius: "11px",
                fontSize: 11,
                lineHeight: "22px",
                fontWeight: 500,
                ...(isReady
                    ? // 明るいテーマの success は、薄い緑の背景の上では明暗の差が足りない
                      { bgcolor: alpha(success, isDark ? 0.16 : 0.12), color: isDark ? success : "#1b5e20" }
                    : {
                          bgcolor: isDark ? alpha("#fff", 0.1) : alpha(theme.palette.primary.main, 0.08),
                          color: isDark ? "text.primary" : "primary.main",
                      }),
            }}
        >
            {isReady ? "エクスポート可能" : `あと${missingItemCount}項目`}
        </Box>
    );
};

export const ResumeCard = ({ resumeId, resumeName, updatedAt, missingExportItemCount, onClick }: resumeCardProps) => {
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
                    WebkitLineClamp: { xs: 3, sm: 4 },
                }}
            >
                {resumeName}
            </ClampedName>
            <Box sx={{ display: "flex", mt: "auto", pt: 1 }}>
                <ExportStatusLabel missingItemCount={missingExportItemCount} />
            </Box>
            <Box
                sx={{
                    display: "flex",
                    justifyContent: "space-between",
                    alignItems: "flex-end",
                    mt: 1,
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
