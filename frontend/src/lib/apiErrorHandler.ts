import { toastMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { isAbortError, isApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * メンテナンスの画面に移る答えの状態の番号
 * 503: ALB に行き先が無い、502/504: ALB や CloudFront が backend につながらない
 */
const MAINTENANCE_STATUSES: readonly number[] = [502, 503, 504];

/** 答えが返らないか、backend につながらなかった失敗か。handleApiError は、この失敗のときに別の画面へ移る */
export const isConnectionError = (error: unknown): boolean =>
    isApiError(error) && (error.status === 0 || MAINTENANCE_STATUSES.includes(error.status));

const readJsonBlob = async (blob: Blob): Promise<ErrorResponse | undefined> => {
    try {
        return JSON.parse(await blob.text()) as ErrorResponse;
    } catch {
        return undefined;
    }
};

/**
 * 誤りを投げ直すのは呼び出した側である
 */
export const handleApiError = async (error: unknown): Promise<void> => {
    // 呼び出した側が取り消した要求は、画面を動かさない
    if (isAbortError(error) || !isApiError(error)) {
        return;
    }

    // 答えが返らない
    if (error.status === 0) {
        window.location.assign(paths.serverError);
        return;
    }

    // 本文が無いときは状態を変えない
    if (error.status === 400 || error.status === 404) {
        let errorData: ErrorResponse | undefined;
        if (error.data instanceof Blob) {
            // responseType が blob の要求は、エラーの JSON も Blob で返る
            const contentType = error.headers.get("Content-Type") ?? "";
            errorData = contentType.includes("application/json") ? await readJsonBlob(error.data) : undefined;
            if (errorData) {
                error.data = errorData;
            }
        } else {
            errorData = error.data as ErrorResponse;
        }
        if (errorData) {
            useErrorMessageStore.getState().setErrors(errorData);
        }
        return;
    }

    // ログインは切れていないので、ログアウトせず今の画面に残り、通知で理由を出す
    if (error.status === 403) {
        useNotificationStore.getState().setNotification(toastMessage.forbidden, "error");
        return;
    }

    if (error.status === 500) {
        useNotificationStore.getState().setNotification(toastMessage.serverError, "error");
        return;
    }

    if (MAINTENANCE_STATUSES.includes(error.status)) {
        window.location.assign(paths.maintenance);
    }
};
