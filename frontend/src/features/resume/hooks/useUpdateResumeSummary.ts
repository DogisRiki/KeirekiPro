import { useMutation } from "@tanstack/react-query";

import {
    AUTO_SAVE_REQUEST_OPTIONS,
    isResumeNotFoundError,
    type ResumeNotFoundHandler,
    SUMMARY_ENTRY_ID,
    toResume,
    useResumeStore,
} from "@/features/resume";
import { updateResumeSummary } from "@/lib/api/generated";
import type { ErrorResponse, UpdateResumeSummaryRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

export const useUpdateResumeSummary = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { updateResumeFromServer, removeDirtyEntryId, setEntryErrors, clearEntryErrors } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof updateResumeSummary>>, ApiError, UpdateResumeSummaryRequest>({
        mutationFn: (payload) => updateResumeSummary(resumeId, payload, AUTO_SAVE_REQUEST_OPTIONS),
        onMutate: () => {
            clearEntryErrors(SUMMARY_ENTRY_ID);
        },
        onSuccess: (response, payload) => {
            const { summary, updatedAt } = toResume(response.data);
            const current = useResumeStore.getState().resume;
            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (current?.id !== resumeId) return;
            if (current.summary === payload.summary) {
                updateResumeFromServer({ summary, updatedAt });
                removeDirtyEntryId(SUMMARY_ENTRY_ID);
            } else {
                // 保存中に入力した文字を残し、職務要約を未保存のまま残す
                updateResumeFromServer({ updatedAt });
            }
        },
        onError: (error) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }

            const errorData = error.data as ErrorResponse | undefined;
            if (errorData?.errors) {
                setEntryErrors(SUMMARY_ENTRY_ID, errorData.errors);
            }
        },
    });
};
