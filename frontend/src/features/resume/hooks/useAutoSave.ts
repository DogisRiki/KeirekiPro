import dayjs from "dayjs";
import { useEffect } from "react";

import type { SectionName } from "@/features/resume";
import {
    AUTO_SAVE_INTERVAL_MS,
    BASIC_INFO_ENTRY_ID,
    buildPayloadForEntry,
    getResumeKey,
    isTempId,
    useResumeStore,
} from "@/features/resume";
import { useDebouncedCallback } from "@/hooks";

interface UseAutoSaveOptions {
    enabled: boolean;
    resumeId: string;
    updateBasicMutation: { mutate: (payload: any) => void; isPending: boolean };
    createCareerMutation: { mutate: (payload: any) => void; isPending: boolean };
    updateCareerMutation: { mutate: (payload: any) => void; isPending: boolean };
    createProjectMutation: { mutate: (payload: any) => void; isPending: boolean };
    updateProjectMutation: { mutate: (payload: any) => void; isPending: boolean };
    createCertificationMutation: { mutate: (payload: any) => void; isPending: boolean };
    updateCertificationMutation: { mutate: (payload: any) => void; isPending: boolean };
    createPortfolioMutation: { mutate: (payload: any) => void; isPending: boolean };
    updatePortfolioMutation: { mutate: (payload: any) => void; isPending: boolean };
    createSnsPlatformMutation: { mutate: (payload: any) => void; isPending: boolean };
    updateSnsPlatformMutation: { mutate: (payload: any) => void; isPending: boolean };
    createSelfPromotionMutation: { mutate: (payload: any) => void; isPending: boolean };
    updateSelfPromotionMutation: { mutate: (payload: any) => void; isPending: boolean };
}

const formatDateSafe = (date: string | null | undefined): string => {
    if (!date) return "";
    const parsed = dayjs(date);
    return parsed.isValid() ? parsed.format("YYYY-MM-DD") : "";
};

/**
 * 最後の編集から一定時間経過後に現在アクティブなエントリーのみを自動保存する
 */
export const useAutoSave = ({
    enabled,
    resumeId,
    updateBasicMutation,
    createCareerMutation,
    updateCareerMutation,
    createProjectMutation,
    updateProjectMutation,
    createCertificationMutation,
    updateCertificationMutation,
    createPortfolioMutation,
    updatePortfolioMutation,
    createSnsPlatformMutation,
    updateSnsPlatformMutation,
    createSelfPromotionMutation,
    updateSelfPromotionMutation,
}: UseAutoSaveOptions) => {
    const resume = useResumeStore((state) => state.resume);
    const isDirty = useResumeStore((state) => state.isDirty);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);

    const debouncedSave = useDebouncedCallback(() => {
        const { resume, activeSection, isDirty, activeEntryId, dirtyEntryIds } = useResumeStore.getState();

        if (!resume || !resumeId || !isDirty) {
            return;
        }

        const isPending =
            updateBasicMutation.isPending ||
            createCareerMutation.isPending ||
            updateCareerMutation.isPending ||
            createProjectMutation.isPending ||
            updateProjectMutation.isPending ||
            createCertificationMutation.isPending ||
            updateCertificationMutation.isPending ||
            createPortfolioMutation.isPending ||
            updatePortfolioMutation.isPending ||
            createSnsPlatformMutation.isPending ||
            updateSnsPlatformMutation.isPending ||
            createSelfPromotionMutation.isPending ||
            updateSelfPromotionMutation.isPending;

        if (isPending) {
            return;
        }

        if (activeSection === "basicInfo") {
            // 基本情報に未保存の変更が無いときは保存しない(ほかのエントリーだけが未保存のとき)
            if (!dirtyEntryIds.has(BASIC_INFO_ENTRY_ID)) return;
            updateBasicMutation.mutate({
                resumeName: resume.resumeName,
                date: formatDateSafe(resume.date),
                lastName: resume.lastName ?? "",
                firstName: resume.firstName ?? "",
            });
            return;
        }

        if (!activeEntryId || !dirtyEntryIds.has(activeEntryId)) {
            return;
        }

        const sectionKey = getResumeKey(activeSection);
        if (!sectionKey) return;

        const list = resume[sectionKey];
        const activeEntry = list.find((item) => item.id === activeEntryId);
        if (!activeEntry) return;

        const isNew = isTempId(activeEntryId);

        executeMutation(activeSection, activeEntry, activeEntryId, isNew, {
            createCareerMutation,
            updateCareerMutation,
            createProjectMutation,
            updateProjectMutation,
            createCertificationMutation,
            updateCertificationMutation,
            createPortfolioMutation,
            updatePortfolioMutation,
            createSnsPlatformMutation,
            updateSnsPlatformMutation,
            createSelfPromotionMutation,
            updateSelfPromotionMutation,
        });
    }, AUTO_SAVE_INTERVAL_MS);

    useEffect(() => {
        if (enabled && isDirty) {
            debouncedSave();
        }
    }, [enabled, resume, isDirty, activeEntryId, debouncedSave]);

    useEffect(() => {
        if (!enabled) {
            debouncedSave.cancel();
        }
    }, [enabled, debouncedSave]);
};

const executeMutation = (
    activeSection: SectionName,
    activeEntry: any,
    activeEntryId: string,
    isNew: boolean,
    mutations: {
        createCareerMutation: { mutate: (payload: any) => void };
        updateCareerMutation: { mutate: (payload: any) => void };
        createProjectMutation: { mutate: (payload: any) => void };
        updateProjectMutation: { mutate: (payload: any) => void };
        createCertificationMutation: { mutate: (payload: any) => void };
        updateCertificationMutation: { mutate: (payload: any) => void };
        createPortfolioMutation: { mutate: (payload: any) => void };
        updatePortfolioMutation: { mutate: (payload: any) => void };
        createSnsPlatformMutation: { mutate: (payload: any) => void };
        updateSnsPlatformMutation: { mutate: (payload: any) => void };
        createSelfPromotionMutation: { mutate: (payload: any) => void };
        updateSelfPromotionMutation: { mutate: (payload: any) => void };
    },
) => {
    switch (activeSection) {
        case "career":
            if (isNew) {
                mutations.createCareerMutation.mutate({
                    tempId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            } else {
                mutations.updateCareerMutation.mutate({
                    careerId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            }
            break;
        case "project":
            if (isNew) {
                mutations.createProjectMutation.mutate({
                    tempId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            } else {
                mutations.updateProjectMutation.mutate({
                    projectId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            }
            break;
        case "certification":
            if (isNew) {
                mutations.createCertificationMutation.mutate({
                    tempId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            } else {
                mutations.updateCertificationMutation.mutate({
                    certificationId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            }
            break;
        case "portfolio":
            if (isNew) {
                mutations.createPortfolioMutation.mutate({
                    tempId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            } else {
                mutations.updatePortfolioMutation.mutate({
                    portfolioId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            }
            break;
        case "snsPlatform":
            if (isNew) {
                mutations.createSnsPlatformMutation.mutate({
                    tempId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            } else {
                mutations.updateSnsPlatformMutation.mutate({
                    snsPlatformId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            }
            break;
        case "selfPromotion":
            if (isNew) {
                mutations.createSelfPromotionMutation.mutate({
                    tempId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            } else {
                mutations.updateSelfPromotionMutation.mutate({
                    selfPromotionId: activeEntryId,
                    payload: buildPayloadForEntry(activeSection, activeEntry),
                });
            }
            break;
    }
};
