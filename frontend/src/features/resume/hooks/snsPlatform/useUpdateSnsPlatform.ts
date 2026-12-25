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
import { updateSnsPlatform } from "@/lib/api/generated";
import type { SnsPlatformRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useUpdateSnsPlatform = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updateSnsPlatform>>,
        ApiError,
        { snsPlatformId: string; payload: SnsPlatformRequest; isAutoSave?: boolean },
        { snapshot?: Resume["snsPlatforms"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ snsPlatformId, payload, isAutoSave }) =>
            updateSnsPlatform(resumeId, snsPlatformId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ snsPlatformId }) => {
            useResumeStore.getState().clearEntryErrors(snsPlatformId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.snsPlatforms.find((e) => e.id === snsPlatformId) };
        },
        onSuccess: (response, { snsPlatformId, isAutoSave }, onMutateResult) => {
            const { snsPlatforms: serverSnsPlatforms, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            clearEntryErrors(snsPlatformId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.snsPlatforms.some(
                (e) => e.id === snsPlatformId && e !== onMutateResult?.snapshot,
            );

            const localDirtyMap = new Map(
                resume.snsPlatforms
                    .filter((s) => (s.id !== snsPlatformId || editedDuringSave) && dirtyEntryIds.has(s.id))
                    .map((s) => [s.id, s]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverSnsPlatforms.map((s) => s.id));
            const localOnlyEntries = resume.snsPlatforms.filter((s) => !serverIds.has(s.id));

            const mergedSnsPlatforms = serverSnsPlatforms.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalSnsPlatforms = [...localOnlyEntries, ...mergedSnsPlatforms];

            updateResumeFromServer({ snsPlatforms: finalSnsPlatforms, updatedAt });

            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(snsPlatformId);
            if (!isAutoSave) setNotification("SNSを更新しました。", "success");
        },
        onError: async (error, { snsPlatformId, isAutoSave }) => {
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
                useResumeStore.getState().setEntryErrors(snsPlatformId, errorData.errors);
            }
        },
    });
};
