import type { AnnouncementDraft } from "@/features/admin";
import {
    applyMailBody,
    applyMailSubject,
    applyNoticeBody,
    applyNoticeTitle,
    applyTemplate,
    copyMailToNotice,
    initialAnnouncementDraft,
    selectAudienceType,
    selectChannel,
} from "@/features/admin";
import type {
    AnnouncementAudienceType,
    AnnouncementChannel,
    AnnouncementTemplate,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import { createStore } from "@/lib/store";
import { onUserSessionEnd } from "@/stores";

interface AnnouncementDraftState {
    draft: AnnouncementDraft;
    /** 送る手段を選ぶ */
    selectChannel: (channel: AnnouncementChannel) => void;
    /** メールの件名と本文を書く */
    setMailSubject: (subject: string) => void;
    setMailBody: (body: string) => void;
    /** お知らせの題名と本文を書く */
    setNoticeTitle: (title: string) => void;
    setNoticeBody: (body: string) => void;
    /** テンプレートを選ぶ */
    applyTemplate: (template: AnnouncementTemplate) => void;
    /** 「メールの内容をコピー」 */
    copyMailToNotice: () => void;
    /** 送り先の決め方を選ぶ。取り消した予約と同じ決め方なら、予約の利用者か条件を入れる */
    selectAudienceType: (audienceType: AnnouncementAudienceType) => void;
    /** お知らせの欄をメールに合わせる判定に関わらない欄を書き換える */
    updateDraft: (
        partial: Partial<
            Omit<
                AnnouncementDraft,
                | "channel"
                | "subject"
                | "body"
                | "noticeTitle"
                | "noticeBody"
                | "noticeTitleTouched"
                | "noticeBodyTouched"
            >
        >,
    ) => void;
    /** 書きかけを置き換える(取り消した予約から開くときなど) */
    replaceDraft: (partial: Partial<AnnouncementDraft>) => void;
    /** 新しい書きかけに戻す */
    resetDraft: () => void;
}

/**
 * 送る画面の書きかけ。確認する画面から戻ったときも、書きかけをそのまま出すために持つ。
 * お知らせの欄をメールに合わせる判定は utils/draftSync.ts に置く
 */
export const useAnnouncementDraftStore = createStore<AnnouncementDraftState>((set) => {
    /** 今の書きかけから、重ねる欄を作って重ねる */
    const apply = (change: (draft: AnnouncementDraft) => Partial<AnnouncementDraft>) =>
        set((state) => ({ draft: { ...state.draft, ...change(state.draft) } }));

    return {
        draft: initialAnnouncementDraft,
        selectChannel: (channel) => apply((draft) => selectChannel(draft, channel)),
        setMailSubject: (subject) => apply((draft) => applyMailSubject(draft, subject)),
        setMailBody: (body) => apply((draft) => applyMailBody(draft, body)),
        setNoticeTitle: (title) => apply(() => applyNoticeTitle(title)),
        setNoticeBody: (body) => apply(() => applyNoticeBody(body)),
        applyTemplate: (template) => apply(() => applyTemplate(template)),
        copyMailToNotice: () => apply((draft) => copyMailToNotice(draft)),
        selectAudienceType: (audienceType) => apply((draft) => selectAudienceType(draft, audienceType)),
        updateDraft: (partial) => apply(() => partial),
        replaceDraft: (partial) => set({ draft: { ...initialAnnouncementDraft, ...partial } }),
        resetDraft: () => set({ draft: initialAnnouncementDraft }),
    };
});

// 書きかけには選んだ利用者のメールアドレスが入るので、ログインが終わったら消す
onUserSessionEnd(() => {
    useAnnouncementDraftStore.getState().resetDraft();
});
