import type {
    AnnouncementRecipientListResponseItemsItem,
    AnnouncementSummary,
} from "@/lib/api/generated/keirekiProAPI.schemas";

/** 送った記録の一覧の1行を作る */
export const summary = (overrides: Partial<AnnouncementSummary> = {}): AnnouncementSummary => ({
    id: "ann-1",
    status: "sent",
    scheduledAt: "2027-02-10T03:00:00Z",
    startedAt: "2027-02-10T03:30:00Z",
    title: "【KeirekiPro】サービス終了のお知らせ",
    channel: "both",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
    createdBy: { username: "管理者 A", withdrawn: false },
    progress: null,
    ...overrides,
});

/** 宛先の表の1行を作る */
export const recipient = (
    overrides: Partial<AnnouncementRecipientListResponseItemsItem> = {},
): AnnouncementRecipientListResponseItemsItem => ({
    username: "山田 太郎",
    email: "taro@example.com",
    withdrawn: false,
    mailStatus: "delivered",
    notSentReason: null,
    ...overrides,
});
