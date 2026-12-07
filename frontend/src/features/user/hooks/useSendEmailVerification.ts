import { useMutation } from "@tanstack/react-query";

import { sendAccountEmailVerification } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * 確認のメールを送るフック
 * @returns 確認のメールを送るミューテーション
 */
export const useSendEmailVerification = () => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();

    return useMutation<Awaited<ReturnType<typeof sendAccountEmailVerification>>, ApiError, void>({
        mutationFn: () => sendAccountEmailVerification(),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            // 1分の制限で送れなかったときはAPIが400を返し、共通のエラー表示が文を出す
            setNotification("確認のメールを送りました。メールの中の確認のリンクを押してください。", "success");
        },
    });
};
