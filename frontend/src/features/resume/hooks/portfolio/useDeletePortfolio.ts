import { useMutation } from "@tanstack/react-query";

import {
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
