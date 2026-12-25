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
import { updatePortfolio } from "@/lib/api/generated";
import type { PortfolioRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useUpdatePortfolio = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updatePortfolio>>,
        ApiError,
        { portfolioId: string; payload: PortfolioRequest; isAutoSave?: boolean },
        { snapshot?: Resume["portfolios"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ portfolioId, payload, isAutoSave }) =>
            updatePortfolio(resumeId, portfolioId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ portfolioId }) => {
            useResumeStore.getState().clearEntryErrors(portfolioId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.portfolios.find((e) => e.id === portfolioId) };
        },
        onSuccess: (response, { portfolioId, isAutoSave }, onMutateResult) => {
            const { portfolios: serverPortfolios, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            clearEntryErrors(portfolioId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.portfolios.some(
                (e) => e.id === portfolioId && e !== onMutateResult?.snapshot,
            );

            const localDirtyMap = new Map(
                resume.portfolios
                    .filter((p) => (p.id !== portfolioId || editedDuringSave) && dirtyEntryIds.has(p.id))
                    .map((p) => [p.id, p]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverPortfolios.map((p) => p.id));
            const localOnlyEntries = resume.portfolios.filter((p) => !serverIds.has(p.id));

            const mergedPortfolios = serverPortfolios.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalPortfolios = [...localOnlyEntries, ...mergedPortfolios];

            updateResumeFromServer({ portfolios: finalPortfolios, updatedAt });

            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(portfolioId);
            if (!isAutoSave) setNotification("ポートフォリオを更新しました。", "success");
        },
        onError: async (error, { portfolioId, isAutoSave }) => {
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
                useResumeStore.getState().setEntryErrors(portfolioId, errorData.errors);
            }
        },
    });
};
