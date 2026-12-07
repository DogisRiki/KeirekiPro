import { useMutation, useQueryClient } from "@tanstack/react-query";

import { isResumeNotFoundError } from "@/features/resume";
import { backupResume } from "@/lib/api/generated";
import type { ApiError, ApiResponse } from "@/lib/apiClient";
import { saveFile } from "@/lib/saveFile";
import { useErrorMessageStore } from "@/stores";
import { extractFileName } from "@/utils";

/**
 * 職務経歴書バックアップフック
 * @returns 職務経歴書バックアップミューテーション
 */
export const useBackupResume = () => {
    const { clearErrors } = useErrorMessageStore();
    const queryClient = useQueryClient();

    return useMutation<ApiResponse<Blob>, ApiError, string>({
        mutationFn: async (resumeId) => {
            const response: ApiResponse<unknown> = await backupResume(resumeId, {
                accept: "application/json",
                responseType: "blob",
            });
            // responseType が blob なので、本文は Blob で返る
            return response as ApiResponse<Blob>;
        },
        onSuccess: (response) => {
            clearErrors();
            const defaultFileName = "resume_backup.json";
            const fileName =
                extractFileName(response.headers.get("content-disposition") ?? undefined) ?? defaultFileName;
            const blob = new Blob([response.data], { type: "application/json" });
            saveFile(blob, fileName);
        },
        onError: async (error) => {
            if (!isResumeNotFoundError(error)) {
                return;
            }

            await queryClient.refetchQueries({ queryKey: ["getResumeList"], type: "active" });
        },
    });
};
