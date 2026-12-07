import axios from "axios";

// src/lib/axiosInterceptors.ts
import { toastMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import type { ErrorResponse } from "@/types";

/**
 * メンテナンス画面へ切り替える応答のステータス
 * 503: ALBにターゲットが無い、502/504: ALBやCloudFrontがバックエンドにつながらない
 */
const MAINTENANCE_STATUSES: readonly number[] = [502, 503, 504];

/**
 * 共通エラーインターセプタ
 */
export const createErrorInterceptor =
    () =>
    async (error: unknown): Promise<never> => {
        // 呼び出し側が取り消した要求は、サーバーに届かなかったのではないので、画面を移さずに呼び出し側へ返す
        if (axios.isCancel(error)) {
            return Promise.reject(error);
        }

        if (axios.isAxiosError(error)) {
            const { response } = error;

            // サーバー無応答／ネットワークエラー
            if (!response) {
                window.location.assign(paths.serverError);
                return Promise.reject(error);
            }

            // 400(バリデーションエラー) / 404(リソース未存在)
            if ((response?.status === 400 || response?.status === 404) && response.data) {
                const contentType = String(response.headers?.["content-type"] ?? "");

                let errorData: ErrorResponse | null = null;

                // responseTypeが"blob"のAPIは、エラーJSONもBlobで来る
                if (response.data instanceof Blob && contentType.includes("application/json")) {
                    try {
                        const text = await response.data.text();
                        errorData = JSON.parse(text) as ErrorResponse;
                    } catch {
                        // JSONとして復元できない場合は何もしない（既存挙動維持）
                        errorData = null;
                    }
                } else {
                    // 通常のJSON API
                    errorData = response.data as ErrorResponse;
                }

                if (errorData) {
                    response.data = errorData;
                    useErrorMessageStore.getState().setErrors(errorData);
                }
            }

            // 403(アクセス不正)
            if (response?.status === 403) {
                useUserAuthStore.getState().setLogout();
                window.location.replace(paths.top);
            }

            // 500(サーバーエラー)
            if (response?.status === 500) {
                useNotificationStore.getState().setNotification(toastMessage.serverError, "error");
            }

            // 502 / 503 / 504(バックエンドにつながらない)
            if (MAINTENANCE_STATUSES.includes(response.status)) {
                window.location.assign(paths.maintenance);
                return Promise.reject(error);
            }
        }
        return Promise.reject(error);
    };
