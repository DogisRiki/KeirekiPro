import { useMutation, useQueryClient } from "@tanstack/react-query";

import { USER_INFO_QUERY_KEY } from "@/hooks";
import { updateUserInfo } from "@/lib/api/generated";
import type { UpdateUserInfoRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { toUser } from "@/utils";

/**
 * 順に送ったほかの更新の知らせを残して、知らせを足す。
 * setNotification は、出ている通知を置き換え、画面に出ているエラーも消すので使わない
 */
const addNotification = (
    message: string,
    type: "success" | "error",
    isOutdated: (line: string) => boolean = (line) => line === message,
): void => {
    const shown = useNotificationStore.getState();
    const lines = shown.isShow && shown.message ? shown.message.split("\n") : [];
    useNotificationStore.setState({
        message: [...lines.filter((line) => !isOutdated(line)), message].join("\n"),
        type: shown.isShow && shown.type === "error" ? "error" : type,
        isShow: true,
    });
};

const addSuccessNotification = ({ twoFactorAuthEnabled, adminMailOptIn }: UpdateUserInfoRequest): void => {
    const [subject, enabled] =
        twoFactorAuthEnabled !== undefined
            ? ["二段階認証", twoFactorAuthEnabled]
            : ["お知らせメールの受信", adminMailOptIn];
    const message =
        enabled === undefined ? "ユーザー情報を更新しました。" : `${subject}を${enabled ? "有効" : "無効"}にしました。`;
    // 同じスイッチを続けて押したときは、最後の向きだけを知らせる
    addNotification(message, "success", (line) => line === message || line.startsWith(`${subject}を`));
};

export const useUpdateUserInfo = () => {
    const queryClient = useQueryClient();
    const { clearErrors } = useErrorMessageStore();
    const { clearNotification } = useNotificationStore();
    const { updateUserInfo: patchUser } = useUserAuthStore();

    return useMutation<Awaited<ReturnType<typeof updateUserInfo>>, ApiError, UpdateUserInfoRequest>({
        // 答えは利用者の情報の全体なので、順に送らないと、遅れて届いた前の答えが後の変更を画面から消す
        scope: { id: "update-user-info" },
        mutationFn: async (payload) => {
            const previous = useNotificationStore.getState();
            try {
                return await updateUserInfo(payload);
            } catch (error) {
                // 失敗の知らせは、出ている通知を置き換えるので、前の更新の知らせを出し直す
                if (previous.isShow && previous.type) {
                    previous.message?.split("\n").forEach((line) => addNotification(line, previous.type ?? "success"));
                }
                throw error;
            }
        },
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
            addSuccessNotification(payload);
        },
    });
};
