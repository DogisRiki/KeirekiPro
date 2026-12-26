import { useMutation, useQueryClient } from "@tanstack/react-query";

import type { ResumeNotFoundHandler } from "@/features/resume";
import { buildResumePdfSettingsPayload, isResumeNotFoundError, waitForPdfSettingsSaves } from "@/features/resume";
import { exportResume, exportResumeWithSettings, getResumePdfSettings } from "@/lib/api/generated";
import type { ErrorResponse, PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError, ApiResponse } from "@/lib/apiClient";
import { saveFile } from "@/lib/saveFile";
import { useErrorMessageStore } from "@/stores";
import { extractFileName } from "@/utils";

/** pdfSettings が無いときは、職務経歴書に保存した設定で PDF を作る */
type ExportResumeVariables =
    | { resumeId: string; format: "markdown" }
    | { resumeId: string; format: "pdf"; pdfSettings?: PdfSettings };

const getSavedPdfSettings = async (resumeId: string): Promise<PdfSettings> => {
    await waitForPdfSettingsSaves();
    return (await getResumePdfSettings(resumeId)).data;
};

const requestFile = async (variables: ExportResumeVariables): Promise<ApiResponse<unknown>> => {
    const { resumeId, format } = variables;
    if (format === "markdown") {
        return exportResume(resumeId, { accept: "text/markdown, application/json", responseType: "blob" });
    }
    const pdfSettings = variables.pdfSettings ?? (await getSavedPdfSettings(resumeId));
    return exportResumeWithSettings(
        resumeId,
        { format, disposition: "attachment", pdfSettings: buildResumePdfSettingsPayload(pdfSettings) },
        { accept: "application/pdf, application/json", responseType: "blob" },
    );
};

export const useExportResume = (options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const queryClient = useQueryClient();

    return useMutation<ApiResponse<Blob>, ApiError, ExportResumeVariables>({
        // responseType が blob なので、本文は Blob で返る
        mutationFn: async (variables) => (await requestFile(variables)) as ApiResponse<Blob>,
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
