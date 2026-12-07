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
import { updatePortfolio } from "@/lib/api/generated";
import type { PortfolioRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

/**
 * ポートフォリオ更新フック
 * @param resumeId 職務経歴書ID
 * @returns ポートフォリオ更新ミューテーション
 */
export const useUpdatePortfolio = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updatePortfolio>>,
        ApiError,
        { portfolioId: string; payload: PortfolioRequest },
        { snapshot?: Resume["portfolios"][number] }
    >({
        mutationFn: ({ portfolioId, payload }) => updatePortfolio(resumeId, portfolioId, payload),
        onMutate: ({ portfolioId }) => {
            // リクエスト開始時にエラーをクリア
            useResumeStore.getState().clearEntryErrors(portfolioId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.portfolios.find((e) => e.id === portfolioId) };
        },
        onSuccess: (response, { portfolioId }, onMutateResult) => {
            const { portfolios: serverPortfolios, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            // 保存完了したエントリーのエラーをクリア
            clearEntryErrors(portfolioId);

            if (!resume) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.portfolios.some(
                (e) => e.id === portfolioId && e !== onMutateResult?.snapshot,
            );

            // 保存したID以外で、編集中のエントリーをマップ化
            const localDirtyMap = new Map(
                resume.portfolios
                    .filter((p) => (p.id !== portfolioId || editedDuringSave) && dirtyEntryIds.has(p.id))
                    .map((p) => [p.id, p]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverPortfolios.map((p) => p.id));
            const localOnlyEntries = resume.portfolios.filter((p) => !serverIds.has(p.id));

            // サーバーデータをベースに、編集中のエントリーはローカルデータで上書き
            const mergedPortfolios = serverPortfolios.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            // ローカル専用エントリーを先頭に追加してマージ完了
            const finalPortfolios = [...localOnlyEntries, ...mergedPortfolios];

            // ストアを更新
            updateResumeFromServer({ portfolios: finalPortfolios, updatedAt });

            // 後処理: dirty状態のリセットと通知
            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(portfolioId);
            setNotification("ポートフォリオを更新しました。", "success");
        },
        onError: async (error, { portfolioId }) => {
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
                useResumeStore.getState().setEntryErrors(portfolioId, errorData.errors);
            }
        },
    });
};
