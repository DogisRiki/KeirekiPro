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
import { updateSelfPromotion } from "@/lib/api/generated";
import type { SelfPromotionRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useUpdateSelfPromotion = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updateSelfPromotion>>,
        ApiError,
        { selfPromotionId: string; payload: SelfPromotionRequest; isAutoSave?: boolean },
        { snapshot?: Resume["selfPromotions"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ selfPromotionId, payload, isAutoSave }) =>
            updateSelfPromotion(resumeId, selfPromotionId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ selfPromotionId }) => {
            useResumeStore.getState().clearEntryErrors(selfPromotionId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.selfPromotions.find((e) => e.id === selfPromotionId) };
        },
        onSuccess: (response, { selfPromotionId, isAutoSave }, onMutateResult) => {
            const { selfPromotions: serverSelfPromotions, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            clearEntryErrors(selfPromotionId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.selfPromotions.some(
                (e) => e.id === selfPromotionId && e !== onMutateResult?.snapshot,
            );

            const localDirtyMap = new Map(
                resume.selfPromotions
                    .filter((s) => (s.id !== selfPromotionId || editedDuringSave) && dirtyEntryIds.has(s.id))
                    .map((s) => [s.id, s]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverSelfPromotions.map((s) => s.id));
            const localOnlyEntries = resume.selfPromotions.filter((s) => !serverIds.has(s.id));

            const mergedSelfPromotions = serverSelfPromotions.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalSelfPromotions = [...localOnlyEntries, ...mergedSelfPromotions];

            updateResumeFromServer({ selfPromotions: finalSelfPromotions, updatedAt });

            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(selfPromotionId);
            if (!isAutoSave) setNotification("自己PRを更新しました。", "success");
        },
        onError: async (error, { selfPromotionId, isAutoSave }) => {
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
                useResumeStore.getState().setEntryErrors(selfPromotionId, errorData.errors);
            }
        },
    });
};
