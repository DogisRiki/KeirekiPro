import { useMutation } from "@tanstack/react-query";

import { completeUserRegistration } from "@/lib/api/generated";
import type { CompleteUserRegistrationRequest, VerifyEmailResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";

/**
 * 新規登録の仕上げフック
 * @returns 新規登録の仕上げミューテーション
 */
export const useCompleteUserRegistration = () => {
    const { clearErrors } = useErrorMessageStore();

    return useMutation<VerifyEmailResponse, ApiError, CompleteUserRegistrationRequest>({
        mutationFn: async (payload: CompleteUserRegistrationRequest) => {
            const response = await completeUserRegistration(payload);
            return response.data;
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
        },
    });
};
