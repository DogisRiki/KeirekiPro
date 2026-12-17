import dayjs from "dayjs";

import { initialAnnouncementDraft, toAnnouncementInput, validateDraft } from "@/features/admin";
import type { AnnouncementDraft, ReadyAnnouncementDraft } from "@/features/admin";

const ready = (partial: Partial<AnnouncementDraft>): ReadyAnnouncementDraft =>
    ({
        ...initialAnnouncementDraft,
        channel: "mail",
        audienceType: "all",
        purpose: "SERVICE_END",
        subject: "件名",
        body: "本文",
        ...partial,
    }) as ReadyAnnouncementDraft;

const now = dayjs("2027-03-31T10:00:00+09:00");

describe("validateDraft", () => {
    it("送る手段と種別と配信先を選んでいないと、欄の名前ごとに文を返す", () => {
        expect(validateDraft(initialAnnouncementDraft, now)).toEqual({
            channel: ["配信方法を選択してください。"],
            purpose: ["種別を選択してください。"],
            audience: ["配信先を選択してください。"],
        });
    });

    it("空白だけの文は空とし、文字の数は絵文字も1文字と数える", () => {
        expect(validateDraft(ready({ subject: "  \n ", body: "😀".repeat(10000) }), now)).toEqual({
            "mail.subject": ["件名は入力必須です。"],
        });
        expect(validateDraft(ready({ subject: "😀".repeat(101), body: "😀".repeat(10001) }), now)).toEqual({
            "mail.subject": ["件名は100文字以内で入力してください。"],
            "mail.body": ["本文は10000文字以内で入力してください。"],
        });
    });

    it("お知らせを含むと、題名と本文と、送る日の日本時間の日付より後の掲載終了日を求める", () => {
        const notice = ready({ channel: "notice", subject: "", body: "", noticeTitle: "題名", noticeBody: "本文" });

        expect(validateDraft({ ...notice, noticeTitle: "あ".repeat(101), noticeBody: " " }, now)).toEqual({
            "notice.title": ["タイトルは100文字以内で入力してください。"],
            "notice.body": ["本文は入力必須です。"],
            "notice.displayUntil": ["掲載終了日は入力必須です。"],
        });
        expect(validateDraft({ ...notice, displayUntil: "2027-03-31" }, now)).toEqual({
            "notice.displayUntil": ["掲載終了日は配信日より後の日付を指定してください。"],
        });
        expect(validateDraft({ ...notice, displayUntil: "2027-04-01" }, now)).toEqual({});
        // 予約では、予約の日時の日本時間の日付と比べる
        const scheduled = { ...notice, sendNow: false, scheduledAt: "2027-04-01T00:30:00+09:00" };
        expect(validateDraft({ ...scheduled, displayUntil: "2027-04-01" }, now)).toEqual({
            "notice.displayUntil": ["掲載終了日は配信日より後の日付を指定してください。"],
        });
        expect(validateDraft({ ...scheduled, displayUntil: "2027-04-02" }, now)).toEqual({});
    });

    it("メールのみでメールを送れない人にお知らせも出すときは、お知らせの欄も求める", () => {
        expect(Object.keys(validateDraft(ready({ notifyUndeliverable: true }), now))).toEqual([
            "notice.title",
            "notice.body",
            "notice.displayUntil",
        ]);
    });

    it("予約の日時は今より後でなければならない", () => {
        expect(validateDraft(ready({ sendNow: false, scheduledAt: now.format() }), now)).toEqual({
            scheduledAt: ["配信日時は現在より後の日時を指定してください。"],
        });
        expect(validateDraft(ready({ sendNow: false, scheduledAt: now.add(1, "minute").format() }), now)).toEqual({});
    });
});

describe("toAnnouncementInput", () => {
    it("送る手段に含む欄だけを送信の入力にする", () => {
        expect(
            toAnnouncementInput(
                ready({
                    channel: "both",
                    important: true,
                    noticeTitle: "題名",
                    noticeBody: "お知らせ",
                    displayUntil: "2027-06-30",
                    notifyUndeliverable: true,
                    sendNow: false,
                    scheduledAt: "2027-04-01T10:00:00+09:00",
                }),
            ),
        ).toEqual({
            channel: "both",
            purpose: "SERVICE_END",
            audience: { type: "all" },
            mail: { subject: "件名", body: "本文", important: true },
            notice: { title: "題名", body: "お知らせ", displayUntil: "2027-06-30" },
            notifyUndeliverable: false,
            scheduledAt: "2027-04-01T10:00:00+09:00",
        });
        // メールのみで、メールを送れない人にお知らせも出すときは、お知らせの欄も送る
        // 今すぐ配信のときは、前に選んだ日時が残っていても送らない
        expect(
            toAnnouncementInput(
                ready({
                    notifyUndeliverable: true,
                    noticeTitle: "題名",
                    noticeBody: "お知らせ",
                    scheduledAt: "2027-04-01T10:00:00+09:00",
                }),
            ),
        ).toEqual({
            channel: "mail",
            purpose: "SERVICE_END",
            audience: { type: "all" },
            mail: { subject: "件名", body: "本文", important: false },
            notice: { title: "題名", body: "お知らせ" },
            notifyUndeliverable: true,
        });
    });

    it("選んだ利用者は ID の一覧に、条件は条件のキーと、値があるときだけ値にする", () => {
        const users = [
            { id: "u1", username: "a", email: "a@example.com" },
            { id: "u2", username: "b", email: "b@example.com" },
        ];
        expect(toAnnouncementInput(ready({ audienceType: "selected", selectedUsers: users })).audience).toEqual({
            type: "selected",
            userIds: ["u1", "u2"],
        });
        expect(toAnnouncementInput(ready({ audienceType: "filter", filterKey: "has_resume" })).audience).toEqual({
            type: "filter",
            filterKey: "has_resume",
        });
        expect(
            toAnnouncementInput(
                ready({ audienceType: "filter", filterKey: "registered_before", filterValue: "2027-01-01" }),
            ).audience,
        ).toEqual({ type: "filter", filterKey: "registered_before", filterValue: "2027-01-01" });
    });
});
