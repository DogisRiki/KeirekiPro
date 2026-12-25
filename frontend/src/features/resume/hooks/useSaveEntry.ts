import { onlineManager } from "@tanstack/react-query";

import type { Resume, ResumeNotFoundHandler } from "@/features/resume";
import {
    BASIC_INFO_ENTRY_ID,
    buildPayloadForEntry,
    findListEntry,
    formatDateSafe,
    isTempId,
    useCreateCareer,
    useCreateCertification,
    useCreatePortfolio,
    useCreateProject,
    useCreateSelfPromotion,
    useCreateSnsPlatform,
    useResumeStore,
    useUpdateCareer,
    useUpdateCertification,
    useUpdatePortfolio,
    useUpdateProject,
    useUpdateResumeBasic,
    useUpdateSelfPromotion,
    useUpdateSnsPlatform,
} from "@/features/resume";
import { isAbortError, isApiError } from "@/lib/apiClient";
import { isConnectionError } from "@/lib/apiErrorHandler";

export type SaveEntry = (entryId: string, options?: { isAutoSave?: boolean }) => Promise<void>;

const isServerFailure = (error: unknown) => isConnectionError(error) || (isApiError(error) && error.status >= 500);

const serializeBasicInfo = ({ resumeName, date, lastName, firstName }: Resume) =>
    JSON.stringify([resumeName, date, lastName, firstName]);

/**
 * エントリー(基本情報は BASIC_INFO_ENTRY_ID)を1つ保存する関数を返す。
 * 失敗したときは例外を投げず、resumeStore の saveFailures に理由を書く。ほかの保存が進行中のときは何もしない
 */
export const useSaveEntry = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }): SaveEntry => {
    const updateBasic = useUpdateResumeBasic(resumeId, options);
    const createCareer = useCreateCareer(resumeId, options);
    const updateCareer = useUpdateCareer(resumeId, options);
    const createProject = useCreateProject(resumeId, options);
    const updateProject = useUpdateProject(resumeId, options);
    const createCertification = useCreateCertification(resumeId, options);
    const updateCertification = useUpdateCertification(resumeId, options);
    const createPortfolio = useCreatePortfolio(resumeId, options);
    const updatePortfolio = useUpdatePortfolio(resumeId, options);
    const createSnsPlatform = useCreateSnsPlatform(resumeId, options);
    const updateSnsPlatform = useUpdateSnsPlatform(resumeId, options);
    const createSelfPromotion = useCreateSelfPromotion(resumeId, options);
    const updateSelfPromotion = useUpdateSelfPromotion(resumeId, options);

    const sendBasicInfo = (resume: Resume, isAutoSave: boolean): Promise<unknown> =>
        updateBasic.mutateAsync({
            resumeName: resume.resumeName,
            date: formatDateSafe(resume.date),
            lastName: resume.lastName ?? "",
            firstName: resume.firstName ?? "",
            isAutoSave,
        });

    const sendListEntry = (
        { section, entry }: NonNullable<ReturnType<typeof findListEntry>>,
        isAutoSave: boolean,
    ): Promise<unknown> => {
        const { id } = entry;
        const isNew = isTempId(id);
        const request = { payload: buildPayloadForEntry(section, entry), isAutoSave };
        switch (section) {
            case "career":
                return isNew
                    ? createCareer.mutateAsync({ tempId: id, ...request })
                    : updateCareer.mutateAsync({ careerId: id, ...request });
            case "project":
                return isNew
                    ? createProject.mutateAsync({ tempId: id, ...request })
                    : updateProject.mutateAsync({ projectId: id, ...request });
            case "certification":
                return isNew
                    ? createCertification.mutateAsync({ tempId: id, ...request })
                    : updateCertification.mutateAsync({ certificationId: id, ...request });
            case "portfolio":
                return isNew
                    ? createPortfolio.mutateAsync({ tempId: id, ...request })
                    : updatePortfolio.mutateAsync({ portfolioId: id, ...request });
            case "snsPlatform":
                return isNew
                    ? createSnsPlatform.mutateAsync({ tempId: id, ...request })
                    : updateSnsPlatform.mutateAsync({ snsPlatformId: id, ...request });
            case "selfPromotion":
                return isNew
                    ? createSelfPromotion.mutateAsync({ tempId: id, ...request })
                    : updateSelfPromotion.mutateAsync({ selfPromotionId: id, ...request });
        }
    };

    return async (entryId, { isAutoSave = false } = {}) => {
        const { resume, savingEntryId, startSaving, finishSaving, setSaveFailure } = useResumeStore.getState();
        if (resume?.id !== resumeId || savingEntryId !== null) return;

        const location = findListEntry(resume, entryId);
        if (!location && entryId !== BASIC_INFO_ENTRY_ID) return;

        // オフラインの間は、送った要求が通信の復帰まで終わらず、保存できないことが画面に出ない
        if (isAutoSave && !onlineManager.isOnline()) {
            setSaveFailure(entryId, "connection");
            return;
        }

        startSaving(entryId);
        try {
            await (location ? sendListEntry(location, isAutoSave) : sendBasicInfo(resume, isAutoSave));
        } catch (error) {
            const current = useResumeStore.getState();
            if (!isAbortError(error) && current.resume?.id === resumeId && current.dirtyEntryIds.has(entryId)) {
                const editedDuringSave = location
                    ? findListEntry(current.resume, entryId)?.entry !== location.entry
                    : serializeBasicInfo(current.resume) !== serializeBasicInfo(resume);
                const failure = isServerFailure(error) ? "connection" : "rejected";
                // 受け付けられなかった内容を保存中に編集したときは、編集後の内容を自動保存で送る
                if (failure === "connection" || !editedDuringSave) setSaveFailure(entryId, failure);
            }
        } finally {
            finishSaving();
        }
    };
};
