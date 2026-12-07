import { useMutation } from "@tanstack/react-query";
import type { AxiosError, AxiosResponse } from "axios";

import {
    deleteCertification,
    isResumeNotFoundError,
    isSectionNotFoundError,
    syncResumeInfoFromServer,
    useResumeStore,
    type ResumeNotFoundHandler,
} from "@/features/resume";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import type { ErrorResponse } from "@/types";

/**
 * 資格削除フック
 * @param resumeId 職務経歴書ID
 * @returns 資格削除ミューテーション
 */
export const useDeleteCertification = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { removeEntry, setActiveEntryId } = useResumeStore();

    return useMutation<AxiosResponse<void>, AxiosError<ErrorResponse>, string>({
        mutationFn: (certificationId) => deleteCertification(resumeId, certificationId),
        onMutate: () => {
            // リクエスト開始時にエラーをクリア
            clearErrors();
        },
        onSuccess: (_, certificationId) => {
            // エラーをクリア
            clearErrors();
            // ローカルストアから削除したエントリーを除外（未保存の印とエラーも外す）
            removeEntry("certifications", certificationId);
            // 削除したエントリーを選択中だったときだけ選択を解除する
            if (useResumeStore.getState().activeEntryId === certificationId) {
                setActiveEntryId(null);
            }
            setNotification("資格を削除しました。", "success");
        },
        onError: async (error) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }
            if (isSectionNotFoundError(error)) {
                await syncResumeInfoFromServer(resumeId);
            }
        },
    });
};
