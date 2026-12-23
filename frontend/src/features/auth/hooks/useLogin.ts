import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { getPasswordLoginDestination } from "@/features/auth";
import { getUserInfo } from "@/hooks";
import { login } from "@/lib/api/generated";
import type { LoginRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";

export const useLogin = () => {
    const navigate = useNavigate();
    const { setLogin } = useUserAuthStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof login>>, ApiError, LoginRequest>({
        mutationFn: (payload: LoginRequest) => login(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: async (response) => {
            clearErrors();
            // 2FAが無効
            if (response.status === 200) {
                const data = await getUserInfo();
                setLogin(data);
                navigate(getPasswordLoginDestination(data), { replace: true });
            }
            // 2FAが有効
            if (response.status === 202) {
                navigate(paths.twoFactor, { replace: true });
            }
        },
    });
};
