import { useQuery } from "@tanstack/react-query";
import { useCallback, useEffect, useRef, useState } from "react";

import { toastMessage } from "@/config/messages";
import {
    AUTO_SAVE_REQUEST_OPTIONS,
    buildResumePdfSettingsPayload,
    DEFAULT_RESUME_PDF_SETTINGS,
    isSameResumePdfSettings,
} from "@/features/resume";
import { useDebouncedCallback } from "@/hooks";
import { getResumePdfSettings, updateResumePdfSettings } from "@/lib/api/generated";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useNotificationStore } from "@/stores";

const SAVE_DEBOUNCE_MS = 500;

interface EditedSettings {
    resumeId: string;
    settings: PdfSettings;
}

/** 古い設定があとから届いて残らないように、保存は1件ずつ順に送る。画面を開き直したときも、前の保存を待つ */
let saveQueue: Promise<void> = Promise.resolve();

/** 保存した設定を読み込む前に呼ぶ。送信中の保存を待たないと、変更する前の設定が返る */
export const waitForPdfSettingsSaves = (): Promise<void> => saveQueue;

/**
 * 職務経歴書ごとの PDF の設定を読み込み、変更を自動で保存する。
 * settings は、読み込みが終わるまで null になる。読み込めなかったときは初期値になり、変更は受け付けない
 */
export const useResumePdfSettings = (resumeId: string) => {
    const [edited, setEdited] = useState<EditedSettings | null>(null);
    const pendingRef = useRef<EditedSettings | null>(null);

    const { data, isError } = useQuery({
        queryKey: ["getResumePdfSettings", resumeId],
        queryFn: async () => {
            await waitForPdfSettingsSaves();
            return (await getResumePdfSettings(resumeId, AUTO_SAVE_REQUEST_OPTIONS)).data;
        },
        enabled: resumeId !== "",
        // 画面を開き直したときに、保存する前の設定を表示しない
        gcTime: 0,
    });

    const savePending = useCallback(() => {
        const pending = pendingRef.current;
        if (!pending) return;
        pendingRef.current = null;
        saveQueue = saveQueue.then(async () => {
            try {
                await updateResumePdfSettings(
                    pending.resumeId,
                    buildResumePdfSettingsPayload(pending.settings),
                    AUTO_SAVE_REQUEST_OPTIONS,
                );
            } catch {
                useNotificationStore.getState().setNotification(toastMessage.pdfSettingsSaveFailed, "error");
            }
        });
    }, []);
    const debouncedSavePending = useDebouncedCallback(savePending, SAVE_DEBOUNCE_MS);

    useEffect(() => savePending, [savePending, resumeId]);

    const current = edited?.resumeId === resumeId ? edited.settings : data;

    const updateSettings = (settings: PdfSettings) => {
        if (!current || isSameResumePdfSettings(current, settings)) return;
        const next = { resumeId, settings };
        setEdited(next);
        pendingRef.current = next;
        debouncedSavePending();
    };

    return {
        settings: current ?? (isError ? DEFAULT_RESUME_PDF_SETTINGS : null),
        isEditable: current !== undefined,
        updateSettings,
    };
};
