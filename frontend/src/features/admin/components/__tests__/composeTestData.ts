import type {
    AdminUserSearchResponse,
    AnnouncementCatalogResponse,
    AnnouncementDetail,
    AnnouncementPreviewResponse,
    AnnouncementTemplate,
    AnnouncementTemplateOption,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiRequestInit } from "@/lib/apiClient";
import { ApiError } from "@/lib/apiClient";
import { handleApiError } from "@/lib/apiErrorHandler";
import { createApiResponse } from "@/test";

/** 本番と同じ、用途が1つで差し込みの項目が1つのカタログ */
export const catalog: AnnouncementCatalogResponse = {
    purposes: [{ code: "SERVICE_END", label: "サービス終了のお知らせ" }],
    placeholders: [
        {
            key: "ユーザー名",
            label: "ユーザー名",
            description: "宛先の利用者の名前を入れます。",
            fallback: "ご利用者",
        },
    ],
    filters: [],
};

export const templateOptions: AnnouncementTemplateOption[] = [
    { id: "tpl-1", name: "サービス終了のお知らせ(重要)" },
    { id: "tpl-2", name: "バックアップのお願い" },
];

export const template: AnnouncementTemplate = {
    id: "tpl-1",
    name: "サービス終了のお知らせ(重要)",
    subject: "【KeirekiPro】サービス終了のお知らせ",
    body: "{{ユーザー名}} 様\nKeirekiPro は2027年6月30日をもってサービスを終了いたします。",
    important: true,
    updatedAt: "2026-12-01T10:00:00+09:00",
};

export const previewResponse: AnnouncementPreviewResponse = {
    total: 3,
    mailSend: 2,
    mailUndeliverable: 1,
    mailOptedOut: 0,
    mayChange: false,
    recipients: [],
};

/** テストのための日付の条件と、選択肢の条件と、値の無い条件を足したカタログ */
export const filterCatalog: AnnouncementCatalogResponse = {
    ...catalog,
    filters: [
        {
            key: "resume_count",
            label: "職務経歴書",
            valueType: "choice",
            choices: [
                { value: "has", label: "1件以上持っている" },
                { value: "none", label: "1件も持っていない" },
            ],
        },
        { key: "registered_before", label: "登録日がこの日より前", valueType: "date", choices: [] },
        { key: "unverified_email", label: "メールアドレス未確認", valueType: "none", choices: [] },
    ],
};

/** 名前に「山」を含む利用者を探したときの答え */
export const searchResult: AdminUserSearchResponse = {
    items: [
        { id: "u-1", username: "山本 直樹", email: "naoki@example.com", createdAt: "2026-04-12T10:00:00+09:00" },
        { id: "u-2", username: "山口 さくら", email: "sakura@example.com", createdAt: "2026-05-03T23:30:00+09:00" },
    ],
};

/** 取り消した予約。選んだ利用者に送るメールとお知らせで、選んだ利用者のうち2人が退会している */
export const cancelledAnnouncement: AnnouncementDetail = {
    id: "ann-1",
    channel: "both",
    purpose: { code: "SERVICE_END", label: "サービス終了のお知らせ" },
    audience: {
        type: "selected",
        filterKey: "",
        filterLabel: "",
        filterValue: "",
        filterValueLabel: "",
        selectedUsers: [{ id: "u-9", username: "鈴木 一郎", email: "ichiro@example.com" }],
        withdrawnSelectedCount: 2,
    },
    mail: { subject: "予約の件名", body: "予約の本文", important: true },
    notice: { title: "予約のタイトル", body: "予約のお知らせ本文", displayUntil: "2027-06-30" },
    notifyUndeliverable: true,
    status: "cancelled",
    scheduledAt: "2027-01-10T09:00:00+09:00",
    createdAt: "2026-12-01T10:00:00+09:00",
    createdBy: { username: "管理者 A", withdrawn: false },
    startedAt: null,
    finishedAt: null,
    cancelledAt: "2026-12-02T10:00:00+09:00",
    cancelledBy: { username: "管理者 A", withdrawn: false },
    noticeWithdrawnAt: null,
    noticeWithdrawnBy: null,
    noticeSkippedExpired: false,
    mailCounts: { delivered: 0, failed: 0, pending: 0, unknown: 0, notSent: 0 },
    progress: { done: 0, remaining: 0 },
    readCount: 0,
};

/**
 * 送る前の人数の要求が、「メールだけ」でメールを送れない人数を数えるためのものかどうか。
 * 数えるための要求は、件名と本文に仮の文「-」を入れる
 */
export const isUndeliverableCountRequest = (body: unknown): boolean =>
    (body as { mail?: { subject?: string } } | null)?.mail?.subject === "-";

/**
 * 本物の protectedFetch と同じく、共通の誤りの扱いを当ててから 400 で失敗する
 * @param errors 欄の名前ごとの文
 */
export const rejectWith400 = async (errors: Record<string, string[]>): Promise<never> => {
    const error = new ApiError(400, { message: "入力エラーがあります。", errors }, new Headers());
    await handleApiError(error);
    throw error;
};

/**
 * 送る画面が送る要求に、宛先ごとの答えを返す。preview は差し替えられるようにする
 * @param options.catalogResponse カタログの答え
 * @param options.preview 「確認画面へ」の送る前の人数の要求への答え
 * @param options.undeliverable メールを送れない人数を数える要求への答え
 */
export const createComposeResponder =
    ({
        catalogResponse = catalog,
        preview = async () => createApiResponse(previewResponse),
        undeliverable = async () => createApiResponse({ ...previewResponse, mailUndeliverable: 0 }),
    }: {
        catalogResponse?: AnnouncementCatalogResponse;
        preview?: (options: ApiRequestInit) => Promise<unknown>;
        undeliverable?: (options: ApiRequestInit) => Promise<unknown>;
    } = {}) =>
    async (url: string, options: ApiRequestInit): Promise<unknown> => {
        if (
            url === "/api/admin/announcements/preview" &&
            isUndeliverableCountRequest(JSON.parse(String(options.body)))
        ) {
            return undeliverable(options);
        }
        if (url.startsWith("/api/admin/users?")) {
            return createApiResponse(searchResult);
        }
        switch (url) {
            case "/api/admin/announcements/ann-1":
                return createApiResponse(cancelledAnnouncement);
            case "/api/admin/announcement-catalog":
                return createApiResponse(catalogResponse);
            case "/api/admin/announcement-templates/options":
                return createApiResponse(templateOptions);
            case "/api/admin/announcement-templates/tpl-1":
                return createApiResponse(template);
            case "/api/admin/announcements/preview":
                return preview(options);
            default:
                throw new Error(`想定していない要求: ${url}`);
        }
    };
