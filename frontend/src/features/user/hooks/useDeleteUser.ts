import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { deleteUser } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";

/**
 * ユーザー退会フック
 * @returns ユーザー退会ミューテーション
 */
export const useDeleteUser = () => {
    const { setLogout } = useUserAuthStore();
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();
    const navigate = useNavigate();

    return useMutation<Awaited<ReturnType<typeof deleteUser>>, ApiError>({
        mutationFn: () => deleteUser(),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            setLogout();
            setNotification("退会が完了しました。ご利用ありがとうございました。", "success");
            navigate(paths.login, { replace: true });
        },
    });
};
