import type { AnnouncementDraft } from "@/features/admin";
import type {
    AnnouncementAudienceType,
    AnnouncementChannel,
    AnnouncementDetail,
    AnnouncementTemplate,
} from "@/lib/api/generated/keirekiProAPI.schemas";

/** 新しい書きかけ。送る手段と送り先の決め方を選ばず、今すぐ配信にする */
export const initialAnnouncementDraft: AnnouncementDraft = {
    channel: null,
    audienceType: null,
    selectedUsers: [],
    filterKey: "",
    filterValue: "",
    purpose: "",
    subject: "",
    body: "",
    important: false,
    noticeTitle: "",
    noticeBody: "",
    displayUntil: null,
    notifyUndeliverable: false,
    sendNow: true,
    scheduledAt: null,
    templateId: null,
    templateSnapshot: null,
    noticeTitleTouched: false,
    noticeBodyTouched: false,
    sourceAudience: null,
};

/** 送る手段が「両方」で、まだ自分で書いていないお知らせの欄だけを、メールに合わせる */
const followsMail = (draft: AnnouncementDraft, touched: boolean) => draft.channel === "both" && !touched;

/**
 * 送る手段を選ぶ。「両方」を選んだときは、自分で書いていないお知らせの欄をメールと同じ文にする
 * @returns 書きかけに重ねる欄
 */
export const selectChannel = (draft: AnnouncementDraft, channel: AnnouncementChannel): Partial<AnnouncementDraft> => {
    const next = { ...draft, channel };
    return {
        channel,
        noticeTitle: followsMail(next, draft.noticeTitleTouched) ? draft.subject : draft.noticeTitle,
        noticeBody: followsMail(next, draft.noticeBodyTouched) ? draft.body : draft.noticeBody,
    };
};

/**
 * メールの件名を変える。「両方」で、自分で書いていないお知らせの題名の欄も同じ文にする
 * @returns 書きかけに重ねる欄
 */
export const applyMailSubject = (draft: AnnouncementDraft, subject: string): Partial<AnnouncementDraft> => ({
    subject,
    noticeTitle: followsMail(draft, draft.noticeTitleTouched) ? subject : draft.noticeTitle,
});

/**
 * メールの本文を変える。「両方」で、自分で書いていないお知らせの本文の欄も同じ文にする
 * @returns 書きかけに重ねる欄
 */
export const applyMailBody = (draft: AnnouncementDraft, body: string): Partial<AnnouncementDraft> => ({
    body,
    noticeBody: followsMail(draft, draft.noticeBodyTouched) ? body : draft.noticeBody,
});

/**
 * 管理者がお知らせの題名の欄に書く。そのあと、この欄をメールに合わせない
 * @returns 書きかけに重ねる欄
 */
export const applyNoticeTitle = (noticeTitle: string): Partial<AnnouncementDraft> => ({
    noticeTitle,
    noticeTitleTouched: true,
});

/**
 * 管理者がお知らせの本文の欄に書く。そのあと、この欄をメールに合わせない
 * @returns 書きかけに重ねる欄
 */
export const applyNoticeBody = (noticeBody: string): Partial<AnnouncementDraft> => ({
    noticeBody,
    noticeBodyTouched: true,
});

/**
 * テンプレートを選ぶ。件名と本文と重要な連絡を入れ、お知らせの欄もテンプレートの文で置き換えて、
 * ふたたびメールに合わせる。送る手段を選んでいないときも置き換える
 * @returns 書きかけに重ねる欄
 */
export const applyTemplate = (template: AnnouncementTemplate): Partial<AnnouncementDraft> => ({
    templateId: template.id,
    templateSnapshot: { subject: template.subject, body: template.body, important: template.important },
    subject: template.subject,
    body: template.body,
    important: template.important,
    noticeTitle: template.subject,
    noticeBody: template.body,
    noticeTitleTouched: false,
    noticeBodyTouched: false,
});

/**
 * 「メールの内容をコピー」。メールの件名と本文をお知らせの欄に写し、自分で書いたかどうかは変えない
 * @returns 書きかけに重ねる欄
 */
export const copyMailToNotice = (draft: AnnouncementDraft): Partial<AnnouncementDraft> => ({
    noticeTitle: draft.subject,
    noticeBody: draft.body,
});

/**
 * 送り先の決め方を選ぶ。取り消した予約から開いた書きかけで、予約と同じ決め方を選んだときは、
 * 予約が選んでいた利用者か条件を入れる。管理者がもう選んだ利用者か条件は置き換えない
 * @returns 書きかけに重ねる欄
 */
export const selectAudienceType = (
    draft: AnnouncementDraft,
    audienceType: AnnouncementAudienceType,
): Partial<AnnouncementDraft> => {
    const source = draft.sourceAudience;
    if (source === null || source.type !== audienceType) return { audienceType };
    if (audienceType === "selected" && draft.selectedUsers.length === 0) {
        return { audienceType, selectedUsers: source.selectedUsers };
    }
    if (audienceType === "filter" && draft.filterKey === "") {
        return { audienceType, filterKey: source.filterKey, filterValue: source.filterValue };
    }
    return { audienceType };
};

/**
 * 取り消した予約を書きかけとして開く。文と表示を終える日と重要な連絡と用途を入れ、予約のお知らせの文を入れた欄はメールに合わせない。
 * 送る手段と送り先の決め方とチェックは選ばず、予約の送り先の決め方は別の欄に持つ
 * @returns 書きかけに重ねる欄
 */
export const draftFromCancelledAnnouncement = (detail: AnnouncementDetail): Partial<AnnouncementDraft> => ({
    channel: null,
    audienceType: null,
    notifyUndeliverable: false,
    purpose: detail.purpose.code,
    subject: detail.mail?.subject ?? "",
    body: detail.mail?.body ?? "",
    important: detail.mail?.important ?? false,
    noticeTitle: detail.notice?.title ?? "",
    noticeBody: detail.notice?.body ?? "",
    displayUntil: detail.notice?.displayUntil ?? null,
    templateId: null,
    templateSnapshot: null,
    // 予約のお知らせの文を入れた欄だけを、メールに合わせない。お知らせを含まない予約では欄が空なので合わせる
    noticeTitleTouched: detail.notice !== null,
    noticeBodyTouched: detail.notice !== null,
    sourceAudience: {
        type: detail.audience.type,
        selectedUsers: detail.audience.selectedUsers,
        filterKey: detail.audience.filterKey,
        filterValue: detail.audience.filterValue,
        withdrawnSelectedCount: detail.audience.withdrawnSelectedCount,
    },
});
