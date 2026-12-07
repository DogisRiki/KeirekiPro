import { useMutation } from "@tanstack/react-query";
import type { AxiosError, AxiosResponse } from "axios";

import type { RequestPasswordResetPayload } from "@/features/auth";
import { requestPasswordReset } from "@/features/auth";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * パスワードリセット要求フック
 * @returns パスワードリセット要求ミューテーション
 */
export const useRequestPasswordReset = () => {
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<AxiosResponse<void>, AxiosError, RequestPasswordResetPayload>({
        mutationFn: (payload: RequestPasswordResetPayload) => requestPasswordReset(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            setNotification("パスワードリセット用メールを送信しました。", "success");
        },
    });
};
