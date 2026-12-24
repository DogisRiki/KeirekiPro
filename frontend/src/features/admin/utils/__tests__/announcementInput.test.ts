import dayjs from "dayjs";

import {
    initialAnnouncementDraft,
    isAudienceComplete,
    toAnnouncementInput,
    toUndeliverableCountInput,
    validateDraft,
} from "@/features/admin";
import type { AnnouncementDraft, ReadyAnnouncementDraft } from "@/features/admin";
import type { AnnouncementCatalogResponseFiltersItem } from "@/lib/api/generated/keirekiProAPI.schemas";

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

const filters: AnnouncementCatalogResponseFiltersItem[] = [
    {
        key: "resume_count",
        label: "職務経歴書",
        valueType: "choice",
        choices: [{ value: "has", label: "1件以上持っている" }],
    },
    { key: "registered_before", label: "登録日", valueType: "date", choices: [] },
    { key: "unverified_email", label: "メールアドレス未確認", valueType: "none", choices: [] },
];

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

    it("お知らせを含むと、題名と本文と、送る日時より後の掲載終了日時を求める", () => {
        const notice = ready({ channel: "notice", subject: "", body: "", noticeTitle: "題名", noticeBody: "本文" });

        expect(validateDraft({ ...notice, noticeTitle: "あ".repeat(101), noticeBody: " " }, now)).toEqual({
            "notice.title": ["タイトルは100文字以内で入力してください。"],
            "notice.body": ["本文は入力必須です。"],
            "notice.displayUntil": ["掲載終了日時は入力必須です。"],
        });
        const untilError = { "notice.displayUntil": ["掲載終了日時は配信日時より後の日時を指定してください。"] };
        // 今すぐ配信のときは今と比べ、同じ日の1分後から受け付ける
        expect(validateDraft({ ...notice, displayUntil: "2027-03-31T09:59:00+09:00" }, now)).toEqual(untilError);
        expect(validateDraft({ ...notice, displayUntil: "2027-03-31T10:00:00+09:00" }, now)).toEqual(untilError);
        expect(validateDraft({ ...notice, displayUntil: "2027-03-31T10:01:00+09:00" }, now)).toEqual({});
        // 予約では、予約の日時と比べる。時差の書き方が違っても、同じ時刻は同じとみなす
        const scheduled = { ...notice, sendNow: false, scheduledAt: "2027-04-01T00:30:00+09:00" };
        expect(validateDraft({ ...scheduled, displayUntil: "2027-03-31T15:30:00Z" }, now)).toEqual(untilError);
        expect(validateDraft({ ...scheduled, displayUntil: "2027-04-01T00:29:00+09:00" }, now)).toEqual(untilError);
        expect(validateDraft({ ...scheduled, displayUntil: "2027-04-01T00:31:00+09:00" }, now)).toEqual({});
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

describe("配信対象の確かめ", () => {
    it("選んだ利用者は1人以上、条件はカタログにあるキーと値の種類に合う値を求める", () => {
        const audienceErrors = (partial: Partial<AnnouncementDraft>) => validateDraft(ready(partial), now, filters);
        expect(audienceErrors({ audienceType: "selected" })).toEqual({
            "audience.userIds": ["配信するユーザーを1人以上選択してください。"],
        });
        expect(audienceErrors({ audienceType: "filter", filterKey: "" })).toEqual({
            "audience.filter": ["絞り込み条件を選択してください。"],
        });
        expect(audienceErrors({ audienceType: "filter", filterKey: "resume_count", filterValue: "none" })).toEqual({
            "audience.filter": ["絞り込み条件の値を選択してください。"],
        });
        for (const filterValue of ["", "2027/03/01", "2027-02-30"]) {
            expect(audienceErrors({ audienceType: "filter", filterKey: "registered_before", filterValue })).toEqual({
                "audience.filter": ["絞り込み条件の値は YYYY-MM-DD の形式の日付で入力してください。"],
            });
        }
        expect(
            audienceErrors({ audienceType: "filter", filterKey: "registered_before", filterValue: "2027-02-28" }),
        ).toEqual({});
        expect(audienceErrors({ audienceType: "filter", filterKey: "resume_count", filterValue: "has" })).toEqual({});
        expect(audienceErrors({ audienceType: "filter", filterKey: "unverified_email" })).toEqual({});
        expect(
            audienceErrors({
                audienceType: "selected",
                selectedUsers: [{ id: "u-1", username: "山本", email: "n@example.com" }],
            }),
        ).toEqual({});
    });

    it("人数を数えられるのは、配信対象を選び終えたときだけ", () => {
        expect(isAudienceComplete(initialAnnouncementDraft, filters)).toBe(false);
        expect(isAudienceComplete(ready({ audienceType: "all" }), filters)).toBe(true);
        expect(isAudienceComplete(ready({ audienceType: "selected" }), filters)).toBe(false);
        expect(isAudienceComplete(ready({ audienceType: "filter", filterKey: "resume_count" }), filters)).toBe(false);
        expect(
            isAudienceComplete(
                ready({ audienceType: "filter", filterKey: "resume_count", filterValue: "has" }),
                filters,
            ),
        ).toBe(true);
    });
});

describe("toUndeliverableCountInput", () => {
    it("件名と本文に仮の文を入れ、送り先と重要な連絡だけを今の書きかけから取る", () => {
        const draft = ready({
            audienceType: "filter",
            filterKey: "resume_count",
            filterValue: "has",
            purpose: "",
            subject: "",
            body: "",
            important: true,
            notifyUndeliverable: true,
            sendNow: false,
            scheduledAt: "2027-04-01T10:00:00+09:00",
        });
        expect(toUndeliverableCountInput(draft, "SERVICE_END")).toEqual({
            channel: "mail",
            purpose: "SERVICE_END",
            audience: { type: "filter", filterKey: "resume_count", filterValue: "has" },
            mail: { subject: "-", body: "-", important: true },
            notifyUndeliverable: false,
        });
        expect(toUndeliverableCountInput(ready({ purpose: "OTHER" }), "SERVICE_END").purpose).toBe("OTHER");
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
                    displayUntil: "2027-06-30T11:15:00+09:00",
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
            notice: { title: "題名", body: "お知らせ", displayUntil: "2027-06-30T11:15:00+09:00" },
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
