import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { registerUser } from "@/lib/api/generated";
import type { UserRegistrationRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/**
 * ユーザー新規登録フック
 * @returns ユーザー新規登録ミューテーション
 */
export const useUserRegister = () => {
    const navigate = useNavigate();
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof registerUser>>, ApiError, UserRegistrationRequest>({
        mutationFn: (payload: UserRegistrationRequest) => registerUser(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
            // アカウントの有無でも、1分以内の要求でメールを送らなかったときでも、同じ文を出す
            setNotification("メールを送りました。\nメールの案内に沿って進めてください。", "success");
            navigate(paths.login, { replace: true });
        },
    });
};
