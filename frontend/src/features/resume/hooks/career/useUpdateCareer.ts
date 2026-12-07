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
import { updateCareer } from "@/lib/api/generated";
import type { CareerRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

/**
 * 職歴更新フック
 * @param resumeId 職務経歴書ID
 * @returns 職歴更新ミューテーション
 */
export const useUpdateCareer = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updateCareer>>,
        ApiError,
        { careerId: string; payload: CareerRequest },
        { snapshot?: Resume["careers"][number] }
    >({
        mutationFn: ({ careerId, payload }) => updateCareer(resumeId, careerId, payload),
        onMutate: ({ careerId }) => {
            // リクエスト開始時にエラーをクリア
            useResumeStore.getState().clearEntryErrors(careerId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.careers.find((e) => e.id === careerId) };
        },
        onSuccess: (response, { careerId }, onMutateResult) => {
            const { careers: serverCareers, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            // 保存完了したエントリーのエラーをクリア
            clearEntryErrors(careerId);

            if (!resume) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.careers.some((e) => e.id === careerId && e !== onMutateResult?.snapshot);

            // 保存したID以外で、編集中のエントリーをマップ化
            const localDirtyMap = new Map(
                resume.careers
                    .filter((c) => (c.id !== careerId || editedDuringSave) && dirtyEntryIds.has(c.id))
                    .map((c) => [c.id, c]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverCareers.map((c) => c.id));
            const localOnlyEntries = resume.careers.filter((c) => !serverIds.has(c.id));

            // サーバーデータをベースに、編集中のエントリーはローカルデータで上書き
            const mergedCareers = serverCareers.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            // ローカル専用エントリーを先頭に追加してマージ完了
            const finalCareers = [...localOnlyEntries, ...mergedCareers];

            // ストアを更新
            updateResumeFromServer({ careers: finalCareers, updatedAt });

            // 後処理: dirty状態のリセットと通知
            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(careerId);
            setNotification("職歴を更新しました。", "success");
        },
        onError: async (error, { careerId }) => {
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
                useResumeStore.getState().setEntryErrors(careerId, errorData.errors);
            }
        },
    });
};
