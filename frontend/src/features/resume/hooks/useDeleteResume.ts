import { useMutation, useQueryClient } from "@tanstack/react-query";

import { isResumeNotFoundError } from "@/features/resume";
import { deleteResume } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * 職務経歴書削除フック
 * @returns 職務経歴書削除ミューテーション
 */
export const useDeleteResume = () => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const queryClient = useQueryClient();

    return useMutation<Awaited<ReturnType<typeof deleteResume>>, ApiError, string>({
        mutationFn: (resumeId) => deleteResume(resumeId),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: async () => {
            clearErrors();
            setNotification("職務経歴書を削除しました。", "success");
            await queryClient.refetchQueries({ queryKey: ["getResumeList"], type: "active" });
        },
        onError: async (error) => {
            if (!isResumeNotFoundError(error)) {
                return;
            }

            await queryClient.refetchQueries({ queryKey: ["getResumeList"], type: "active" });
        },
    });
};
