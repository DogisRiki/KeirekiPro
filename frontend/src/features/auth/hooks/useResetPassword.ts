import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { resetPassword } from "@/lib/api/generated";
import type { ResetPasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * パスワードリセットフック
 * @returns パスワードリセットミューテーション
 */
export const useResetPassword = () => {
    const navigate = useNavigate();
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof resetPassword>>, ApiError, ResetPasswordRequest>({
        mutationFn: (payload: ResetPasswordRequest) => resetPassword(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            setNotification("パスワードを変更しました。ログインしてください。", "success");
            navigate(paths.login, { replace: true });
        },
    });
};
