import { useMutation } from "@tanstack/react-query";

import { requestPasswordReset } from "@/lib/api/generated";
import type { RequestPasswordResetRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * パスワードリセット要求フック
 * @returns パスワードリセット要求ミューテーション
 */
export const useRequestPasswordReset = () => {
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof requestPasswordReset>>, ApiError, RequestPasswordResetRequest>({
        mutationFn: (payload: RequestPasswordResetRequest) => requestPasswordReset(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            setNotification("パスワードリセット用メールを送信しました。", "success");
        },
    });
};
