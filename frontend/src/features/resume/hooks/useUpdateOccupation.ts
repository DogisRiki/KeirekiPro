import { useMutation } from "@tanstack/react-query";

import {
    AUTO_SAVE_REQUEST_OPTIONS,
    isResumeNotFoundError,
    OCCUPATION_ENTRY_ID,
    type Resume,
    type ResumeNotFoundHandler,
    toResume,
    useResumeStore,
} from "@/features/resume";
import { updateResumeOccupation } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";

export const useUpdateOccupation = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { updateResumeFromServer, removeDirtyEntryId } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof updateResumeOccupation>>, ApiError, Pick<Resume, "occupation">>({
        mutationFn: (payload) => updateResumeOccupation(resumeId, payload, AUTO_SAVE_REQUEST_OPTIONS),
        onSuccess: (response, payload) => {
            const current = useResumeStore.getState().resume;
            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (current?.id !== resumeId) return;
            updateResumeFromServer({ updatedAt: toResume(response.data).updatedAt });
            // 保存中に選び直した職種は、未保存のまま残す
            if (current.occupation === payload.occupation) removeDirtyEntryId(OCCUPATION_ENTRY_ID);
        },
        onError: (error) => {
            if (isResumeNotFoundError(error)) options?.onResumeNotFound?.();
        },
    });
};
