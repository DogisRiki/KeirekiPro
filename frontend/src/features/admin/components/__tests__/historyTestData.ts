import type {
    AnnouncementDetail,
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

/** 送った記録の中身(条件で絞り込んだ、メールとお知らせの、送り終えた送信)を作る */
export const detail = (overrides: Partial<AnnouncementDetail> = {}): AnnouncementDetail => ({
    id: "ann-1",
    status: "sent",
    channel: "both",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
    audience: {
        type: "filter",
        filterKey: "registered_before",
        filterLabel: "登録日",
        filterValue: "2027-01-01",
        filterValueLabel: "2027/01/01 より前",
        selectedUsers: [],
        withdrawnSelectedCount: 0,
    },
    mail: { subject: "メールの件名", body: "{{ユーザー名}} 様\nメールの本文", important: true },
    notice: { title: "お知らせのタイトル", body: "{{ユーザー名}} 様\nお知らせの本文", displayUntil: "2027-06-30" },
    notifyUndeliverable: false,
    scheduledAt: "2027-03-31T01:00:00Z",
    createdAt: "2027-03-20T06:02:00Z",
    createdBy: { username: "管理者 A", withdrawn: false },
    startedAt: "2027-03-31T01:01:00Z",
    finishedAt: "2027-03-31T01:30:00Z",
    cancelledAt: null,
    cancelledBy: null,
    noticeWithdrawnAt: null,
    noticeWithdrawnBy: null,
    noticeSkippedExpired: false,
    mailCounts: { delivered: 1012, failed: 31, pending: 5, unknown: 2, notSent: 190 },
    progress: { done: 1240, remaining: 0 },
    readCount: 684,
    ...overrides,
});

/** 予約中の送信の中身 */
export const scheduledDetail = (overrides: Partial<AnnouncementDetail> = {}): AnnouncementDetail =>
    detail({
        status: "scheduled",
        startedAt: null,
        finishedAt: null,
        mailCounts: { delivered: 0, failed: 0, pending: 0, unknown: 0, notSent: 0 },
        progress: { done: 0, remaining: 0 },
        readCount: 0,
        ...overrides,
    });
