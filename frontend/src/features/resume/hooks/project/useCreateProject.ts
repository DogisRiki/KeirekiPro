import { useMutation } from "@tanstack/react-query";

import {
    AUTO_SAVE_REQUEST_OPTIONS,
    ENTRY_MUTATION_SCOPE,
    isResumeNotFoundError,
    toResume,
    useResumeStore,
    type Resume,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { createProject } from "@/lib/api/generated";
import type { ProjectRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useCreateProject = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof createProject>>,
        ApiError,
        { tempId: string; payload: ProjectRequest; isAutoSave?: boolean },
        { snapshot?: Resume["projects"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ payload, isAutoSave }) =>
            createProject(resumeId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ tempId }) => {
            useResumeStore.getState().clearEntryErrors(tempId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.projects.find((e) => e.id === tempId) };
        },
        onSuccess: (response, { tempId, isAutoSave }, onMutateResult) => {
            const { projects: serverProjects, updatedAt } = toResume(response.data);
            const {
                resume,
                dirtyEntryIds,
                updateResumeFromServer,
                addDirtyEntryId,
                removeDirtyEntryId,
                replaceActiveEntryId,
                clearEntryErrors,
            } = useResumeStore.getState();

            clearEntryErrors(tempId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があれば、そのエントリーを控える(保存を始めたあとにエントリーが置き換わったか)
            const tempEntry = resume.projects.find((e) => e.id === tempId);
            const editedEntry = tempEntry !== onMutateResult?.snapshot ? tempEntry : undefined;

            const createdProject = serverProjects.find(
                (sp) => !resume.projects.some((lp) => lp.id === sp.id && lp.id !== tempId),
            );

            const localDirtyMap = new Map(
                resume.projects.filter((p) => p.id !== tempId && dirtyEntryIds.has(p.id)).map((p) => [p.id, p]),
            );
            // 保存中に打った文字は、作成されたエントリーのIDで残す
            if (editedEntry && createdProject)
                localDirtyMap.set(createdProject.id, { ...editedEntry, id: createdProject.id });

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverProjects.map((p) => p.id));
            const localOnlyEntries = resume.projects.filter((p) => p.id !== tempId && !serverIds.has(p.id));

            const mergedProjects = serverProjects.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalProjects = [...localOnlyEntries, ...mergedProjects];

            updateResumeFromServer({ projects: finalProjects, updatedAt });

            if (createdProject) {
                replaceActiveEntryId(tempId, createdProject.id);
            }

            removeDirtyEntryId(tempId);
            // 保存中に打った文字があれば、作成されたエントリーを未保存のまま残す
            if (editedEntry && createdProject) addDirtyEntryId(createdProject.id);
            if (!isAutoSave) setNotification("プロジェクトを作成しました。", "success");
        },
        onError: (error, { tempId }) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }

            const errorData = error.data as ErrorResponse | undefined;
            if (errorData?.errors) {
                useResumeStore.getState().setEntryErrors(tempId, errorData.errors);
            }
        },
    });
};
