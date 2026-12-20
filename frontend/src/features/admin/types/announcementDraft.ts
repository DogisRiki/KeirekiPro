import type { AnnouncementAudienceType, AnnouncementChannel } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 選んだ利用者1人。表に出すユーザー名とメールアドレスも持つ */
export type DraftSelectedUser = {
    id: string;
    username: string;
    email: string;
};

/** 選んだテンプレートから入れた件名と本文と重要な連絡の写し。書き換えたかを確かめるために持つ */
export type DraftTemplateSnapshot = {
    subject: string;
    body: string;
    important: boolean;
};

/** 取り消した予約の送り先の決め方。管理者が同じ決め方を選んだときに、利用者か条件を入れる */
export type DraftSourceAudience = {
    type: AnnouncementAudienceType;
    selectedUsers: DraftSelectedUser[];
    filterKey: string;
    filterValue: string;
    /** 選んでいた利用者のうち、退会した人数 */
    withdrawnSelectedCount: number;
};

/** 送る画面の書きかけ */
export type AnnouncementDraft = {
    /** 送る手段。選んでいないときは null */
    channel: AnnouncementChannel | null;
    /** 送り先の決め方。選んでいないときは null */
    audienceType: AnnouncementAudienceType | null;
    selectedUsers: DraftSelectedUser[];
    filterKey: string;
    filterValue: string;
    /** 用途のコード。選んでいないときは空 */
    purpose: string;
    /** メールの件名と本文と、重要な連絡かどうか */
    subject: string;
    body: string;
    important: boolean;
    /** お知らせの題名と本文と、表示を終える日(YYYY-MM-DD) */
    noticeTitle: string;
    noticeBody: string;
    displayUntil: string | null;
    /** 「メールだけ」で、メールを送れない人にお知らせも出すかどうか */
    notifyUndeliverable: boolean;
    /** 今すぐ配信するかどうか。偽のときは scheduledAt に送る日時を持つ */
    sendNow: boolean;
    scheduledAt: string | null;
    /** 選んだテンプレートの ID と、そこから入れた文の写し */
    templateId: string | null;
    templateSnapshot: DraftTemplateSnapshot | null;
    /** 管理者がお知らせの題名と本文の欄に自分で書いたかどうか。真の欄はメールに合わせない */
    noticeTitleTouched: boolean;
    noticeBodyTouched: boolean;
    /** 取り消した予約から開いたときの、その予約の送り先の決め方 */
    sourceAudience: DraftSourceAudience | null;
};
