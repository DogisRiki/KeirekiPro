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
import { updateCertification } from "@/lib/api/generated";
import type { CertificationRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useUpdateCertification = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof updateCertification>>,
        ApiError,
        { certificationId: string; payload: CertificationRequest; isAutoSave?: boolean },
        { snapshot?: Resume["certifications"][number] }
    >({
        scope: ENTRY_MUTATION_SCOPE,
        mutationFn: ({ certificationId, payload, isAutoSave }) =>
            updateCertification(resumeId, certificationId, payload, isAutoSave ? AUTO_SAVE_REQUEST_OPTIONS : undefined),
        onMutate: ({ certificationId }) => {
            useResumeStore.getState().clearEntryErrors(certificationId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.certifications.find((e) => e.id === certificationId) };
        },
        onSuccess: (response, { certificationId, isAutoSave }, onMutateResult) => {
            const { certifications: serverCertifications, updatedAt } = toResume(response.data);
            const { resume, dirtyEntryIds, updateResumeFromServer, removeDirtyEntryId, clearEntryErrors } =
                useResumeStore.getState();

            clearEntryErrors(certificationId);

            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (resume?.id !== resumeId) return;

            // 保存中にこのエントリーへ打った文字があるか(保存を始めたあとにエントリーが置き換わったか)
            const editedDuringSave = resume.certifications.some(
                (e) => e.id === certificationId && e !== onMutateResult?.snapshot,
            );

            const localDirtyMap = new Map(
                resume.certifications
                    .filter((c) => (c.id !== certificationId || editedDuringSave) && dirtyEntryIds.has(c.id))
                    .map((c) => [c.id, c]),
            );

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverCertifications.map((c) => c.id));
            const localOnlyEntries = resume.certifications.filter((c) => !serverIds.has(c.id));

            const mergedCertifications = serverCertifications.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalCertifications = [...localOnlyEntries, ...mergedCertifications];

            updateResumeFromServer({ certifications: finalCertifications, updatedAt });

            // 保存中に打った文字があれば、未保存のまま残す
            if (!editedDuringSave) removeDirtyEntryId(certificationId);
            if (!isAutoSave) setNotification("資格を更新しました。", "success");
        },
        onError: async (error, { certificationId, isAutoSave }) => {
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
                useResumeStore.getState().setEntryErrors(certificationId, errorData.errors);
            }
        },
    });
};
