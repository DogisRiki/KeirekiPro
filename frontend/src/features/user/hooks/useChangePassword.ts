import { useMutation } from "@tanstack/react-query";

import { changePassword } from "@/lib/api/generated";
import type { ChangePasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * パスワード変更フック
 * @returns パスワード変更ミューテーション
 */
export const useChangePassword = () => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();

    return useMutation<Awaited<ReturnType<typeof changePassword>>, ApiError, ChangePasswordRequest>({
        mutationFn: (payload: ChangePasswordRequest) => changePassword(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            setNotification("パスワードを変更しました。", "success");
        },
    });
};
