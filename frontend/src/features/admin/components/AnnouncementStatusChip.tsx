import { Chip, type ChipProps } from "@mui/material";

import { STATUS_LABELS } from "@/features/admin";
import type { AnnouncementProgress, AnnouncementStatus } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 状態ごとの色 */
const STATUS_COLORS: Record<AnnouncementStatus, ChipProps["color"]> = {
    scheduled: "info",
    sending: "warning",
    sent: "success",
    cancelled: "default",
};

interface AnnouncementStatusChipProps {
    status: AnnouncementStatus;
    /** 送っている途中の送信の進み具合。付けると「配信中 820/1,050」の形で出す */
    progress?: AnnouncementProgress | null;
}

/**
 * 送信の状態の札
 */
export const AnnouncementStatusChip = ({ status, progress }: AnnouncementStatusChipProps) => {
    const label =
        status === "sending" && progress
            ? `${STATUS_LABELS.sending} ${progress.done.toLocaleString()}/${(progress.done + progress.remaining).toLocaleString()}`
            : STATUS_LABELS[status];
    return <Chip label={label} size="small" color={STATUS_COLORS[status]} />;
};
