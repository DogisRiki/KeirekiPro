import { useMutation } from "@tanstack/react-query";

import {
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

/**
 * プロジェクト更新フック
 * @param resumeId 職務経歴書ID
 * @returns プロジェクト更新ミューテーション
 */
export const useUpdateProject = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updateProject>>,
        ApiError,
        { projectId: string; payload: ProjectRequest },
        { snapshot?: Resume["projects"][number] }
    >({
        mutationFn: ({ projectId, payload }) => updateProject(resumeId, projectId, payload),
        onMutate: ({ projectId }) => {
            // リクエスト開始時にエラーをクリア
            useResumeStore.getState().clearEntryErrors(projectId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.projects.find((e) => e.id === projectId) };
        },
        onSuccess: (response, { projectId }, onMutateResult) => {
            const { projects: serverProjects, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            // 保存完了したエントリーのエラーをクリア
            clearEntryErrors(projectId);

            if (!resume) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.projects.some((e) => e.id === projectId && e !== onMutateResult?.snapshot);

            // 保存したID以外で、編集中のエントリーをマップ化
            const localDirtyMap = new Map(
                resume.projects
                    .filter((p) => (p.id !== projectId || editedDuringSave) && dirtyEntryIds.has(p.id))
                    .map((p) => [p.id, p]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverProjects.map((p) => p.id));
            const localOnlyEntries = resume.projects.filter((p) => !serverIds.has(p.id));

            // サーバーデータをベースに、編集中のエントリーはローカルデータで上書き
            const mergedProjects = serverProjects.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            // ローカル専用エントリーを先頭に追加してマージ完了
            const finalProjects = [...localOnlyEntries, ...mergedProjects];

            // ストアを更新
            updateResumeFromServer({ projects: finalProjects, updatedAt });

            // 後処理: dirty状態のリセットと通知
            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(projectId);
            setNotification("プロジェクトを更新しました。", "success");
        },
        onError: async (error, { projectId }) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }
            if (isSectionNotFoundError(error)) {
                await syncResumeInfoFromServer(resumeId);
                return;
            }

            // バリデーションエラーをストアに保存
            const errorData = error.data as ErrorResponse | undefined;
            if (errorData?.errors) {
                useResumeStore.getState().setEntryErrors(projectId, errorData.errors);
            }
        },
    });
};
