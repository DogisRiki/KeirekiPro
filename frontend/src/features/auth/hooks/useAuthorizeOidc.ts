import { useMutation } from "@tanstack/react-query";

import { startOidcAuthorization } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import type { AuthProvider } from "@/types";

/**
 * OIDC認可URLを取得してリダイレクトするフック
 * @returns OIDC認可ミューテーション
 */
export const useAuthorizeOidc = () => {
    const { clearErrors } = useErrorMessageStore();

    return useMutation<string, ApiError, AuthProvider>({
        mutationFn: async (provider: AuthProvider) => {
            const response = await startOidcAuthorization({ provider });
            return response.data;
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (authorizationUrl) => {
            clearErrors();
            window.location.href = authorizationUrl;
        },
    });
};
