import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { isResumeNotFoundError } from "@/features/resume";
import { createResume } from "@/lib/api/generated";
import type { CreateResumeRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

interface UseCreateResumeOptions {
    onCopySourceNotFound?: () => void;
    /** 作成したあとの編集画面から「戻る」で、作成を始めた画面に戻さないなら true。既定は true */
    replacesHistory?: boolean;
}

export const useCreateResume = ({ onCopySourceNotFound, replacesHistory = true }: UseCreateResumeOptions = {}) => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const queryClient = useQueryClient();
    const navigate = useNavigate();

    return useMutation<Awaited<ReturnType<typeof createResume>>, ApiError, CreateResumeRequest>({
        mutationFn: (payload) => createResume(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (response) => {
            clearErrors();
            setNotification("職務経歴書を作成しました。", "success");
            const resumeId = response.data.id;
            const editPath = paths.resume.edit.replace(":id", resumeId);
            navigate(editPath, { replace: replacesHistory });
        },
        onError: async (error) => {
            if (!isResumeNotFoundError(error)) {
                return;
            }

            onCopySourceNotFound?.();
            await queryClient.refetchQueries({ queryKey: ["getResumeList"], type: "active" });
        },
    });
};
