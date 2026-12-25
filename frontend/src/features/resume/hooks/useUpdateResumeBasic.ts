import { useMutation } from "@tanstack/react-query";

import {
    AUTO_SAVE_REQUEST_OPTIONS,
    BASIC_INFO_ENTRY_ID,
    isResumeNotFoundError,
    type Resume,
    type ResumeNotFoundHandler,
    toResume,
    useResumeStore,
} from "@/features/resume";
import { updateResumeBasic } from "@/lib/api/generated";
import type { ErrorResponse, UpdateResumeBasicRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

const BASIC_INFO_KEYS = ["resumeName", "date", "lastName", "firstName"] as const;

type BasicInfoFields = Pick<Resume, (typeof BASIC_INFO_KEYS)[number]>;

const pickBasicInfo = ({ resumeName, date, lastName, firstName }: Resume): BasicInfoFields => ({
    resumeName,
    date,
    lastName,
    firstName,
});

export const useUpdateResumeBasic = (resumeId: string, options?: { onResumeNotFound?: ResumeNotFoundHandler }) => {
    const { updateResumeFromServer, removeDirtyEntryId, setEntryErrors, clearEntryErrors } = useResumeStore();

    return useMutation<
        Awaited<ReturnType<typeof updateResumeBasic>>,
        ApiError,
        UpdateResumeBasicRequest,
        { snapshot?: BasicInfoFields }
    >({
        mutationFn: (payload) => updateResumeBasic(resumeId, payload, AUTO_SAVE_REQUEST_OPTIONS),
        onMutate: () => {
            clearEntryErrors(BASIC_INFO_ENTRY_ID);
            // 保存を始めたときの基本情報を控える(保存中に打った文字を見分けるため)
            const resume = useResumeStore.getState().resume;
            return { snapshot: resume ? pickBasicInfo(resume) : undefined };
        },
        onSuccess: (response, _, onMutateResult) => {
            clearEntryErrors(BASIC_INFO_ENTRY_ID);
            const { resumeName, date, lastName, firstName, updatedAt } = toResume(response.data);
            const current = useResumeStore.getState().resume;
            // 応答を待つ間に別の職務経歴書を開いたときは、その画面のデータを書き換えない
            if (current?.id !== resumeId) return;
            const snapshot = onMutateResult?.snapshot;
            const editedDuringSave = !!snapshot && BASIC_INFO_KEYS.some((key) => current[key] !== snapshot[key]);
            if (editedDuringSave) {
                // 保存中に打った文字を残し、基本情報を未保存のまま残す
                updateResumeFromServer({ updatedAt });
            } else {
                // 基本情報のみ更新（他のセクションの編集中データを保持）
                updateResumeFromServer({ resumeName, date, lastName, firstName, updatedAt });
                removeDirtyEntryId(BASIC_INFO_ENTRY_ID);
            }
        },
        onError: (error) => {
            if (isResumeNotFoundError(error)) {
                options?.onResumeNotFound?.();
                return;
            }

            const errorData = error.data as ErrorResponse | undefined;
            if (errorData?.errors) {
                setEntryErrors(BASIC_INFO_ENTRY_ID, errorData.errors);
            }
        },
    });
};
