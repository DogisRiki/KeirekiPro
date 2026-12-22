import { useMutation } from "@tanstack/react-query";

import {
    isResumeNotFoundError,
    toResume,
    useResumeStore,
    type Resume,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { createCertification } from "@/lib/api/generated";
import type { CertificationRequest, ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

export const useCreateCertification = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { setNotification } = useNotificationStore();

    return useMutation<
        Awaited<ReturnType<typeof createCertification>>,
        ApiError,
        { tempId: string; payload: CertificationRequest },
        { snapshot?: Resume["certifications"][number] }
    >({
        mutationFn: ({ payload }) => createCertification(resumeId, payload),
        onMutate: ({ tempId }) => {
            useResumeStore.getState().clearEntryErrors(tempId);
            // 保存を始めたときのエントリーを控える(保存中に打った文字を見分けるため)
            return { snapshot: useResumeStore.getState().resume?.certifications.find((e) => e.id === tempId) };
        },
        onSuccess: (response, { tempId }, onMutateResult) => {
            const { certifications: serverCertifications, updatedAt } = toResume(response.data);
            const {
                resume,
                dirtyEntryIds,
                updateResumeFromServer,
                addDirtyEntryId,
                removeDirtyEntryId,
                setActiveEntryId,
                clearEntryErrors,
            } = useResumeStore.getState();

            clearEntryErrors(tempId);

            if (!resume) return;

            // 保存中にこのエントリーへ打った文字があれば、そのエントリーを控える(保存を始めたあとにエントリーが置き換わったか)
            const tempEntry = resume.certifications.find((e) => e.id === tempId);
            const editedEntry = tempEntry !== onMutateResult?.snapshot ? tempEntry : undefined;

            const createdCertification = serverCertifications.find(
                (sc) => !resume.certifications.some((lc) => lc.id === sc.id && lc.id !== tempId),
            );

            const localDirtyMap = new Map(
                resume.certifications.filter((c) => c.id !== tempId && dirtyEntryIds.has(c.id)).map((c) => [c.id, c]),
            );
            // 保存中に打った文字は、作成されたエントリーのIDで残す
            if (editedEntry && createdCertification)
                localDirtyMap.set(createdCertification.id, { ...editedEntry, id: createdCertification.id });

            // サーバーに存在しないローカル専用エントリー（未保存の新規エントリー）を抽出
            const serverIds = new Set(serverCertifications.map((c) => c.id));
            const localOnlyEntries = resume.certifications.filter((c) => c.id !== tempId && !serverIds.has(c.id));

            const mergedCertifications = serverCertifications.map((serverEntry) => {
                const localDirty = localDirtyMap.get(serverEntry.id);
                return localDirty ?? serverEntry;
            });

            const finalCertifications = [...localOnlyEntries, ...mergedCertifications];

            updateResumeFromServer({ certifications: finalCertifications, updatedAt });

            if (createdCertification) {
                setActiveEntryId(createdCertification.id);
            }

            removeDirtyEntryId(tempId);
            // 保存中に打った文字があれば、作成されたエントリーを未保存のまま残す
            if (editedEntry && createdCertification) addDirtyEntryId(createdCertification.id);
            setNotification("資格を作成しました。", "success");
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
