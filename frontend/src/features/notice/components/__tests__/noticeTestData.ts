import type { Notice, NoticeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

const servicePurpose = { code: "SERVICE_END", label: "サービス終了のお知らせ" };

/** 送り始めた日時の新しい順に並べた、お知らせの一覧の1ページ目の答え */
export const noticeList: NoticeListResponse = {
    items: [
        {
            id: "notice-1",
            title: "【KeirekiPro】サービス終了のお知らせ",
            sentAt: "2027-03-31T10:00:00+09:00",
            purpose: servicePurpose,
            read: false,
        },
        {
            // 日本時間の 0 時台なので、協定世界時では前の日になる
            id: "notice-2",
            title: "バックアップのお願い",
            sentAt: "2027-03-15T00:30:00+09:00",
            purpose: servicePurpose,
            read: false,
        },
        {
            id: "notice-3",
            title: "サービス終了の予告",
            sentAt: "2027-03-01T23:59:00+09:00",
            purpose: servicePurpose,
            read: true,
        },
    ],
    total: 45,
};

/** お知らせの中身の答え */
export const notice: Notice = {
    id: "notice-1",
    title: "【KeirekiPro】サービス終了のお知らせ",
    body: "山田 太郎 様\n\n職務経歴書はバックアップ画面から保存できます。\nhttps://app.keirekipro.click/backup",
    sentAt: "2027-03-15T00:30:00+09:00",
    purpose: servicePurpose,
};
