import { useMutation, useQueryClient } from "@tanstack/react-query";

import { USER_INFO_QUERY_KEY } from "@/hooks";
import { updateUserInfo } from "@/lib/api/generated";
import type { UpdateUserInfoRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { toUser } from "@/utils";

const getSuccessMessage = ({ twoFactorAuthEnabled, adminMailOptIn }: UpdateUserInfoRequest): string => {
    if (twoFactorAuthEnabled !== undefined) {
        return `二段階認証を${twoFactorAuthEnabled ? "有効" : "無効"}にしました。`;
    }
    if (adminMailOptIn !== undefined) {
        return `お知らせメールの受信を${adminMailOptIn ? "有効" : "無効"}にしました。`;
    }
    return "ユーザー情報を更新しました。";
};

export const useUpdateUserInfo = () => {
    const queryClient = useQueryClient();
    const { clearErrors } = useErrorMessageStore();
    const { setNotification } = useNotificationStore();
    const { updateUserInfo: patchUser } = useUserAuthStore();

    return useMutation<Awaited<ReturnType<typeof updateUserInfo>>, ApiError, UpdateUserInfoRequest>({
        mutationFn: (payload) => updateUserInfo(payload),
        onMutate: async () => {
            clearErrors();
            // 更新の前に読んだ古い利用者の情報が、更新のあとに届いて画面を元に戻さないようにする
            await queryClient.cancelQueries({ queryKey: USER_INFO_QUERY_KEY });
        },
        onSuccess: (response, payload) => {
            clearErrors();
            const user = toUser(response.data);
            queryClient.setQueryData(USER_INFO_QUERY_KEY, user);
            patchUser(user);
            setNotification(getSuccessMessage(payload), "success");
        },
    });
};
