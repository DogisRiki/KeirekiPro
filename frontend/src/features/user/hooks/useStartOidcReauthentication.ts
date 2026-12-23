import { useMutation } from "@tanstack/react-query";

import { startOidcReauthentication } from "@/lib/api/generated";
import type { StartOidcReauthenticationRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";

export const useStartOidcReauthentication = () => {
    const { clearErrors } = useErrorMessageStore();

    return useMutation<
        Awaited<ReturnType<typeof startOidcReauthentication>>,
        ApiError,
        StartOidcReauthenticationRequest
    >({
        mutationFn: (payload) => startOidcReauthentication(payload),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: ({ data }) => {
            clearErrors();
            window.location.href = data.authorizationUrl;
        },
    });
};
