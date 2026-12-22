import { useMutation } from "@tanstack/react-query";

import {
    isResumeNotFoundError,
    isSectionNotFoundError,
    syncResumeInfoFromServer,
    useResumeStore,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { deleteSelfPromotion } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

export const useDeleteSelfPromotion = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { removeEntry, setActiveEntryId } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof deleteSelfPromotion>>, ApiError, string>({
        mutationFn: (selfPromotionId) => deleteSelfPromotion(resumeId, selfPromotionId),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (_, selfPromotionId) => {
            clearErrors();
            // 未保存の印とエラーも外す
            removeEntry("selfPromotions", selfPromotionId);
            if (useResumeStore.getState().activeEntryId === selfPromotionId) {
                setActiveEntryId(null);
            }
            setNotification("自己PRを削除しました。", "success");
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
