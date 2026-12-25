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
import { createSnsPlatform } from "@/lib/api/generated";
import type { SnsPlatformRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useCreateSnsPlatform = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof createSnsPlatform>>,
        ApiError,
        { tempId: string; payload: SnsPlatformRequest; isAutoSave?: boolean },
        { snapshot?: Resume["snsPlatforms"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ payload, isAutoSave }) =>
            createSnsPlatform(resumeId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ tempId }) => {
            useResumeStore.getState().clearEntryErrors(tempId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.snsPlatforms.find((e) => e.id === tempId) };
        },
        onSuccess: (response, { tempId, isAutoSave }, onMutateResult) => {
            const { snsPlatforms: serverSnsPlatforms, updatedAt } = toResume(response.data);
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
            const tempEntry = resume.snsPlatforms.find((e) => e.id === tempId);
            const editedEntry = tempEntry !== onMutateResult?.snapshot ? tempEntry : undefined;

            const createdSnsPlatform = serverSnsPlatforms.find(
                (ss) => !resume.snsPlatforms.some((ls) => ls.id === ss.id && ls.id !== tempId),
            );

            const localDirtyMap = new Map(
                resume.snsPlatforms.filter((s) => s.id !== tempId && dirtyEntryIds.has(s.id)).map((s) => [s.id, s]),
            );
            // 保存中に打った文字は、作成されたエントリーのIDで残す
            if (editedEntry && createdSnsPlatform)
                localDirtyMap.set(createdSnsPlatform.id, { ...editedEntry, id: createdSnsPlatform.id });

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverSnsPlatforms.map((s) => s.id));
            const localOnlyEntries = resume.snsPlatforms.filter((s) => s.id !== tempId && !serverIds.has(s.id));

            const mergedSnnPlatforms = serverSnsPlatforms.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalSnsPlatforms = [...localOnlyEntries, ...mergedSnnPlatforms];

            updateResumeFromServer({ snsPlatforms: finalSnsPlatforms, updatedAt });

            if (createdSnsPlatform) {
                replaceActiveEntryId(tempId, createdSnsPlatform.id);
            }

            removeDirtyEntryId(tempId);
            // 保存中に打った文字があれば、作成されたエントリーを未保存のまま残す
            if (editedEntry && createdSnsPlatform) addDirtyEntryId(createdSnsPlatform.id);
            if (!isAutoSave) setNotification("SNSを作成しました。", "success");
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
