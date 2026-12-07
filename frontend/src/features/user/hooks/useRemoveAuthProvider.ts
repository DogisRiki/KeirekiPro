import { useMutation } from "@tanstack/react-query";

import { removeAuthProvider } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import type { AuthProvider } from "@/types";

/**
 * 外部認証連携解除フック
 * @returns 外部認証連携解除ミューテーション
 */
export const useRemoveAuthProvider = () => {
    const { user, updateUserInfo } = useUserAuthStore();
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof removeAuthProvider>>, ApiError, AuthProvider>({
        mutationFn: (provider) => removeAuthProvider(provider),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (_response, provider) => {
            clearErrors();

            // ユーザーストアを最新状態に更新
            if (user) {
                const nextProviders = user.authProviders.filter((p) => p !== provider);

                updateUserInfo({
                    ...user,
                    authProviders: nextProviders,
                });
            }
            setNotification("連携を解除しました。", "success");
        },
    });
};
