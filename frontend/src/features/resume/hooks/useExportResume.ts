import { useMutation, useQueryClient } from "@tanstack/react-query";

import type { ResumeNotFoundHandler } from "@/features/resume";
import { isResumeNotFoundError } from "@/features/resume";
import { exportResume } from "@/lib/api/generated";
import type { ErrorResponse, ExportResumeRequestFormat } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError, ApiResponse } from "@/lib/apiClient";
import { saveFile } from "@/lib/saveFile";
import { useErrorMessageStore } from "@/stores";
import { extractFileName } from "@/utils";

/**
 * 職務経歴書エクスポートフック
 * @returns 職務経歴書エクスポートミューテーション
 */
export const useExportResume = (options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const queryClient = useQueryClient();

    return useMutation<ApiResponse<Blob>, ApiError, { resumeId: string; format: ExportResumeRequestFormat }>({
        mutationFn: async ({ resumeId, format }) => {
            const accept = format === "pdf" ? "application/pdf, application/json" : "text/markdown, application/json";
            const response: ApiResponse<unknown> = await exportResume(resumeId, { accept, responseType: "blob" });
            // responseType が blob なので、本文は Blob で返る
            return response as ApiResponse<Blob>;
        },
        onSuccess: (response, { format }) => {
            clearErrors();
            const contentType = format === "pdf" ? "application/pdf" : "text/markdown";
            const defaultFileName = format === "pdf" ? "resume.pdf" : "resume.md";
            const fileName =
                extractFileName(response.headers.get("content-disposition") ?? undefined) ?? defaultFileName;
            const blob = new Blob([response.data], { type: contentType });
            saveFile(blob, fileName);
        },
        onError: async (error) => {
            if (!isResumeNotFoundError(error)) {
                return;
            }

            const errorData = error.data as ErrorResponse | undefined;
            if (errorData) {
                await queryClient.refetchQueries({ queryKey: ["getResumeList"], type: "active" });
                await options?.onResumeNotFound?.(errorData);
            }
        },
    });
};
