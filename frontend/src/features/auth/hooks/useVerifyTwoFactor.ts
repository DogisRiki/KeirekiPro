import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import type { PasskeyRegistrationState } from "@/features/auth";
import { getPasswordLoginDestination } from "@/features/auth";
import { getUserInfo } from "@/hooks";
import { verifyTwoFactorAuth } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";

export const useVerifyTwoFactor = () => {
    const navigate = useNavigate();
    const { setLogin } = useUserAuthStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof verifyTwoFactorAuth>>, ApiError, string>({
        mutationFn: (code: string) => verifyTwoFactorAuth({ code }),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: async (response) => {
            clearErrors();
            // 管理者は、パスキーを登録するまでログインが済まない
            const token = response.status === 202 ? response.data.passkeyRegistrationToken : null;
            if (token) {
                const state: PasskeyRegistrationState = { token, reason: "admin" };
                navigate(paths.passkey.register, { replace: true, state });
                return;
            }
            const data = await getUserInfo();
            setLogin(data);
            navigate(getPasswordLoginDestination(data), { replace: true });
        },
    });
};
