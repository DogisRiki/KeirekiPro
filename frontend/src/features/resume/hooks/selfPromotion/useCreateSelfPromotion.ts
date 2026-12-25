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
import { createSelfPromotion } from "@/lib/api/generated";
import type { SelfPromotionRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useCreateSelfPromotion = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof createSelfPromotion>>,
        ApiError,
        { tempId: string; payload: SelfPromotionRequest; isAutoSave?: boolean },
        { snapshot?: Resume["selfPromotions"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ payload, isAutoSave }) =>
            createSelfPromotion(resumeId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ tempId }) => {
            useResumeStore.getState().clearEntryErrors(tempId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.selfPromotions.find((e) => e.id === tempId) };
        },
        onSuccess: (response, { tempId, isAutoSave }, onMutateResult) => {
            const { selfPromotions: serverSelfPromotions, updatedAt } = toResume(response.data);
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
            const tempEntry = resume.selfPromotions.find((e) => e.id === tempId);
            const editedEntry = tempEntry !== onMutateResult?.snapshot ? tempEntry : undefined;

            const createdSelfPromotion = serverSelfPromotions.find(
                (ss) => !resume.selfPromotions.some((ls) => ls.id === ss.id && ls.id !== tempId),
            );

            const localDirtyMap = new Map(
                resume.selfPromotions.filter((s) => s.id !== tempId && dirtyEntryIds.has(s.id)).map((s) => [s.id, s]),
            );
            // 保存中に打った文字は、作成されたエントリーのIDで残す
            if (editedEntry && createdSelfPromotion)
                localDirtyMap.set(createdSelfPromotion.id, { ...editedEntry, id: createdSelfPromotion.id });

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverSelfPromotions.map((s) => s.id));
            const localOnlyEntries = resume.selfPromotions.filter((s) => s.id !== tempId && !serverIds.has(s.id));

            const mergedSelfPromotions = serverSelfPromotions.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalSelfPromotions = [...localOnlyEntries, ...mergedSelfPromotions];

            updateResumeFromServer({ selfPromotions: finalSelfPromotions, updatedAt });

            if (createdSelfPromotion) {
                replaceActiveEntryId(tempId, createdSelfPromotion.id);
            }

            removeDirtyEntryId(tempId);
            // 保存中に打った文字があれば、作成されたエントリーを未保存のまま残す
            if (editedEntry && createdSelfPromotion) addDirtyEntryId(createdSelfPromotion.id);
            if (!isAutoSave) setNotification("自己PRを作成しました。", "success");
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
