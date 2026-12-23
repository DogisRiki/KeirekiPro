import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { setEmail } from "@/lib/api/generated";
import type { SetEmailRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { toUser } from "@/utils";

export const useSetEmail = () => {
    const navigate = useNavigate();
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { updateUserInfo } = useUserAuthStore();

    return useMutation<Awaited<ReturnType<typeof setEmail>>, ApiError, SetEmailRequest>({
        mutationFn: (payload) => setEmail(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: ({ data }) => {
            clearErrors();
            // 1分の制限で送らなかったときも同じ文を出す
            setNotification(
                "確認のメールを送りました。\nメールの中の確認のリンクを押すまで、メールアドレスは設定待ちです。",
                "success",
            );
            updateUserInfo(toUser(data));
            navigate(paths.user, { replace: true });
        },
    });
};
