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
import { createCareer } from "@/lib/api/generated";
import type { CareerRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useCreateCareer = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof createCareer>>,
        ApiError,
        { tempId: string; payload: CareerRequest; isAutoSave?: boolean },
        { snapshot?: Resume["careers"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ payload, isAutoSave }) =>
            createCareer(resumeId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ tempId }) => {
            useResumeStore.getState().clearEntryErrors(tempId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.careers.find((e) => e.id === tempId) };
        },
        onSuccess: (response, { tempId, isAutoSave }, onMutateResult) => {
            const { careers: serverCareers, updatedAt } = toResume(response.data);
            const {
                resume,
                dirtyEntryIds,
                updateResumeFromServer,
                addDirtyEntryId,
                removeDirtyEntryId,
                replaceActiveEntryId,
                setSavedCompanyName,
                clearEntryErrors,
            } = useResumeStore.getState();

            clearEntryErrors(tempId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があれば、そのエントリーを控える(保存を始めたあとにエントリーが置き換わったか)
            const tempEntry = resume.careers.find((e) => e.id === tempId);
            const editedEntry = tempEntry !== onMutateResult?.snapshot ? tempEntry : undefined;

            const createdCareer = serverCareers.find(
                (sc) => !resume.careers.some((lc) => lc.id === sc.id && lc.id !== tempId),
            );

            const localDirtyMap = new Map(
                resume.careers.filter((c) => c.id !== tempId && dirtyEntryIds.has(c.id)).map((c) => [c.id, c]),
            );
            // 保存中に打った文字は、作成されたエントリーのIDで残す
            if (editedEntry && createdCareer)
                localDirtyMap.set(createdCareer.id, { ...editedEntry, id: createdCareer.id });

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverCareers.map((c) => c.id));
            const localOnlyEntries = resume.careers.filter((c) => c.id !== tempId && !serverIds.has(c.id));

            const mergedCareers = serverCareers.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalCareers = [...localOnlyEntries, ...mergedCareers];

            updateResumeFromServer({ careers: finalCareers, updatedAt });

            if (createdCareer) {
                replaceActiveEntryId(tempId, createdCareer.id);
                setSavedCompanyName(createdCareer.id, createdCareer.companyName);
            }

            removeDirtyEntryId(tempId);
            // 保存中に打った文字があれば、作成されたエントリーを未保存のまま残す
            if (editedEntry && createdCareer) addDirtyEntryId(createdCareer.id);
            if (!isAutoSave) setNotification("職歴を作成しました。", "success");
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
