import dayjs from "dayjs";
import timezone from "dayjs/plugin/timezone";
import utc from "dayjs/plugin/utc";

import type { AnnouncementDraft } from "@/features/admin/types/announcementDraft";
import type { ReadyAnnouncementDraft } from "@/features/admin/utils/announcementInput";
import type {
    AnnouncementAdmin,
    AnnouncementCatalogResponseFiltersItem,
    AnnouncementChannel,
    AnnouncementMailStatus,
    AnnouncementNotSentReason,
    AnnouncementStatus,
} from "@/lib/api/generated/keirekiProAPI.schemas";

dayjs.extend(utc);
dayjs.extend(timezone);

const TIME_ZONE = "Asia/Tokyo";

export const CHANNEL_OPTIONS: { value: AnnouncementChannel; label: string }[] = [
    { value: "mail", label: "メールのみ" },
    { value: "notice", label: "お知らせのみ" },
    { value: "both", label: "メールとお知らせ" },
];

export const channelLabel = (channel: AnnouncementChannel): string =>
    CHANNEL_OPTIONS.find((option) => option.value === channel)?.label ?? channel;

export const audienceSummary = (
    draft: ReadyAnnouncementDraft,
    filters: AnnouncementCatalogResponseFiltersItem[],
): string => {
    switch (draft.audienceType) {
        case "selected":
            return `ユーザーを指定: ${draft.selectedUsers.length} 人`;
        case "filter": {
            const filter = filters.find((f) => f.key === draft.filterKey);
            if (filter === undefined) return `条件で絞り込み: ${draft.filterKey}`;
            switch (filter.valueType) {
                case "choice": {
                    const choice = filter.choices.find((c) => c.value === draft.filterValue);
                    return `条件で絞り込み: ${filter.label}(${choice?.label ?? draft.filterValue})`;
                }
                case "date":
                    return `条件で絞り込み: ${filter.label}(${dayjs(draft.filterValue).format("YYYY/MM/DD")})`;
                default:
                    return `条件で絞り込み: ${filter.label}`;
            }
        }
        default:
            return "全ユーザー";
    }
};

export const sendAtSummary = (draft: Pick<AnnouncementDraft, "sendNow" | "scheduledAt">): string =>
    draft.sendNow || draft.scheduledAt === null ? "今すぐ配信" : `${formatAdminDateTime(draft.scheduledAt)}(予約)`;

export const isTemplateEdited = (draft: AnnouncementDraft): boolean =>
    draft.templateId !== null &&
    draft.templateSnapshot !== null &&
    (draft.templateSnapshot.subject !== draft.subject ||
        draft.templateSnapshot.body !== draft.body ||
        draft.templateSnapshot.important !== draft.important);

export const STATUS_LABELS: Record<AnnouncementStatus, string> = {
    scheduled: "予約中",
    sending: "配信中",
    sent: "配信済み",
    cancelled: "キャンセル済み",
};

/** 結果待ちの3つは「確認中」にまとめる */
export const MAIL_STATUS_LABELS: Record<AnnouncementMailStatus, string> = {
    queued: "確認中",
    sending: "確認中",
    pending: "確認中",
    delivered: "配信成功",
    failed: "配信失敗",
    unknown: "不明",
    not_sent: "対象外",
};

export const NOT_SENT_REASON_LABELS: Record<AnnouncementNotSentReason, string> = {
    no_verified_email: "メールアドレス未確認",
    opted_out: "メール受信停止中",
    suppressed: "配信不可アドレス",
    withdrawn: "退会済み",
};

export const WITHDRAWN_USER_LABEL = "(退会済み)";

export const adminLabel = (admin: AnnouncementAdmin): string =>
    admin.withdrawn ? WITHDRAWN_USER_LABEL : admin.username;

export const formatAdminDateTime = (value: string): string => dayjs(value).tz(TIME_ZONE).format("YYYY/MM/DD HH:mm");
