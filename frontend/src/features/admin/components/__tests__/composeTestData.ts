import type {
    AnnouncementCatalogResponse,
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
 * @param options.preview 送る前の人数の要求への答え
 */
export const createComposeResponder =
    ({
        catalogResponse = catalog,
        preview = async () => createApiResponse(previewResponse),
    }: {
        catalogResponse?: AnnouncementCatalogResponse;
        preview?: (options: ApiRequestInit) => Promise<unknown>;
    } = {}) =>
    async (url: string, options: ApiRequestInit): Promise<unknown> => {
        switch (url) {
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
