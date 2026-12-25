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
import { updateProject } from "@/lib/api/generated";
import type { ProjectRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useUpdateProject = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updateProject>>,
        ApiError,
        { projectId: string; payload: ProjectRequest; isAutoSave?: boolean },
        { snapshot?: Resume["projects"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ projectId, payload, isAutoSave }) =>
            updateProject(resumeId, projectId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ projectId }) => {
            useResumeStore.getState().clearEntryErrors(projectId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.projects.find((e) => e.id === projectId) };
        },
        onSuccess: (response, { projectId, isAutoSave }, onMutateResult) => {
            const { projects: serverProjects, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            clearEntryErrors(projectId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.projects.some((e) => e.id === projectId && e !== onMutateResult?.snapshot);

            const localDirtyMap = new Map(
                resume.projects
                    .filter((p) => (p.id !== projectId || editedDuringSave) && dirtyEntryIds.has(p.id))
                    .map((p) => [p.id, p]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverProjects.map((p) => p.id));
            const localOnlyEntries = resume.projects.filter((p) => !serverIds.has(p.id));

            const mergedProjects = serverProjects.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalProjects = [...localOnlyEntries, ...mergedProjects];

            updateResumeFromServer({ projects: finalProjects, updatedAt });

            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(projectId);
            if (!isAutoSave) setNotification("プロジェクトを更新しました。", "success");
        },
        onError: async (error, { projectId, isAutoSave }) => {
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
                useResumeStore.getState().setEntryErrors(projectId, errorData.errors);
            }
        },
    });
};
