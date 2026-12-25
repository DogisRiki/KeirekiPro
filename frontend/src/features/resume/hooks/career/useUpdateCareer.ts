import { useMutation } from "@tanstack/react-query";

import {
    AUTO_SAVE_REQUEST_OPTIONS,
    ENTRY_MUTATION_SCOPE,
    isResumeNotFoundError,
    isSectionNotFoundError,
    syncResumeInfoFromServer,
    toResume,
    useResumeStore,
    type Resume,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { updateCareer } from "@/lib/api/generated";
import type { CareerRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useUpdateCareer = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updateCareer>>,
        ApiError,
        { careerId: string; payload: CareerRequest; isAutoSave?: boolean },
        { snapshot?: Resume["careers"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ careerId, payload, isAutoSave }) =>
            updateCareer(resumeId, careerId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ careerId }) => {
            useResumeStore.getState().clearEntryErrors(careerId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.careers.find((e) => e.id === careerId) };
        },
        onSuccess: (response, { careerId, isAutoSave }, onMutateResult) => {
            const { careers: serverCareers, projects: serverProjects, updatedAt } = toResume(response.data);
            const {
                resume,
                dirtyEntryIds,
                savedCompanyNames,
                updateResumeFromServer,
                removeDirtyEntryId,
                setSavedCompanyName,
                clearEntryErrors,
            } = useResumeStore.getState();

            clearEntryErrors(careerId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.careers.some((e) => e.id === careerId && e !== onMutateResult?.snapshot);

            const localDirtyMap = new Map(
                resume.careers
                    .filter((c) => (c.id !== careerId || editedDuringSave) && dirtyEntryIds.has(c.id))
                    .map((c) => [c.id, c]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverCareers.map((c) => c.id));
            const localOnlyEntries = resume.careers.filter((c) => !serverIds.has(c.id));

            const mergedCareers = serverCareers.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalCareers = [...localOnlyEntries, ...mergedCareers];

            // backend は、会社名を変更した職歴のプロジェクトの会社名も書き換える。未保存のプロジェクトに変更する前の
            // 会社名を残すと、次の保存で元に戻るので、backend の renamedCompany と同じ条件で書き換える
            const oldName = savedCompanyNames[careerId];
            const newName = serverCareers.find((c) => c.id === careerId)?.companyName;
            const isRenamed = newName !== undefined && !serverCareers.some((c) => c.companyName === oldName);
            const serverProjectMap = new Map(serverProjects.map((p) => [p.id, p]));
            const finalProjects = resume.projects.map((p) => {
                const serverProject = serverProjectMap.get(p.id);
                if (serverProject && !dirtyEntryIds.has(p.id)) return serverProject;
                return isRenamed && p.companyName === oldName ? { ...p, companyName: newName } : p;
            });

            updateResumeFromServer({ careers: finalCareers, projects: finalProjects, updatedAt });
            if (newName !== undefined) setSavedCompanyName(careerId, newName);

            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(careerId);
            if (!isAutoSave) setNotification("職歴を更新しました。", "success");
        },
        onError: async (error, { careerId, isAutoSave }) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }
            if (isSectionNotFoundError(error)) {
                await syncResumeInfoFromServer(resumeId, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined);
                return;
            }

            const errorData = error.data as ErrorResponse | undefined;
            if (errorData?.errors) {
                useResumeStore.getState().setEntryErrors(careerId, errorData.errors);
            }
        },
    });
};
