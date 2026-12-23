import { useMutation } from "@tanstack/react-query";

import { startOidcReauthentication } from "@/lib/api/generated";
import type { StartOidcReauthenticationRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { saveReauthenticationTab } from "@/utils";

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
        onSuccess: ({ data }, { purpose }) => {
            clearErrors();
            saveReauthenticationTab(purpose === "passkey" ? "login" : null);
            window.location.href = data.authorizationUrl;
        },
    });
};
