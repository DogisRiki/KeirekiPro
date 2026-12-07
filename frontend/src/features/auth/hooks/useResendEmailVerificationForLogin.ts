import { useMutation } from "@tanstack/react-query";

import { resendEmailVerificationForLogin } from "@/lib/api/generated";
import type { ResendEmailVerificationForLoginRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * ログインの画面から、確認のメールを送るフック
 * @returns ログインの画面から確認のメールを送るミューテーション
 */
export const useResendEmailVerificationForLogin = () => {
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<
        Awaited<ReturnType<typeof resendEmailVerificationForLogin>>,
        ApiError,
        ResendEmailVerificationForLoginRequest
    >({
        mutationFn: (payload: ResendEmailVerificationForLoginRequest) => resendEmailVerificationForLogin(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            setNotification("確認のメールを送りました。メールの中の確認のリンクを押してください。", "success");
        },
    });
};
