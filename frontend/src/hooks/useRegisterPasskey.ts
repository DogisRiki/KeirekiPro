import { useMutation } from "@tanstack/react-query";

import { passkeyMessage } from "@/config/messages";
import { getUserInfo } from "@/hooks/useGetUserInfo";
import { registerPasskey, startPasskeyRegistration } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { createPasskey, PasskeyCeremonyError } from "@/lib/webauthn";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import type { User } from "@/types";

/**
 * ログイン中の利用者のパスキーを登録する。登録するとパスワードが消えるので、利用者の情報も取り直す
 */
export const useRegisterPasskey = () => {
    const { updateUserInfo } = useUserAuthStore();
    const { setNotification } = useNotificationStore();
    const { clearErrors, setErrors } = useErrorMessageStore();

    return useMutation<User, ApiError | PasskeyCeremonyError, void>({
        mutationFn: async () => {
            const { data: options } = await startPasskeyRegistration();
            await registerPasskey(await createPasskey(options));
            return getUserInfo();
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (user) => {
            clearErrors();
            updateUserInfo(user);
            setNotification(passkeyMessage.registered, "success");
        },
        onError: (error) => {
            if (error instanceof PasskeyCeremonyError) {
                setErrors({ message: passkeyMessage.registrationFailed, errors: {} });
            }
        },
    });
};
