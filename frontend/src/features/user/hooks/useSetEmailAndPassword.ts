import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { setEmailAndPassword } from "@/lib/api/generated";
import type { SetEmailAndPasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { toUser } from "@/utils";

/**
 * メールアドレス+パスワード設定フック
 * @returns メールアドレス+パスワード設定ミューテーション
 */
export const useSetEmailAndPassword = () => {
    const navigate = useNavigate();
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { updateUserInfo: patchUser } = useUserAuthStore();

    return useMutation<Awaited<ReturnType<typeof setEmailAndPassword>>, ApiError, SetEmailAndPasswordRequest>({
        mutationFn: (payload) => setEmailAndPassword(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (response, variables) => {
            clearErrors();
            // メールアドレスは確認を済ませるまで設定待ちになる(1分の制限で送らなかったときも同じ文を出す)
            const message = variables.email
                ? "確認のメールを送りました。\nメールの中の確認のリンクを押すまで、メールアドレスは設定待ちです。"
                : "パスワードを設定しました。";
            setNotification(message, "success");
            patchUser(toUser(response.data)); // ストアを反映
            navigate(paths.user, { replace: true });
        },
    });
};
