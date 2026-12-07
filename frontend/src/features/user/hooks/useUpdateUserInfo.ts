import { useMutation } from "@tanstack/react-query";

import { updateUserInfo } from "@/lib/api/generated";
import type { UpdateUserInfoRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { toUser } from "@/utils";

/**
 * ユーザー情報更新フック
 * @returns ユーザー情報更新ミューテーション
 */
export const useUpdateUserInfo = () => {
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { updateUserInfo: patchUser } = useUserAuthStore();

    return useMutation<Awaited<ReturnType<typeof updateUserInfo>>, ApiError, UpdateUserInfoRequest>({
        mutationFn: (payload) => updateUserInfo(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (response) => {
            clearErrors();
            patchUser(toUser(response.data)); // ストアを反映
            setNotification("ユーザー情報を更新しました。", "success");
        },
    });
};
