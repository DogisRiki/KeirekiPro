import { useMutation } from "@tanstack/react-query";

import {
    isResumeNotFoundError,
    isSectionNotFoundError,
    syncResumeInfoFromServer,
    useResumeStore,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { deleteCareer } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

export const useDeleteCareer = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { removeEntry, setActiveEntryId } = useResumeStore();

    return useMutation<Awaited<ReturnType<typeof deleteCareer>>, ApiError, string>({
        mutationFn: (careerId) => deleteCareer(resumeId, careerId),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (_, careerId) => {
            clearErrors();
            // 未保存の印とエラーも外す
            removeEntry("careers", careerId);
            if (useResumeStore.getState().activeEntryId === careerId) {
                setActiveEntryId(null);
            }
            setNotification("職歴を削除しました。", "success");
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
