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
import { deletePortfolio } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

export const useDeletePortfolio = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { removeEntry, setActiveEntryId } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof deletePortfolio>>, ApiError, string>({
        mutationKey: DELETE_ENTRY_MUTATION_KEY,
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: (portfolioId) => deletePortfolio(resumeId, portfolioId),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (_, portfolioId) => {
            clearErrors();
            // 未保存の印とエラーも外す
            removeEntry("portfolios", portfolioId);
            if (useResumeStore.getState().activeEntryId === portfolioId) {
                setActiveEntryId(null);
            }
            setNotification("ポートフォリオを削除しました。", "success");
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
