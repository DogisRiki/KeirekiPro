import type { AnnouncementDraft } from "@/features/admin";
import type {
    AnnouncementDetail,
    AnnouncementPreviewResponse,
    AnnouncementRenderResponse,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiRequestInit } from "@/lib/apiClient";
import { ApiError } from "@/lib/apiClient";
import { handleApiError } from "@/lib/apiErrorHandler";
import { useUserAuthStore } from "@/stores";
import { createApiResponse } from "@/test";

import { cancelledAnnouncement, catalog, template, templateOptions } from "./composeTestData";

/** 確認する画面に出す宛先の見本 */
export const taro = { userId: "user-1", username: "山田 太郎", email: "taro@example.com" };
export const hanako = { userId: "user-2", username: "山田 花子", email: "hanako@example.com" };

/** 確認する画面の、送る前の人数の答え */
export const confirmPreview: AnnouncementPreviewResponse = {
    total: 1240,
    mailSend: 1200,
    mailUndeliverable: 25,
    mailOptedOut: 15,
    mayChange: false,
    recipients: [taro, hanako],
};

/** 宛先ごとに、差し込んだあとのメールとお知らせを返す */
export const renderFor = (userId: string): AnnouncementRenderResponse => {
    const name = userId === hanako.userId ? hanako.username : taro.username;
    return {
        mail: { subject: `${name} 様へのお知らせ`, body: `${name} 様\nメールの本文` },
        notice: { title: `${name} 様向けのお知らせ`, body: `${name} 様\nお知らせの本文` },
    };
};

/** 作った送信の答え */
export const createdAnnouncement: AnnouncementDetail = { ...cancelledAnnouncement, id: "ann-9" };

/** 確認する画面へ進める書きかけ(メールとお知らせ、全ユーザー、今すぐ配信) */
export const readyDraft: Partial<AnnouncementDraft> = {
    channel: "both",
    audienceType: "all",
    purpose: "SERVICE_END",
    subject: "件名",
    body: "本文",
    noticeTitle: "件名",
    noticeBody: "本文",
};

/** テンプレートから入れた文を書き換えた書きかけ */
export const editedTemplateDraft: Partial<AnnouncementDraft> = {
    ...readyDraft,
    templateId: template.id,
    templateSnapshot: { subject: template.subject, body: template.body, important: template.important },
    subject: template.subject,
    body: `${template.body}\n書き足した文`,
    important: template.important,
};

/** ログインしている管理者 */
export const loginAdmin = () =>
    useUserAuthStore.getState().setLogin({
        id: "admin-1",
        email: "admin@example.com",
        username: "管理者",
        profileImage: null,
        twoFactorAuthEnabled: false,
        hasPassword: true,
        authProviders: [],
        roles: ["ADMIN", "USER"],
        emailVerified: true,
        pendingEmail: null,
        adminMailOptIn: true,
    });

/**
 * 本物の protectedFetch と同じく、共通の誤りの扱いを当ててから失敗する
 * @param status 状態の番号
 * @param data 答えの本文
 */
export const rejectWith = async (status: number, data: unknown): Promise<never> => {
    const error = new ApiError(status, data, new Headers());
    await handleApiError(error);
    throw error;
};

type Handler = (options: ApiRequestInit) => Promise<unknown>;

/**
 * 確認する画面が送る要求に、宛先ごとの答えを返す。それぞれの答えは差し替えられるようにする
 */
export const createConfirmResponder =
    ({
        preview = async () => createApiResponse(confirmPreview),
        testMail = async () => createApiResponse(undefined, 204),
        create = async () => createApiResponse(createdAnnouncement, 201),
        saveTemplate = async () => createApiResponse(template),
    }: {
        preview?: Handler;
        testMail?: Handler;
        create?: Handler;
        saveTemplate?: Handler;
    } = {}) =>
    async (url: string, options: ApiRequestInit): Promise<unknown> => {
        const method = options.method ?? "GET";
        switch (`${method} ${url}`) {
            case "GET /api/admin/announcement-catalog":
                return createApiResponse(catalog);
            case "GET /api/admin/announcement-templates/options":
                return createApiResponse(templateOptions);
            case "POST /api/admin/announcements/preview":
                return preview(options);
            case "POST /api/admin/announcements/preview/render": {
                const { userId } = JSON.parse(String(options.body)) as { userId: string };
                return createApiResponse(renderFor(userId));
            }
            case "POST /api/admin/announcements/test-mail":
                return testMail(options);
            case "POST /api/admin/announcements":
                return create(options);
            case "POST /api/admin/announcement-templates":
            case `PUT /api/admin/announcement-templates/${template.id}`:
                return saveTemplate(options);
            default:
                throw new Error(`想定していない要求: ${method} ${url}`);
        }
    };
