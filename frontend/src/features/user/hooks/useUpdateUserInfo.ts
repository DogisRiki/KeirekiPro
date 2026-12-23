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
    const { setNotification, clearNotification } = useNotificationStore();
    const { updateUserInfo: patchUser } = useUserAuthStore();

    return useMutation<Awaited<ReturnType<typeof updateUserInfo>>, ApiError, UpdateUserInfoRequest>({
        // 答えは利用者の情報の全体なので、順に送らないと、遅れて届いた前の答えが後の変更を画面から消す
        scope: { id: "update-user-info" },
        mutationFn: (payload) => updateUserInfo(payload),
        onMutate: async () => {
            clearErrors();
            clearNotification();
            // 更新の前に読んだ古い利用者の情報が、更新のあとに届いて画面を元に戻さないようにする
            await queryClient.cancelQueries({ queryKey: USER_INFO_QUERY_KEY });
        },
        onSuccess: (response, payload) => {
            const user = toUser(response.data);
            queryClient.setQueryData(USER_INFO_QUERY_KEY, user);
            patchUser(user);
            // 成功の知らせを出すと、順番を待つ間に出た前の更新の失敗の知らせが消える
            const { isShow, type } = useNotificationStore.getState();
            const { message, errors } = useErrorMessageStore.getState();
            if ((isShow && type === "error") || message !== null || Object.keys(errors).length > 0) return;
            setNotification(getSuccessMessage(payload), "success");
        },
    });
};
