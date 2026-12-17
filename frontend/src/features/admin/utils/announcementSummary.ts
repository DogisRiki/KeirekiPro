import dayjs from "dayjs";
import timezone from "dayjs/plugin/timezone";
import utc from "dayjs/plugin/utc";

import type { AnnouncementDraft } from "@/features/admin/types/announcementDraft";
import type { ReadyAnnouncementDraft } from "@/features/admin/utils/announcementInput";
import type {
    AnnouncementCatalogResponseFiltersItem,
    AnnouncementChannel,
} from "@/lib/api/generated/keirekiProAPI.schemas";

dayjs.extend(utc);
dayjs.extend(timezone);

/** 送る日時を出す時間帯 */
const TIME_ZONE = "Asia/Tokyo";

/** 送る手段の選択肢 */
export const CHANNEL_OPTIONS: { value: AnnouncementChannel; label: string }[] = [
    { value: "mail", label: "メールのみ" },
    { value: "notice", label: "お知らせのみ" },
    { value: "both", label: "メールとお知らせ" },
];

/**
 * 送る手段の名前
 * @param channel 送る手段
 */
export const channelLabel = (channel: AnnouncementChannel): string =>
    CHANNEL_OPTIONS.find((option) => option.value === channel)?.label ?? channel;

/**
 * 送り先の決め方を、確認する画面に出す文にする
 * @param draft 送る手段と送り先の決め方を選んだ書きかけ
 * @param filters カタログの絞り込みの条件
 */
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

/**
 * 送る日時を、確認する画面に出す文にする
 * @param draft 書きかけ
 */
export const sendAtSummary = (draft: Pick<AnnouncementDraft, "sendNow" | "scheduledAt">): string =>
    draft.sendNow || draft.scheduledAt === null
        ? "今すぐ配信"
        : `${dayjs(draft.scheduledAt).tz(TIME_ZONE).format("YYYY/MM/DD HH:mm")}(予約)`;

/**
 * テンプレートから入れた件名か本文か重要な連絡を、管理者が書き換えたかどうか
 * @param draft 書きかけ
 */
export const isTemplateEdited = (draft: AnnouncementDraft): boolean =>
    draft.templateId !== null &&
    draft.templateSnapshot !== null &&
    (draft.templateSnapshot.subject !== draft.subject ||
        draft.templateSnapshot.body !== draft.body ||
        draft.templateSnapshot.important !== draft.important);
