import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useCallback, useEffect, useRef, useState } from "react";
import { useDebouncedCallback } from "use-debounce";

import {
    buildResumePdfSettingsPayload,
    DEFAULT_RESUME_PDF_SETTINGS,
    isResumeNotFoundError,
    isSameResumePdfSettings,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { exportResumeWithSettings } from "@/lib/api/generated";
import type { ErrorResponse, PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { type ApiResponse, isAbortError, isApiError } from "@/lib/apiClient";
import { saveFile } from "@/lib/saveFile";
import { useErrorMessageStore } from "@/stores";
import { extractFileName } from "@/utils";

/**
 * PDF の書き出しの要求の Accept。今と同じ値にする
 */
const PDF_ACCEPT = "application/pdf, application/json";

/**
 * 設定を付けて PDF を書き出す。responseType が blob なので、本文は Blob で返る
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

/**
 * 失敗が職務経歴書の不存在なら、答えの本文を返す
 */
const readResumeNotFoundBody = (error: unknown): ErrorResponse | undefined =>
    isResumeNotFoundError(error) && isApiError(error) ? (error.data as ErrorResponse | undefined) : undefined;

/**
 * 職務経歴書PDFプレビューを管理するフック
 */
export const useResumePdfPreview = (options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const queryClient = useQueryClient();
    const onResumeNotFound = options?.onResumeNotFound;
    const [open, setOpen] = useState(false);
    const [resumeId, setResumeId] = useState<string | null>(null);
    const [settings, setSettings] = useState<PdfSettings>(DEFAULT_RESUME_PDF_SETTINGS);
    const [previewUrl, setPreviewUrl] = useState<string | null>(null);

    const previewUrlRef = useRef<string | null>(null);
    const previewAbortRef = useRef<AbortController | null>(null);
    const requestIdRef = useRef(0);
    const skipNextDebounceRef = useRef(false);
    const skipNextOpenEffectRef = useRef(false);

    /**
     * 現在保持しているプレビューURLを破棄する
     */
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

    /**
     * プレビュー状態を閉じて一時データを初期化する
     */
    const close = useCallback(() => {
        previewAbortRef.current?.abort();
        previewAbortRef.current = null;
        requestIdRef.current += 1;
        skipNextDebounceRef.current = false;
        skipNextOpenEffectRef.current = false;
        revokePreviewUrl();
        setOpen(false);
        setResumeId(null);
        setSettings(DEFAULT_RESUME_PDF_SETTINGS);
        resetPreviewMutation();
        resetExportMutation();
    }, [resetExportMutation, resetPreviewMutation, revokePreviewUrl]);

    /**
     * 不存在となった職務経歴書に関する表示状態を更新する
     */
    const handleResumeNotFound = useCallback(
        async (errorData: ErrorResponse) => {
            await queryClient.refetchQueries({ queryKey: ["getResumeList"], type: "active" });
            await onResumeNotFound?.(errorData);
        },
        [onResumeNotFound, queryClient],
    );

    /**
     * 現在の設定でPDFプレビューを生成する
     */
    const generatePreview = useCallback(
        async (targetResumeId: string, targetSettings: PdfSettings, openWhenReady = false) => {
            previewAbortRef.current?.abort();
            const controller = new AbortController();
            previewAbortRef.current = controller;
            const requestId = requestIdRef.current + 1;
            requestIdRef.current = requestId;

            try {
                const response = await generatePreviewAsync({
                    resumeId: targetResumeId,
                    settings: targetSettings,
                    signal: controller.signal,
                });

                if (requestId !== requestIdRef.current) {
                    return;
                }

                const blob = new Blob([response.data], { type: "application/pdf" });
                const url = URL.createObjectURL(blob);
                revokePreviewUrl();
                previewUrlRef.current = url;
                setPreviewUrl(url);
                if (openWhenReady) {
                    skipNextOpenEffectRef.current = true;
                    setOpen(true);
                }
                clearErrors();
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
        },
        [clearErrors, close, generatePreviewAsync, handleResumeNotFound, revokePreviewUrl],
    );
    const generatePreviewRef = useRef(generatePreview);

    useEffect(() => {
        generatePreviewRef.current = generatePreview;
    }, [generatePreview]);

    /**
     * PDFプレビュー生成を500ms遅延させる
     */
    const debouncedGeneratePreview = useDebouncedCallback((targetSettings?: PdfSettings) => {
        if (!resumeId || !targetSettings) return;
        void generatePreview(resumeId, targetSettings);
    }, 500);
    const debouncedGeneratePreviewRef = useRef(debouncedGeneratePreview);

    useEffect(() => {
        debouncedGeneratePreviewRef.current = debouncedGeneratePreview;
    }, [debouncedGeneratePreview]);

    /**
     * PDFプレビューを初期設定で開く
     */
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

    /**
     * PDF設定を変更する
     */
    const updateSettings = useCallback((nextSettings: PdfSettings) => {
        setSettings((currentSettings) =>
            isSameResumePdfSettings(currentSettings, nextSettings) ? currentSettings : nextSettings,
        );
    }, []);

    /**
     * debounceを待たずPDFプレビューを再生成する
     */
    const refresh = useCallback(() => {
        debouncedGeneratePreview.cancel();
        if (resumeId) {
            void generatePreview(resumeId, settings);
        }
    }, [debouncedGeneratePreview, generatePreview, resumeId, settings]);

    /**
     * PDF設定を初期値へ戻す
     */
    const resetSettings = useCallback(() => {
        skipNextDebounceRef.current = true;
        setSettings(DEFAULT_RESUME_PDF_SETTINGS);
        debouncedGeneratePreview.cancel();
    }, [debouncedGeneratePreview]);

    /**
     * 現在の設定でPDFをダウンロードする
     */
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
