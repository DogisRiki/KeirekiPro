import { useMutation } from "@tanstack/react-query";

import { deletePasskey } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";

export const useDeletePasskey = () => {
    const { user, updateUserInfo } = useUserAuthStore();
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof deletePasskey>>, ApiError, string>({
        mutationFn: (passkeyId) => deletePasskey(passkeyId),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (_response, passkeyId) => {
            clearErrors();
            updateUserInfo({ passkeys: user?.passkeys.filter(({ id }) => id !== passkeyId) ?? [] });
            setNotification("パスキーを削除しました。", "success");
        },
    });
};
