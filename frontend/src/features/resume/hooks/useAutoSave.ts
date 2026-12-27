import { useIsMutating, useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef } from "react";

import type { SaveEntry } from "@/features/resume";
import {
    AUTO_SAVE_INTERVAL_MS,
    BASIC_INFO_ENTRY_ID,
    DELETE_ENTRY_MUTATION_KEY,
    isEntryComplete,
    OCCUPATION_ENTRY_ID,
    SUMMARY_ENTRY_ID,
    useResumeStore,
    WORKING_CONDITIONS_ENTRY_ID,
} from "@/features/resume";
import { useDebouncedCallback } from "@/hooks";

interface UseAutoSaveOptions {
    enabled: boolean;
    saveEntry: SaveEntry;
}

const findNextEntryId = (attemptedIds: Set<string>): string | undefined => {
    const { resume, dirtyEntryIds, saveFailures } = useResumeStore.getState();
    if (!resume) return undefined;
    return [...dirtyEntryIds].find(
        (id) => !attemptedIds.has(id) && saveFailures[id] !== "rejected" && isEntryComplete(resume, id),
    );
};

/**
 * 未保存で必須項目がそろっているエントリーを、すべて1件ずつ自動保存する。
 * 保存するのは、最後の入力から AUTO_SAVE_INTERVAL_MS が経ったときと、未保存のエントリーから別のエントリーかタブへ移ったとき。
 * 返す関数は、保存に失敗したエントリーも含めて、待たずに保存する
 */
export const useAutoSave = ({ enabled, saveEntry }: UseAutoSaveOptions): (() => void) => {
    const queryClient = useQueryClient();
    const resume = useResumeStore((state) => state.resume);
    const isDirty = useResumeStore((state) => state.isDirty);
    const isSaving = useResumeStore((state) => state.savingEntryId !== null);
    const selectedEntryId = useResumeStore(({ activeSection, activeEntryId }) => {
        if (activeSection === "basicInfo") return BASIC_INFO_ENTRY_ID;
        if (activeSection === "workingConditions") return WORKING_CONDITIONS_ENTRY_ID;
        return activeSection === "summary" ? SUMMARY_ENTRY_ID : activeEntryId;
    });
    const isDeleting = useIsMutating({ mutationKey: DELETE_ENTRY_MUTATION_KEY }) > 0;

    const latestRef = useRef({ enabled, saveEntry });
    const isFlushingRef = useRef(false);
    const isWaitingRef = useRef(false);
    const attemptedIdsRef = useRef(new Set<string>());

    useEffect(() => {
        latestRef.current = { enabled, saveEntry };
        return () => {
            latestRef.current = { enabled: false, saveEntry };
        };
    }, [enabled, saveEntry]);

    const saveAll = async () => {
        // 今の自動保存の間に1回保存したエントリーも、そのあと編集されていればもう一度保存する
        attemptedIdsRef.current.clear();
        if (isFlushingRef.current) return;

        if (useResumeStore.getState().savingEntryId !== null) {
            isWaitingRef.current = true;
            return;
        }

        isFlushingRef.current = true;
        while (latestRef.current.enabled) {
            // 削除中のエントリーを保存すると、削除したあとに存在しないエントリーを更新することになる
            if (queryClient.isMutating({ mutationKey: DELETE_ENTRY_MUTATION_KEY }) > 0) {
                isWaitingRef.current = true;
                break;
            }
            const entryId = findNextEntryId(attemptedIdsRef.current);
            if (entryId === undefined) break;
            attemptedIdsRef.current.add(entryId);
            await latestRef.current.saveEntry(entryId);
            if (useResumeStore.getState().saveFailures[entryId] === "connection") break;
        }
        isFlushingRef.current = false;
    };

    const debouncedSaveAll = useDebouncedCallback(() => void saveAll(), AUTO_SAVE_INTERVAL_MS);

    useEffect(() => {
        if (enabled && isDirty) {
            debouncedSaveAll();
        }
    }, [enabled, resume, isDirty, debouncedSaveAll]);

    const saveAllRef = useRef(saveAll);
    useEffect(() => {
        saveAllRef.current = saveAll;
    });

    const previousEntryIdRef = useRef(selectedEntryId);
    useEffect(() => {
        const previousEntryId = previousEntryIdRef.current;
        previousEntryIdRef.current = selectedEntryId;
        if (previousEntryId === selectedEntryId || previousEntryId === null) return;
        const { dirtyEntryIds } = useResumeStore.getState();
        // 職種の入力欄は「基本」のタブにある
        const isOccupationLeft = previousEntryId === BASIC_INFO_ENTRY_ID && dirtyEntryIds.has(OCCUPATION_ENTRY_ID);
        if (dirtyEntryIds.has(previousEntryId) || isOccupationLeft) {
            void saveAllRef.current();
        }
    }, [selectedEntryId]);

    const isBusy = isSaving || isDeleting;
    useEffect(() => {
        if (!isBusy && isWaitingRef.current) {
            isWaitingRef.current = false;
            void saveAllRef.current();
        }
    }, [isBusy]);

    return () => {
        useResumeStore.getState().clearSaveFailures();
        void saveAll();
    };
};
