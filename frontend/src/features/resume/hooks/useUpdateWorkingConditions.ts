import { useMutation } from "@tanstack/react-query";

import {
    AUTO_SAVE_REQUEST_OPTIONS,
    isResumeNotFoundError,
    type ResumeNotFoundHandler,
    toResume,
    useResumeStore,
    WORKING_CONDITIONS_ENTRY_ID,
    type WorkingConditions,
} from "@/features/resume";
import { updateResumeWorkingConditions } from "@/lib/api/generated";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

export const useUpdateWorkingConditions = (
    resumeId: string,
    options?: { onResumeNotFound?: ResumeNotFoundHandler },
) => {
    const { updateResumeFromServer, removeDirtyEntryId, setEntryErrors, clearEntryErrors } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof updateResumeWorkingConditions>>, ApiError, WorkingConditions>({
        mutationFn: (payload) => updateResumeWorkingConditions(resumeId, payload, AUTO_SAVE_REQUEST_OPTIONS),
        onMutate: () => {
            clearEntryErrors(WORKING_CONDITIONS_ENTRY_ID);
        },
        onSuccess: (response, payload) => {
            const { workingConditions, updatedAt } = toResume(response.data);
            const current = useResumeStore.getState().resume;
            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (current?.id !== resumeId) return;
            // 編集するたびに新しいオブジェクトになるので、送ったものと同じなら、保存中に編集していない
            if (current.workingConditions === payload) {
                updateResumeFromServer({ workingConditions, updatedAt });
                removeDirtyEntryId(WORKING_CONDITIONS_ENTRY_ID);
            } else {
                // 保存中に入力した文字を残し、稼働条件を未保存のまま残す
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
                setEntryErrors(WORKING_CONDITIONS_ENTRY_ID, errorData.errors);
            }
        },
    });
};
