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
import { deleteProject } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

export const useDeleteProject = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { removeEntry, setActiveEntryId } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof deleteProject>>, ApiError, string>({
        mutationKey: DELETE_ENTRY_MUTATION_KEY,
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: (projectId) => deleteProject(resumeId, projectId),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (_, projectId) => {
            clearErrors();
            // 未保存の印とエラーも外す
            removeEntry("projects", projectId);
            if (useResumeStore.getState().activeEntryId === projectId) {
                setActiveEntryId(null);
            }
            setNotification("プロジェクトを削除しました。", "success");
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
