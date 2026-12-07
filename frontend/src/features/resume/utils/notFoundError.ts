import { useResumeStore } from "@/features/resume/stores/resumeStore";
import type { Resume } from "@/features/resume/types";
import { toResume } from "@/features/resume/utils/resumeResponse";
import { getResume } from "@/lib/api/generated";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { isApiError } from "@/lib/apiClient";

export const RESUME_NOT_FOUND_MESSAGE = "対象の職務経歴書データが存在しません。";

export type ResumeNotFoundHandler = (errorResponse?: ErrorResponse) => void | Promise<void>;

/**
 * 404 の答えの本文を読む
 * @param error 要求の失敗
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

export const syncResumeInfoFromServer = async (resumeId: string): Promise<Resume> => {
    const resume = toResume((await getResume(resumeId)).data);
    useResumeStore.getState().syncResumeFromServer(resume);
    return resume;
};
