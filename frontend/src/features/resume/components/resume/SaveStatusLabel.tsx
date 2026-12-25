import CloudDoneIcon from "@mui/icons-material/CloudDone";
import EditIcon from "@mui/icons-material/Edit";
import ErrorOutlineOutlinedIcon from "@mui/icons-material/ErrorOutlineOutlined";
import SyncIcon from "@mui/icons-material/Sync";
import { Box, useTheme } from "@mui/material";
import dayjs from "dayjs";

import type { SaveStatus } from "@/features/resume";
import { getEditScreenColors, getSaveStatus, useResumeStore } from "@/features/resume";

const STATUS_LABELS: Record<SaveStatus, string> = {
    saved: "保存済み",
    unsaved: "未保存の変更があります",
    saving: "保存中...",
    incomplete: "必須項目が未入力のため未保存",
    failed: "保存できませんでした",
};

const STATUS_ICONS = {
    saved: CloudDoneIcon,
    unsaved: EditIcon,
    saving: SyncIcon,
    incomplete: ErrorOutlineOutlinedIcon,
    failed: ErrorOutlineOutlinedIcon,
} as const satisfies Record<SaveStatus, unknown>;

const formatLastSaved = (updatedAt: string): string | null => {
    const savedAt = dayjs(updatedAt);
    if (!savedAt.isValid()) return null;
    return `最終保存 ${savedAt.format(savedAt.isSame(dayjs(), "day") ? "HH:mm" : "M/D HH:mm")}`;
};

interface SaveStatusLabelProps {
    /** stacked は状態と最後に保存した時刻を2行に、inline は1行に並べる */
    layout: "stacked" | "inline";
}

export const SaveStatusLabel = ({ layout }: SaveStatusLabelProps) => {
    const colors = getEditScreenColors(useTheme());
    const resume = useResumeStore((state) => state.resume);
    const dirtyEntryIds = useResumeStore((state) => state.dirtyEntryIds);
    const savingEntryId = useResumeStore((state) => state.savingEntryId);
    const saveFailures = useResumeStore((state) => state.saveFailures);

    if (!resume) return null;

    const status = getSaveStatus({ resume, dirtyEntryIds, savingEntryId, saveFailures });
    const lastSaved = formatLastSaved(resume.updatedAt);
    const isInline = layout === "inline";
    const Icon = STATUS_ICONS[status];
    const iconColor = {
        saved: colors.success,
        unsaved: colors.muted,
        saving: colors.muted,
        incomplete: colors.warning,
        failed: colors.error,
    }[status];
    const isAlert = status === "incomplete" || status === "failed";

    return (
        <Box
            role="status"
            sx={{ display: "inline-flex", alignItems: "center", gap: isInline ? "6px" : "10px", whiteSpace: "nowrap" }}
        >
            <Icon sx={{ fontSize: isInline ? 16 : 22, color: iconColor }} />
            <Box
                sx={{
                    display: "flex",
                    flexDirection: isInline ? "row" : "column",
                    columnGap: "10px",
                    fontSize: isInline ? 12 : 13,
                    lineHeight: "18px",
                }}
            >
                <Box component="span" sx={{ fontWeight: 500, color: isAlert ? iconColor : "text.primary" }}>
                    {STATUS_LABELS[status]}
                </Box>
                {lastSaved && (
                    <Box
                        component="span"
                        sx={{ color: colors.muted, ...(!isInline && { fontSize: 11, lineHeight: "16px" }) }}
                    >
                        {lastSaved}
                    </Box>
                )}
            </Box>
        </Box>
    );
};
