import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { restoreResume } from "@/lib/api/generated";
import type { RestoreResumeRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * 職務経歴書リストアフック
 * @returns 職務経歴書リストアミューテーション
 */
export const useRestoreResume = () => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const navigate = useNavigate();

    return useMutation<Awaited<ReturnType<typeof restoreResume>>, ApiError, File>({
        mutationFn: async (file) => {
            const content = await file.text();
            return restoreResume(JSON.parse(content) as RestoreResumeRequest);
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (response) => {
            clearErrors();
            setNotification("職務経歴書をリストアしました。", "success");
            const resumeId = response.data.id;
            const editPath = paths.resume.edit.replace(":id", resumeId);
            navigate(editPath);
        },
    });
};
