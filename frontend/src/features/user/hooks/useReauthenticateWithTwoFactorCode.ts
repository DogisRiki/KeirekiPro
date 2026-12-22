import { useMutation } from "@tanstack/react-query";

import { reauthenticateWithTwoFactorCode } from "@/lib/api/generated";
import type { TwoFactorAuthRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";

export const useReauthenticateWithTwoFactorCode = () => {
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof reauthenticateWithTwoFactorCode>>, ApiError, TwoFactorAuthRequest>({
        mutationFn: (payload) => reauthenticateWithTwoFactorCode(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
        },
    });
};
