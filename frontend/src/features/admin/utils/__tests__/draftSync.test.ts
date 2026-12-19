import {
    applyMailBody,
    applyMailSubject,
    applyNoticeBody,
    applyNoticeTitle,
    applyTemplate,
    copyMailToNotice,
    draftFromCancelledAnnouncement,
    initialAnnouncementDraft,
    selectAudienceType,
    selectChannel,
} from "@/features/admin";
import type { AnnouncementDraft } from "@/features/admin";
import type { AnnouncementDetail, AnnouncementTemplate } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 書きかけに部分を重ねる */
const merge = (draft: AnnouncementDraft, partial: Partial<AnnouncementDraft>): AnnouncementDraft => ({
    ...draft,
    ...partial,
});

const template: AnnouncementTemplate = {
    id: "template-1",
    name: "サービス終了",
    subject: "【KeirekiPro】サービス終了のお知らせ",
    body: "{{username}} 様\nサービスを終了します。",
    important: true,
    updatedAt: "2027-03-01T10:00:00+09:00",
};

const cancelled: AnnouncementDetail = {
    id: "announcement-1",
    status: "cancelled",
    channel: "both",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
    audience: {
        type: "selected",
        filterKey: "",
        filterLabel: "",
        filterValue: "",
        filterValueLabel: "",
        selectedUsers: [{ id: "user-1", username: "利用者A", email: "a@example.com" }],
        withdrawnSelectedCount: 1,
    },
    mail: { subject: "メールの件名", body: "メールの本文", important: true },
    notice: { title: "お知らせの題名", body: "お知らせの本文", displayUntil: "2027-04-30" },
    notifyUndeliverable: false,
    scheduledAt: "2027-04-01T09:00:00+09:00",
    createdAt: "2027-03-20T10:00:00+09:00",
    createdBy: { username: "管理者", withdrawn: false },
    startedAt: null,
    finishedAt: null,
    cancelledAt: "2027-03-21T10:00:00+09:00",
    cancelledBy: { username: "管理者", withdrawn: false },
    noticeWithdrawnAt: null,
    noticeWithdrawnBy: null,
    noticeSkippedExpired: false,
    mailCounts: { delivered: 0, failed: 0, pending: 0, unknown: 0, notSent: 0 },
    progress: { done: 0, remaining: 0 },
    readCount: 0,
};

describe("draftSync", () => {
    it("両方で touched が偽の欄だけをメールに合わせる", () => {
        // 両方を選ぶと、書いてあるメールの文をお知らせの欄に入れる
        let draft = merge(initialAnnouncementDraft, { subject: "件名1", body: "本文1" });
        draft = merge(draft, selectChannel(draft, "both"));
        expect(draft).toMatchObject({ channel: "both", noticeTitle: "件名1", noticeBody: "本文1" });

        draft = merge(draft, applyMailSubject(draft, "件名2"));
        draft = merge(draft, applyMailBody(draft, "本文2"));
        expect(draft).toMatchObject({ subject: "件名2", body: "本文2", noticeTitle: "件名2", noticeBody: "本文2" });

        // 自分で書いた題名の欄は、そのあとメールに合わせない。本文の欄は合わせ続ける
        draft = merge(draft, applyNoticeTitle("自分で書いた題名"));
        expect(draft).toMatchObject({
            noticeTitle: "自分で書いた題名",
            noticeTitleTouched: true,
            noticeBodyTouched: false,
        });
        draft = merge(draft, applyMailSubject(draft, "件名3"));
        draft = merge(draft, applyMailBody(draft, "本文3"));
        expect(draft).toMatchObject({ subject: "件名3", noticeTitle: "自分で書いた題名", noticeBody: "本文3" });

        // 自分で書いた本文の欄も、そのあとメールに合わせない
        draft = merge(draft, applyNoticeBody("自分で書いた本文"));
        draft = merge(draft, applyMailBody(draft, "本文4"));
        expect(draft).toMatchObject({ body: "本文4", noticeBody: "自分で書いた本文", noticeBodyTouched: true });

        // 両方でないときは、どの欄もメールに合わせない
        for (const channel of [null, "mail", "notice"] as const) {
            let other = merge(initialAnnouncementDraft, { channel, noticeTitle: "題名", noticeBody: "本文" });
            other = merge(other, applyMailSubject(other, "件名"));
            other = merge(other, applyMailBody(other, "本文X"));
            expect(other).toMatchObject({ subject: "件名", body: "本文X", noticeTitle: "題名", noticeBody: "本文" });
        }
    });

    it("取り消した予約から開いた書きかけを合わせない", () => {
        let draft = merge(initialAnnouncementDraft, draftFromCancelledAnnouncement(cancelled));

        // 文と表示を終える日と重要な連絡と用途を入れ、送る手段と送り先の決め方とチェックは選ばない
        expect(draft).toMatchObject({
            channel: null,
            audienceType: null,
            notifyUndeliverable: false,
            purpose: "SERVICE_END",
            subject: "メールの件名",
            body: "メールの本文",
            important: true,
            noticeTitle: "お知らせの題名",
            noticeBody: "お知らせの本文",
            displayUntil: "2027-04-30",
            noticeTitleTouched: true,
            noticeBodyTouched: true,
            templateId: null,
            sourceAudience: {
                type: "selected",
                selectedUsers: [{ id: "user-1", username: "利用者A", email: "a@example.com" }],
                filterKey: "",
                filterValue: "",
                withdrawnSelectedCount: 1,
            },
        });

        draft = merge(draft, selectChannel(draft, "both"));
        draft = merge(draft, applyMailSubject(draft, "直した件名"));
        draft = merge(draft, applyMailBody(draft, "直した本文"));
        expect(draft).toMatchObject({ noticeTitle: "お知らせの題名", noticeBody: "お知らせの本文" });

        // お知らせを含まない予約では、お知らせの欄に何も入れないので、両方を選ぶとメールに合わせる
        let mailOnly = merge(
            initialAnnouncementDraft,
            draftFromCancelledAnnouncement({ ...cancelled, channel: "mail", notice: null }),
        );
        expect(mailOnly).toMatchObject({
            subject: "メールの件名",
            noticeTitle: "",
            noticeBody: "",
            displayUntil: null,
            noticeTitleTouched: false,
            noticeBodyTouched: false,
        });
        mailOnly = merge(mailOnly, selectChannel(mailOnly, "both"));
        expect(mailOnly).toMatchObject({ noticeTitle: "メールの件名", noticeBody: "メールの本文" });

        // メールを含まない予約では、メールの欄を空にし、重要な連絡にしない
        const noticeOnly = draftFromCancelledAnnouncement({ ...cancelled, channel: "notice", mail: null });
        expect(noticeOnly).toMatchObject({ subject: "", body: "", important: false, noticeTitle: "お知らせの題名" });
    });

    it("テンプレートを選ぶと置き換えて touched を偽に戻す", () => {
        // 送る手段を選んでいないときも、お知らせの欄を置き換える
        let draft = merge(initialAnnouncementDraft, {
            subject: "前の件名",
            body: "前の本文",
            important: false,
            noticeTitle: "自分で書いた題名",
            noticeBody: "自分で書いた本文",
            noticeTitleTouched: true,
            noticeBodyTouched: true,
        });
        draft = merge(draft, applyTemplate(template));
        expect(draft).toMatchObject({
            channel: null,
            templateId: "template-1",
            templateSnapshot: { subject: template.subject, body: template.body, important: true },
            subject: template.subject,
            body: template.body,
            important: true,
            noticeTitle: template.subject,
            noticeBody: template.body,
            noticeTitleTouched: false,
            noticeBodyTouched: false,
        });

        // 両方では、置き換えたあとの欄をふたたびメールに合わせる
        draft = merge(draft, selectChannel(draft, "both"));
        draft = merge(draft, applyMailSubject(draft, "直した件名"));
        expect(draft).toMatchObject({ noticeTitle: "直した件名", noticeBody: template.body });
    });

    it("メールの内容をコピーでお知らせの欄に入れ、touched を変えない", () => {
        let draft = merge(initialAnnouncementDraft, {
            channel: "mail",
            subject: "メールの件名",
            body: "メールの本文",
            noticeTitle: "自分で書いた題名",
            noticeBody: "",
            noticeTitleTouched: true,
            noticeBodyTouched: false,
        });
        draft = merge(draft, copyMailToNotice(draft));
        expect(draft).toMatchObject({
            noticeTitle: "メールの件名",
            noticeBody: "メールの本文",
            noticeTitleTouched: true,
            noticeBodyTouched: false,
        });

        // 両方で、書き換えたあとの欄にコピーしても、そのあとのメールの直しは合わせない
        draft = merge(draft, selectChannel(draft, "both"));
        draft = merge(draft, applyMailSubject(draft, "直した件名"));
        draft = merge(draft, applyMailBody(draft, "直した本文"));
        expect(draft).toMatchObject({ noticeTitle: "メールの件名", noticeBody: "直した本文" });
    });

    it("取り消した予約と同じ決め方を選ぶと利用者か条件を入れ、違う決め方や選んだあとの欄は置き換えない", () => {
        const users = [{ id: "u-1", username: "山本 直樹", email: "naoki@example.com" }];
        const fromSelected = merge(initialAnnouncementDraft, {
            sourceAudience: {
                type: "selected",
                selectedUsers: users,
                filterKey: "",
                filterValue: "",
                withdrawnSelectedCount: 0,
            },
        });
        expect(selectAudienceType(fromSelected, "selected")).toEqual({
            audienceType: "selected",
            selectedUsers: users,
        });
        expect(selectAudienceType(fromSelected, "filter")).toEqual({ audienceType: "filter" });
        expect(selectAudienceType(fromSelected, "all")).toEqual({ audienceType: "all" });
        // もう利用者を選んでいるときは、予約の利用者で置き換えない
        const chosen = merge(fromSelected, {
            selectedUsers: [{ id: "u-2", username: "山口", email: "s@example.com" }],
        });
        expect(selectAudienceType(chosen, "selected")).toEqual({ audienceType: "selected" });

        const fromFilter = merge(initialAnnouncementDraft, {
            sourceAudience: {
                type: "filter",
                selectedUsers: [],
                filterKey: "resume_count",
                filterValue: "has",
                withdrawnSelectedCount: 0,
            },
        });
        expect(selectAudienceType(fromFilter, "filter")).toEqual({
            audienceType: "filter",
            filterKey: "resume_count",
            filterValue: "has",
        });
        expect(selectAudienceType(merge(fromFilter, { filterKey: "other" }), "filter")).toEqual({
            audienceType: "filter",
        });
        // 取り消した予約から開いていない書きかけは、決め方だけを変える
        expect(selectAudienceType(initialAnnouncementDraft, "selected")).toEqual({ audienceType: "selected" });
    });
});
