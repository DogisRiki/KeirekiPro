import CloudDoneIcon from "@mui/icons-material/CloudDone";
import ErrorOutlineOutlinedIcon from "@mui/icons-material/ErrorOutlineOutlined";
import SyncIcon from "@mui/icons-material/Sync";
import { Box, ButtonBase, useTheme } from "@mui/material";
import dayjs from "dayjs";

import type { SaveStatus } from "@/features/resume";
import { getEditScreenColors, getSaveStatus, useResumeStore } from "@/features/resume";

const STATUS_ICONS = {
    saved: CloudDoneIcon,
    saving: SyncIcon,
    incomplete: ErrorOutlineOutlinedIcon,
    failed: ErrorOutlineOutlinedIcon,
} as const satisfies Record<SaveStatus["kind"], unknown>;

const getStatusText = (status: SaveStatus): string => {
    switch (status.kind) {
        case "saved":
            return "保存済み";
        case "saving":
            return "保存中...";
        case "incomplete":
            return `${status.target}は必須項目が未入力のため未保存`;
        case "failed":
            return `${status.target}を保存できませんでした`;
    }
};

const formatLastSaved = (updatedAt: string): string | null => {
    const savedAt = dayjs(updatedAt);
    if (!savedAt.isValid()) return null;
    return `最終保存 ${savedAt.format(savedAt.isSame(dayjs(), "day") ? "HH:mm" : "M/D HH:mm")}`;
};

interface SaveStatusLabelProps {
    layout: "stacked" | "inline";
    onRetry: () => void;
}

export const SaveStatusLabel = ({ layout, onRetry }: SaveStatusLabelProps) => {
    const colors = getEditScreenColors(useTheme());
    const resume = useResumeStore((state) => state.resume);
    const dirtyEntryIds = useResumeStore((state) => state.dirtyEntryIds);
    const savingEntryId = useResumeStore((state) => state.savingEntryId);
    const saveFailures = useResumeStore((state) => state.saveFailures);

    if (!resume) return null;

    const status = getSaveStatus({ resume, dirtyEntryIds, savingEntryId, saveFailures });
    const lastSaved = formatLastSaved(resume.updatedAt);
    const isInline = layout === "inline";
    const Icon = STATUS_ICONS[status.kind];
    const iconColor = {
        saved: colors.success,
        saving: colors.muted,
        incomplete: colors.warning,
        failed: colors.error,
    }[status.kind];
    const isAlert = status.kind === "incomplete" || status.kind === "failed";

    return (
        <Box sx={{ display: "inline-flex", alignItems: "center", gap: "12px" }}>
            <Box role="status" sx={{ display: "inline-flex", alignItems: "center", gap: isInline ? "6px" : "10px" }}>
                <Icon sx={{ fontSize: isInline ? 16 : 22, color: iconColor }} />
                <Box
                    sx={{
                        display: "flex",
                        flexDirection: isInline ? "row" : "column",
                        flexWrap: isInline ? "wrap" : "nowrap",
                        columnGap: "10px",
                        fontSize: isInline ? 12 : 13,
                        lineHeight: "18px",
                    }}
                >
                    <Box component="span" sx={{ fontWeight: 500, color: isAlert ? iconColor : "text.primary" }}>
                        {getStatusText(status)}
                    </Box>
                    {lastSaved && (
                        <Box
                            component="span"
                            sx={{
                                color: colors.muted,
                                whiteSpace: "nowrap",
                                ...(!isInline && { fontSize: 11, lineHeight: "16px" }),
                            }}
                        >
                            {lastSaved}
                        </Box>
                    )}
                </Box>
            </Box>
            {status.kind === "failed" && (
                <ButtonBase
                    onClick={onRetry}
                    sx={{
                        flexShrink: 0,
                        fontFamily: "inherit",
                        fontSize: 13,
                        lineHeight: "24px",
                        fontWeight: 700,
                        color: "primary.main",
                        textDecoration: "underline",
                        "&.Mui-focusVisible": { outline: "2px solid", outlineOffset: 2 },
                    }}
                >
                    再試行
                </ButtonBase>
            )}
        </Box>
    );
};
