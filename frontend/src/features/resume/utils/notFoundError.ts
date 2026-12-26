import { useResumeStore } from "@/features/resume/stores/resumeStore";
import type { Resume } from "@/features/resume/types";
import { toResume } from "@/features/resume/utils/resumeResponse";
import { getResume } from "@/lib/api/generated";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiRequestInit } from "@/lib/apiClient";
import { isApiError } from "@/lib/apiClient";

export const RESUME_NOT_FOUND_MESSAGE = "対象の職務経歴書データが存在しません。";

export type ResumeNotFoundHandler = (errorResponse?: ErrorResponse) => void | Promise<void>;

/**
 * @returns 404 なら答えの本文(本文が無ければ undefined)、404 でなければ null
 */
const readNotFoundBody = (error: unknown): ErrorResponse | undefined | null => {
    if (!isApiError(error) || error.status !== 404) {
        return null;
    }
    return error.data as ErrorResponse | undefined;
};

export const isResumeNotFoundError = (error: unknown): boolean => {
    const body = readNotFoundBody(error);
    return body !== null && body?.message === RESUME_NOT_FOUND_MESSAGE;
};

export const isSectionNotFoundError = (error: unknown): boolean => {
    const body = readNotFoundBody(error);
    return body !== null && body?.message !== RESUME_NOT_FOUND_MESSAGE;
};

export const syncResumeInfoFromServer = async (resumeId: string, options?: ApiRequestInit): Promise<Resume> => {
    const resume = toResume((await getResume(resumeId, options)).data);
    const store = useResumeStore.getState();
    // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
    if (store.resume?.id === resumeId) store.syncResumeFromServer(resume);
    return resume;
};
