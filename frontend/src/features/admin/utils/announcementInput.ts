import dayjs, { type Dayjs } from "dayjs";
import timezone from "dayjs/plugin/timezone";
import utc from "dayjs/plugin/utc";

import type { AnnouncementDraft } from "@/features/admin/types/announcementDraft";
import type {
    AnnouncementAudienceInput,
    AnnouncementAudienceType,
    AnnouncementChannel,
    AnnouncementInput,
} from "@/lib/api/generated/keirekiProAPI.schemas";

dayjs.extend(utc);
dayjs.extend(timezone);

/** 送る日を決める時間帯 */
const TIME_ZONE = "Asia/Tokyo";

/** 件名と題名の上限の文字数 */
export const SUBJECT_MAX_LENGTH = 100;

/** 本文の上限の文字数 */
export const BODY_MAX_LENGTH = 10000;

/** 画面の中の確かめで誤りがあったときの、全体の文。backend の入力の誤りと同じ文にする */
export const INVALID_INPUT_MESSAGE = "入力エラーがあります。";

/**
 * 欄の名前ごとの文。backend が 400 で返す文と同じにする
 * scheduledAtRequired だけは画面だけの文。backend は日時が無いと今すぐ配信として扱うため、「日時を指定」で日時を選んでいないときに画面で止める
 */
const messages = {
    channelRequired: "配信方法を選択してください。",
    audienceRequired: "配信先を選択してください。",
    purposeRequired: "種別を選択してください。",
    subjectRequired: "件名は入力必須です。",
    subjectTooLong: "件名は100文字以内で入力してください。",
    bodyRequired: "本文は入力必須です。",
    bodyTooLong: "本文は10000文字以内で入力してください。",
    titleRequired: "タイトルは入力必須です。",
    titleTooLong: "タイトルは100文字以内で入力してください。",
    displayUntilRequired: "掲載終了日は入力必須です。",
    displayUntilNotAfter: "掲載終了日は配信日より後の日付を指定してください。",
    scheduledAtRequired: "配信日時を指定してください。",
    scheduledAtNotFuture: "配信日時は現在より後の日時を指定してください。",
} as const;

/** 送る手段と送り先の決め方を選んだ書きかけ */
export type ReadyAnnouncementDraft = AnnouncementDraft & {
    channel: AnnouncementChannel;
    audienceType: AnnouncementAudienceType;
};

/**
 * 書きかけがメールを含むかどうか
 * @param channel 送る手段
 */
export const includesMail = (channel: AnnouncementChannel | null): boolean => channel === "mail" || channel === "both";

/**
 * 書きかけがお知らせを含むかどうか。「メールだけ」で、メールを送れない人にお知らせも出すときも含む
 * @param draft 書きかけ
 */
export const includesNotice = (draft: Pick<AnnouncementDraft, "channel" | "notifyUndeliverable">): boolean =>
    draft.channel === "notice" || draft.channel === "both" || (draft.channel === "mail" && draft.notifyUndeliverable);

/**
 * 文を、backend と同じく、文字(コードポイント)の数で数える
 */
const countCharacters = (text: string): number => Array.from(text).length;

/**
 * 欄の文が空でなく、上限の文字数以内かを確かめる。空白だけの文は空として扱う
 * @returns 誤りの文。誤りが無いときは null
 */
const textError = (text: string, maxLength: number, required: string, tooLong: string): string | null => {
    if (text.trim() === "") return required;
    if (countCharacters(text) > maxLength) return tooLong;
    return null;
};

/**
 * 書きかけを、画面の中で確かめる。backend と同じ欄の名前と文で返す
 * 差し込みの文字列と、条件の値は、backend の確かめに任せる
 * @param draft 書きかけ
 * @param now 今の時刻
 * @returns 欄の名前ごとの誤りの文。誤りが無いときは空のオブジェクト
 */
export const validateDraft = (draft: AnnouncementDraft, now: Dayjs = dayjs()): Record<string, string[]> => {
    const errors: Record<string, string[]> = {};
    const add = (field: string, message: string | null) => {
        if (message === null) return;
        errors[field] = [...(errors[field] ?? []), message];
    };

    if (draft.channel === null) add("channel", messages.channelRequired);
    if (draft.purpose === "") add("purpose", messages.purposeRequired);
    if (draft.audienceType === null) add("audience", messages.audienceRequired);

    if (includesMail(draft.channel)) {
        add(
            "mail.subject",
            textError(draft.subject, SUBJECT_MAX_LENGTH, messages.subjectRequired, messages.subjectTooLong),
        );
        add("mail.body", textError(draft.body, BODY_MAX_LENGTH, messages.bodyRequired, messages.bodyTooLong));
    }

    // 送る日時。今すぐ配信のときは今を送る日とする
    let sendAt = now;
    if (!draft.sendNow) {
        if (draft.scheduledAt === null) {
            add("scheduledAt", messages.scheduledAtRequired);
        } else {
            sendAt = dayjs(draft.scheduledAt);
            if (!sendAt.isAfter(now)) add("scheduledAt", messages.scheduledAtNotFuture);
        }
    }

    if (includesNotice(draft)) {
        add(
            "notice.title",
            textError(draft.noticeTitle, SUBJECT_MAX_LENGTH, messages.titleRequired, messages.titleTooLong),
        );
        add("notice.body", textError(draft.noticeBody, BODY_MAX_LENGTH, messages.bodyRequired, messages.bodyTooLong));
        // 表示を終える日は、送る日の日本時間の日付より後の日でなければならない
        if (draft.displayUntil === null) {
            add("notice.displayUntil", messages.displayUntilRequired);
        } else if (draft.displayUntil <= sendAt.tz(TIME_ZONE).format("YYYY-MM-DD")) {
            add("notice.displayUntil", messages.displayUntilNotAfter);
        }
    }

    return errors;
};

/**
 * 書きかけが、送る手段と送り先の決め方を選んでいるかどうか
 * @param draft 書きかけ
 */
export const isReadyDraft = (draft: AnnouncementDraft): draft is ReadyAnnouncementDraft =>
    draft.channel !== null && draft.audienceType !== null;

/**
 * 書きかけの送り先の決め方を、送信の入力の形にする
 */
const toAudienceInput = (draft: ReadyAnnouncementDraft): AnnouncementAudienceInput => {
    switch (draft.audienceType) {
        case "selected":
            return { type: "selected", userIds: draft.selectedUsers.map((user) => user.id) };
        case "filter":
            return {
                type: "filter",
                filterKey: draft.filterKey,
                ...(draft.filterValue === "" ? {} : { filterValue: draft.filterValue }),
            };
        default:
            return { type: "all" };
    }
};

/**
 * 書きかけを、送信の入力の形にする。送る手段に含まない欄は送らない
 * @param draft 送る手段と送り先の決め方を選んだ書きかけ
 * @returns 送信の入力
 */
export const toAnnouncementInput = (draft: ReadyAnnouncementDraft): AnnouncementInput => ({
    channel: draft.channel,
    purpose: draft.purpose,
    audience: toAudienceInput(draft),
    ...(includesMail(draft.channel)
        ? { mail: { subject: draft.subject, body: draft.body, important: draft.important } }
        : {}),
    ...(includesNotice(draft)
        ? {
              notice: {
                  title: draft.noticeTitle,
                  body: draft.noticeBody,
                  ...(draft.displayUntil === null ? {} : { displayUntil: draft.displayUntil }),
              },
          }
        : {}),
    notifyUndeliverable: draft.channel === "mail" && draft.notifyUndeliverable,
    ...(draft.sendNow || draft.scheduledAt === null ? {} : { scheduledAt: draft.scheduledAt }),
});
