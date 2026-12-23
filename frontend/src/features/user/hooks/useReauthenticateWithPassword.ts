import { useMutation } from "@tanstack/react-query";

import { reauthenticateWithPassword } from "@/lib/api/generated";
import type { ReauthenticateWithPasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";

export const useReauthenticateWithPassword = () => {
    const { clearErrors } = useErrorMessageStore();

    return useMutation<
        Awaited<ReturnType<typeof reauthenticateWithPassword>>,
        ApiError,
        ReauthenticateWithPasswordRequest
    >({
        mutationFn: (payload) => reauthenticateWithPassword(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
        },
    });
};
