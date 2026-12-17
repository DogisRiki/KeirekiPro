import { act } from "@testing-library/react";

import { initialAnnouncementDraft, useAnnouncementDraftStore } from "@/features/admin";
import type { AnnouncementTemplate } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useUserAuthStore } from "@/stores";
import { resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const template: AnnouncementTemplate = {
    id: "template-1",
    name: "サービス終了",
    subject: "テンプレートの件名",
    body: "テンプレートの本文",
    important: true,
    updatedAt: "2027-03-01T10:00:00+09:00",
};

const draft = () => useAnnouncementDraftStore.getState().draft;
const actions = () => useAnnouncementDraftStore.getState();

// 読み込んだ直後の書きかけ。テストが書き換える前に取っておく
const draftAtLoad = useAnnouncementDraftStore.getState().draft;

describe("useAnnouncementDraftStore", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        actions().resetDraft();
    });

    it("新しい書きかけは、送る手段と送り先の決め方を選ばず、今すぐ配信にする", () => {
        expect(draftAtLoad).toEqual(initialAnnouncementDraft);
        expect(draft()).toEqual(initialAnnouncementDraft);
        expect(draft()).toMatchObject({
            channel: null,
            audienceType: null,
            purpose: "",
            sendNow: true,
            scheduledAt: null,
            notifyUndeliverable: false,
            noticeTitleTouched: false,
            noticeBodyTouched: false,
        });
    });

    it("欄を書き換えると、お知らせの欄をメールに合わせる判定のとおりに書きかけを直す", () => {
        actions().selectChannel("both");
        actions().setMailSubject("件名");
        actions().setMailBody("本文");
        expect(draft()).toMatchObject({ noticeTitle: "件名", noticeBody: "本文" });

        actions().setNoticeTitle("題名");
        actions().setMailSubject("件名2");
        expect(draft()).toMatchObject({ subject: "件名2", noticeTitle: "題名", noticeTitleTouched: true });

        actions().copyMailToNotice();
        expect(draft()).toMatchObject({ noticeTitle: "件名2", noticeTitleTouched: true });

        actions().applyTemplate(template);
        expect(draft()).toMatchObject({
            templateId: "template-1",
            subject: "テンプレートの件名",
            noticeTitle: "テンプレートの件名",
            noticeTitleTouched: false,
        });

        actions().setNoticeBody("自分で書いた本文");
        expect(draft()).toMatchObject({ noticeBody: "自分で書いた本文", noticeBodyTouched: true });
    });

    it("ほかの欄はそのまま書き換え、resetDraft で新しい書きかけに戻す", () => {
        actions().updateDraft({ audienceType: "filter", filterKey: "NOT_LOGGED_IN_SINCE", filterValue: "2027-01-01" });
        actions().updateDraft({ sendNow: false, scheduledAt: "2027-04-01T09:00:00+09:00", important: true });
        expect(draft()).toMatchObject({
            audienceType: "filter",
            filterKey: "NOT_LOGGED_IN_SINCE",
            filterValue: "2027-01-01",
            sendNow: false,
            scheduledAt: "2027-04-01T09:00:00+09:00",
            important: true,
        });

        // replaceDraft は、新しい書きかけに渡した欄を重ねたものに置き換える
        actions().replaceDraft({ purpose: "SERVICE_END", noticeTitleTouched: true });
        expect(draft()).toEqual({ ...initialAnnouncementDraft, purpose: "SERVICE_END", noticeTitleTouched: true });

        actions().resetDraft();
        expect(draft()).toEqual(initialAnnouncementDraft);
    });

    it("ログアウトすると書きかけを消す", () => {
        const admin = { id: "admin-1" } as User;
        act(() => useUserAuthStore.getState().setLogin(admin));
        actions().setMailSubject("書きかけの件名");

        act(() => useUserAuthStore.getState().setLogout());

        expect(draft()).toEqual(initialAnnouncementDraft);
    });
});
