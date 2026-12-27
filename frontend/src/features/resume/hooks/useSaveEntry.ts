import { onlineManager } from "@tanstack/react-query";

import type { Resume, ResumeNotFoundHandler } from "@/features/resume";
import {
    buildPayloadForEntry,
    findListEntry,
    formatDateSafe,
    isSingleEntryId,
    isTempId,
    OCCUPATION_ENTRY_ID,
    SUMMARY_ENTRY_ID,
    useCreateCareer,
    useCreateCertification,
    useCreatePortfolio,
    useCreateProject,
    useCreateSelfPromotion,
    useCreateSnsPlatform,
    useResumeStore,
    useUpdateCareer,
    useUpdateCertification,
    useUpdateOccupation,
    useUpdatePortfolio,
    useUpdateProject,
    useUpdateResumeBasic,
    useUpdateResumeSummary,
    useUpdateSelfPromotion,
    useUpdateSnsPlatform,
    useUpdateWorkingConditions,
    WORKING_CONDITIONS_ENTRY_ID,
} from "@/features/resume";
import { isAbortError, isApiError } from "@/lib/apiClient";
import { isConnectionError } from "@/lib/apiErrorHandler";

export type SaveEntry = (entryId: string) => Promise<void>;

const isServerFailure = (error: unknown) => isConnectionError(error) || (isApiError(error) && error.status >= 500);

const serializeSingleEntry = (entryId: string, resume: Resume) => {
    const { resumeName, date, lastName, firstName, summary, workingConditions, occupation } = resume;
    if (entryId === SUMMARY_ENTRY_ID) return summary;
    if (entryId === OCCUPATION_ENTRY_ID) return occupation;
    return JSON.stringify(
        entryId === WORKING_CONDITIONS_ENTRY_ID ? workingConditions : [resumeName, date, lastName, firstName],
    );
};

/**
 * エントリー(基本情報は BASIC_INFO_ENTRY_ID、職務要約は SUMMARY_ENTRY_ID、稼働条件は WORKING_CONDITIONS_ENTRY_ID、
 * 職種は OCCUPATION_ENTRY_ID)を1つ保存する関数を返す。
 * 失敗したときは例外を投げず、resumeStore の saveFailures に理由を書く。ほかの保存が進行中のときは何もしない
 */
export const useSaveEntry = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }): SaveEntry => {
    const updateBasic = useUpdateResumeBasic(resumeId, options);
    const updateSummary = useUpdateResumeSummary(resumeId, options);
    const updateWorkingConditions = useUpdateWorkingConditions(resumeId, options);
    const updateOccupation = useUpdateOccupation(resumeId, options);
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

    const sendBasicInfo = (resume: Resume): Promise<unknown> =>
        updateBasic.mutateAsync({
            resumeName: resume.resumeName,
            date: formatDateSafe(resume.date),
            lastName: resume.lastName ?? "",
            firstName: resume.firstName ?? "",
        });

    const sendSingleEntry = (entryId: string, resume: Resume): Promise<unknown> => {
        switch (entryId) {
            case SUMMARY_ENTRY_ID:
                return updateSummary.mutateAsync({ summary: resume.summary });
            case WORKING_CONDITIONS_ENTRY_ID:
                return updateWorkingConditions.mutateAsync(resume.workingConditions);
            case OCCUPATION_ENTRY_ID:
                return updateOccupation.mutateAsync({ occupation: resume.occupation });
            default:
                return sendBasicInfo(resume);
        }
    };

    const sendListEntry = ({ section, entry }: NonNullable<ReturnType<typeof findListEntry>>): Promise<unknown> => {
        const { id } = entry;
        const isNew = isTempId(id);
        const payload = buildPayloadForEntry(section, entry);
        switch (section) {
            case "career":
                return isNew
                    ? createCareer.mutateAsync({ tempId: id, payload })
                    : updateCareer.mutateAsync({ careerId: id, payload });
            case "project":
                return isNew
                    ? createProject.mutateAsync({ tempId: id, payload })
                    : updateProject.mutateAsync({ projectId: id, payload });
            case "certification":
                return isNew
                    ? createCertification.mutateAsync({ tempId: id, payload })
                    : updateCertification.mutateAsync({ certificationId: id, payload });
            case "portfolio":
                return isNew
                    ? createPortfolio.mutateAsync({ tempId: id, payload })
                    : updatePortfolio.mutateAsync({ portfolioId: id, payload });
            case "snsPlatform":
                return isNew
                    ? createSnsPlatform.mutateAsync({ tempId: id, payload })
                    : updateSnsPlatform.mutateAsync({ snsPlatformId: id, payload });
            case "selfPromotion":
                return isNew
                    ? createSelfPromotion.mutateAsync({ tempId: id, payload })
                    : updateSelfPromotion.mutateAsync({ selfPromotionId: id, payload });
        }
    };

    return async (entryId) => {
        const { resume, savingEntryId, startSaving, finishSaving, setSaveFailure } = useResumeStore.getState();
        if (resume?.id !== resumeId || savingEntryId !== null) return;

        const location = findListEntry(resume, entryId);
        if (!location && !isSingleEntryId(entryId)) return;

        // オフラインの間は、送った要求が通信の復帰まで終わらず、保存できないことが画面に出ない
        if (!onlineManager.isOnline()) {
            setSaveFailure(entryId, "connection");
            return;
        }

        startSaving(entryId);
        try {
            await (location ? sendListEntry(location) : sendSingleEntry(entryId, resume));
        } catch (error) {
            const current = useResumeStore.getState();
            if (!isAbortError(error) && current.resume?.id === resumeId && current.dirtyEntryIds.has(entryId)) {
                const editedDuringSave = location
                    ? findListEntry(current.resume, entryId)?.entry !== location.entry
                    : serializeSingleEntry(entryId, current.resume) !== serializeSingleEntry(entryId, resume);
                const failure = isServerFailure(error) ? "connection" : "rejected";
                // 受け付けられなかった内容を保存中に編集したときは、編集後の内容を自動保存で送る
                if (failure === "connection" || !editedDuringSave) setSaveFailure(entryId, failure);
            }
        } finally {
            finishSaving();
        }
    };
};
