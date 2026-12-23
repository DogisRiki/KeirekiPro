import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import type { PasskeyRegistrationState } from "@/features/auth";
import { resetPassword } from "@/lib/api/generated";
import type { ResetPasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { isPasskeySupported } from "@/lib/webauthn";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

export const useResetPassword = () => {
    const navigate = useNavigate();
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof resetPassword>>, ApiError, ResetPasswordRequest>({
        mutationFn: (payload: ResetPasswordRequest) => resetPassword(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: ({ data }) => {
            clearErrors();
            if (data.passkeyRegistrationToken && isPasskeySupported()) {
                const state: PasskeyRegistrationState = {
                    token: data.passkeyRegistrationToken,
                    reason: "passwordReset",
                };
                setNotification("パスワードを変更しました。", "success");
                navigate(paths.passkey.register, { replace: true, state });
                return;
            }
            setNotification("パスワードを変更しました。ログインしてください。", "success");
            navigate(paths.login, { replace: true });
        },
    });
};
