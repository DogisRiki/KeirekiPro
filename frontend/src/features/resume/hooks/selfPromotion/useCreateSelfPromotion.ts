import { useMutation } from "@tanstack/react-query";

import {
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

/**
 * 自己PR新規作成フック
 * @param resumeId 職務経歴書ID
 * @returns 自己PR新規作成ミューテーション
 */
export const useCreateSelfPromotion = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof createSelfPromotion>>,
        ApiError,
        { tempId: string; payload: SelfPromotionRequest },
        { snapshot?: Resume["selfPromotions"][number] }
    >({
        mutationFn: ({ payload }) => createSelfPromotion(resumeId, payload),
        onMutate: ({ tempId }) => {
            // リクエスト開始時にエラーをクリア
            useResumeStore.getState().clearEntryErrors(tempId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.selfPromotions.find((e) => e.id === tempId) };
        },
        onSuccess: (response, { tempId }, onMutateResult) => {
            const { selfPromotions: serverSelfPromotions, updatedAt } = toResume(response.data);
            const {
                resume,
                dirtyEntryIds,
                updateResumeFromServer,
                addDirtyEntryId,
                removeDirtyEntryId,
                setActiveEntryId,
                clearEntryErrors,
            } = useResumeStore.getState();

            // 保存完了したエントリーのエラーをクリア
            clearEntryErrors(tempId);

            if (!resume) return;

            // 保存中にこのエントリーへ打った文字があれば、そのエントリーを控える(保存を始めたあとにエントリーが置き換わったか)
            const tempEntry = resume.selfPromotions.find((e) => e.id === tempId);
            const editedEntry = tempEntry !== onMutateResult?.snapshot ? tempEntry : undefined;

            // サーバーから返された新規エントリーを特定
            const createdSelfPromotion = serverSelfPromotions.find(
                (ss) => !resume.selfPromotions.some((ls) => ls.id === ss.id && ls.id !== tempId),
            );

            // 保存した一時ID以外で、編集中のエントリーをマップ化
            const localDirtyMap = new Map(
                resume.selfPromotions.filter((s) => s.id !== tempId && dirtyEntryIds.has(s.id)).map((s) => [s.id, s]),
            );
            // 保存中に打った文字は、作成されたエントリーのIDで残す
            if (editedEntry && createdSelfPromotion)
                localDirtyMap.set(createdSelfPromotion.id, { ...editedEntry, id: createdSelfPromotion.id });

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverSelfPromotions.map((s) => s.id));
            const localOnlyEntries = resume.selfPromotions.filter((s) => s.id !== tempId && !serverIds.has(s.id));

            // サーバーデータをベースに、編集中のエントリーはローカルデータで上書き
            const mergedSelfPromotions = serverSelfPromotions.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            // ローカル専用エントリーを先頭に追加してマージ完了
            const finalSelfPromotions = [...localOnlyEntries, ...mergedSelfPromotions];

            // ストアを更新
            updateResumeFromServer({ selfPromotions: finalSelfPromotions, updatedAt });

            // 新規作成されたエントリーをアクティブに設定
            if (createdSelfPromotion) {
                setActiveEntryId(createdSelfPromotion.id);
            }

            // 後処理: dirty状態のリセットと通知
            removeDirtyEntryId(tempId);
            // 保存中に打った文字があれば、作成されたエントリーを未保存のまま残す
            if (editedEntry && createdSelfPromotion) addDirtyEntryId(createdSelfPromotion.id);
            setNotification("自己PRを作成しました。", "success");
        },
        onError: (error, { tempId }) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }

            // バリデーションエラーをストアに保存
            const errorData = error.data as ErrorResponse | undefined;
            if (errorData?.errors) {
                useResumeStore.getState().setEntryErrors(tempId, errorData.errors);
            }
        },
    });
};
