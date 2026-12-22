import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useCallback, useEffect, useRef, useState } from "react";

import {
    buildResumePdfSettingsPayload,
    DEFAULT_RESUME_PDF_SETTINGS,
    isResumeNotFoundError,
    isSameResumePdfSettings,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { useDebouncedCallback } from "@/hooks";
import { exportResumeWithSettings } from "@/lib/api/generated";
import type { ErrorResponse, PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { type ApiResponse, isAbortError, isApiError } from "@/lib/apiClient";
import { saveFile } from "@/lib/saveFile";
import { useErrorMessageStore } from "@/stores";
import { extractFileName } from "@/utils";

const PDF_ACCEPT = "application/pdf, application/json";

/**
 * openWhenReady が真なら、作り終えたときにプレビューを開く
 */
type PreviewRequest = { resumeId: string; settings: PdfSettings; openWhenReady: boolean };

/**
 * responseType が blob なので、本文は Blob で返る
 */
const requestPdf = async (
    resumeId: string,
    disposition: "inline" | "attachment",
    settings: PdfSettings,
    signal?: AbortSignal,
): Promise<ApiResponse<Blob>> => {
    const response: ApiResponse<unknown> = await exportResumeWithSettings(
        resumeId,
        { format: "pdf", disposition, pdfSettings: buildResumePdfSettingsPayload(settings) },
        { accept: PDF_ACCEPT, responseType: "blob", signal },
    );
    return response as ApiResponse<Blob>;
};

const readResumeNotFoundBody = (error: unknown): ErrorResponse | undefined =>
    isResumeNotFoundError(error) && isApiError(error) ? (error.data as ErrorResponse | undefined) : undefined;

export const useResumePdfPreview = (options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const queryClient = useQueryClient();
    const onResumeNotFound = options?.onResumeNotFound;
    const [open, setOpen] = useState(false);
    const [resumeId, setResumeId] = useState<string | null>(null);
    const [settings, setSettings] = useState<PdfSettings>(DEFAULT_RESUME_PDF_SETTINGS);
    const [previewUrl, setPreviewUrl] = useState<string | null>(null);

    const previewUrlRef = useRef<string | null>(null);
    // 作っている間だけ、作るのをやめるための AbortController を持つ
    const previewAbortRef = useRef<AbortController | null>(null);
    // 作っている間に求められた、最後のプレビュー
    const nextPreviewRef = useRef<PreviewRequest | null>(null);
    const skipNextDebounceRef = useRef(false);
    const skipNextOpenEffectRef = useRef(false);

    const revokePreviewUrl = useCallback(() => {
        if (previewUrlRef.current) {
            URL.revokeObjectURL(previewUrlRef.current);
            previewUrlRef.current = null;
        }
        setPreviewUrl(null);
    }, []);

    const {
        mutateAsync: generatePreviewAsync,
        reset: resetPreviewMutation,
        isPending: isPreviewPending,
    } = useMutation<ApiResponse<Blob>, unknown, { resumeId: string; settings: PdfSettings; signal: AbortSignal }>({
        mutationFn: ({ resumeId, settings, signal }) => requestPdf(resumeId, "inline", settings, signal),
    });

    const {
        mutateAsync: exportPdfAsync,
        reset: resetExportMutation,
        isPending: isExportPending,
    } = useMutation<ApiResponse<Blob>, unknown, { resumeId: string; settings: PdfSettings }>({
        mutationFn: ({ resumeId, settings }) => requestPdf(resumeId, "attachment", settings),
        onSuccess: (response) => {
            clearErrors();
            const fileName = extractFileName(response.headers.get("content-disposition") ?? undefined) ?? "resume.pdf";
            const blob = new Blob([response.data], { type: "application/pdf" });
            saveFile(blob, fileName);
        },
    });

    const close = useCallback(() => {
        previewAbortRef.current?.abort();
        previewAbortRef.current = null;
        nextPreviewRef.current = null;
        skipNextDebounceRef.current = false;
        skipNextOpenEffectRef.current = false;
        revokePreviewUrl();
        setOpen(false);
        setResumeId(null);
        setSettings(DEFAULT_RESUME_PDF_SETTINGS);
        resetPreviewMutation();
        resetExportMutation();
    }, [resetExportMutation, resetPreviewMutation, revokePreviewUrl]);

    const handleResumeNotFound = useCallback(
        async (errorData: ErrorResponse) => {
            await queryClient.refetchQueries({ queryKey: ["getResumeList"], type: "active" });
            await onResumeNotFound?.(errorData);
        },
        [onResumeNotFound, queryClient],
    );

    const showPreview = useCallback(
        (data: Blob, openWhenReady: boolean) => {
            const url = URL.createObjectURL(new Blob([data], { type: "application/pdf" }));
            revokePreviewUrl();
            previewUrlRef.current = url;
            setPreviewUrl(url);
            if (openWhenReady) {
                skipNextOpenEffectRef.current = true;
                setOpen(true);
            }
            clearErrors();
        },
        [clearErrors, revokePreviewUrl],
    );

    /**
     * サーバーは1人の利用者の PDF を1件ずつ作るので、作っている間に求められた分は、最後の1件だけを、作り終えてから求める。
     * 続けて設定を変えたときに、要らなくなった設定の PDF が、最後の設定の PDF を待たせないためである
     */
    const generatePreview = useCallback(
        async (targetResumeId: string, targetSettings: PdfSettings, openWhenReady = false) => {
            let request: PreviewRequest | null = { resumeId: targetResumeId, settings: targetSettings, openWhenReady };
            if (previewAbortRef.current) {
                nextPreviewRef.current = request;
                return;
            }
            const controller = new AbortController();
            previewAbortRef.current = controller;

            while (request) {
                try {
                    const response = await generatePreviewAsync({
                        resumeId: request.resumeId,
                        settings: request.settings,
                        signal: controller.signal,
                    });
                    if (controller.signal.aborted) {
                        return;
                    }
                    if (!nextPreviewRef.current) {
                        showPreview(response.data, request.openWhenReady);
                    }
                } catch (error) {
                    if (controller.signal.aborted) {
                        return;
                    }
                    // 次の1件があるときは、要らなくなった設定の失敗なので、プレビューを閉じずに次を求める
                    if (!nextPreviewRef.current && !isAbortError(error)) {
                        const errorData = readResumeNotFoundBody(error);
                        if (errorData) {
                            await handleResumeNotFound(errorData);
                        }
                        close();
                        return;
                    }
                }
                request = nextPreviewRef.current;
                nextPreviewRef.current = null;
            }
            previewAbortRef.current = null;
        },
        [close, generatePreviewAsync, handleResumeNotFound, showPreview],
    );
    const generatePreviewRef = useRef(generatePreview);

    useEffect(() => {
        generatePreviewRef.current = generatePreview;
    }, [generatePreview]);

    const debouncedGeneratePreview = useDebouncedCallback((targetSettings?: PdfSettings) => {
        if (!resumeId || !targetSettings) return;
        void generatePreview(resumeId, targetSettings);
    }, 500);
    const debouncedGeneratePreviewRef = useRef(debouncedGeneratePreview);

    useEffect(() => {
        debouncedGeneratePreviewRef.current = debouncedGeneratePreview;
    }, [debouncedGeneratePreview]);

    const openPreview = useCallback(
        (targetResumeId: string) => {
            close();
            clearErrors();
            setResumeId(targetResumeId);
            setSettings(DEFAULT_RESUME_PDF_SETTINGS);
            void generatePreview(targetResumeId, DEFAULT_RESUME_PDF_SETTINGS, true);
        },
        [clearErrors, close, generatePreview],
    );

    const updateSettings = useCallback((nextSettings: PdfSettings) => {
        setSettings((currentSettings) =>
            isSameResumePdfSettings(currentSettings, nextSettings) ? currentSettings : nextSettings,
        );
    }, []);

    const refresh = useCallback(() => {
        debouncedGeneratePreview.cancel();
        if (resumeId) {
            void generatePreview(resumeId, settings);
        }
    }, [debouncedGeneratePreview, generatePreview, resumeId, settings]);

    const resetSettings = useCallback(() => {
        skipNextDebounceRef.current = true;
        setSettings(DEFAULT_RESUME_PDF_SETTINGS);
        debouncedGeneratePreview.cancel();
    }, [debouncedGeneratePreview]);

    const exportPdf = useCallback(async () => {
        if (!resumeId) return;
        try {
            await exportPdfAsync({ resumeId, settings });
        } catch (error) {
            if (isAbortError(error)) {
                return;
            }
            const errorData = readResumeNotFoundBody(error);
            if (errorData) {
                await handleResumeNotFound(errorData);
            }
            close();
        }
    }, [close, exportPdfAsync, handleResumeNotFound, resumeId, settings]);

    useEffect(() => {
        if (!open || !resumeId) {
            return;
        }
        if (skipNextOpenEffectRef.current) {
            skipNextOpenEffectRef.current = false;
            return;
        }
        if (skipNextDebounceRef.current) {
            skipNextDebounceRef.current = false;
            void generatePreviewRef.current(resumeId, settings);
            return;
        }
        debouncedGeneratePreviewRef.current(settings);
    }, [open, resumeId, settings]);

    useEffect(() => {
        return () => {
            debouncedGeneratePreviewRef.current.cancel();
            previewAbortRef.current?.abort();
            if (previewUrlRef.current) {
                URL.revokeObjectURL(previewUrlRef.current);
            }
        };
    }, []);

    return {
        open,
        previewUrl,
        settings,
        isPending: isPreviewPending || isExportPending,
        openPreview,
        close,
        updateSettings,
        refresh,
        resetSettings,
        exportPdf,
    };
};
