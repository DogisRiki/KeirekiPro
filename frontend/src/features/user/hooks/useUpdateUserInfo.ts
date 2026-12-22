import { useMutation } from "@tanstack/react-query";

import { updateUserInfo } from "@/lib/api/generated";
import type { UpdateUserInfoRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { toUser } from "@/utils";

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
            patchUser(toUser(response.data));
            setNotification("ユーザー情報を更新しました。", "success");
        },
    });
};
