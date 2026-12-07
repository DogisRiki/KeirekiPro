import { useMutation } from "@tanstack/react-query";

import { resendEmailVerification } from "@/lib/api/generated";
import type { EmailVerificationTokenRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * 使えなくなった確認のリンクから、確認のメールを送り直すフック
 * @returns 確認のメールの送り直しミューテーション
 */
export const useResendEmailVerification = () => {
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof resendEmailVerification>>, ApiError, EmailVerificationTokenRequest>({
        mutationFn: (payload: EmailVerificationTokenRequest) => resendEmailVerification(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            setNotification("確認のメールを送り直しました。メールの中の確認のリンクを押してください。", "success");
        },
    });
};
