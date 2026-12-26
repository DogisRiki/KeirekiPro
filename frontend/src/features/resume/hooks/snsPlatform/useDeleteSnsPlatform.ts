import { useMutation } from "@tanstack/react-query";

import {
    DELETE_ENTRY_MUTATION_KEY,
    ENTRY_MUTATION_SCOPE,
    isResumeNotFoundError,
    isSectionNotFoundError,
    syncResumeInfoFromServer,
    useResumeStore,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { deleteSnsPlatform } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

export const useDeleteSnsPlatform = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { removeEntry, setActiveEntryId } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof deleteSnsPlatform>>, ApiError, string>({
        mutationKey: DELETE_ENTRY_MUTATION_KEY,
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: (snsPlatformId) => deleteSnsPlatform(resumeId, snsPlatformId),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (_, snsPlatformId) => {
            clearErrors();
            // 未保存の印とエラーも外す
            removeEntry("snsPlatforms", snsPlatformId);
            if (useResumeStore.getState().activeEntryId === snsPlatformId) {
                setActiveEntryId(null);
            }
            setNotification("SNSを削除しました。", "success");
        },
        onError: async (error) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }
            if (isSectionNotFoundError(error)) {
                await syncResumeInfoFromServer(resumeId);
            }
        },
    });
};
