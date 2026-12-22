import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { verifyPasskeyEnrollment } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";

type VerifyPasskeyEnrollmentResult = Awaited<ReturnType<typeof verifyPasskeyEnrollment>>;

export const useVerifyPasskeyEnrollment = (token: string): UseQueryResult<VerifyPasskeyEnrollmentResult, ApiError> => {
    const { clearErrors } = useErrorMessageStore();

    return useQuery<VerifyPasskeyEnrollmentResult, ApiError>({
        queryKey: ["verifyPasskeyEnrollment", token],
        queryFn: async () => {
            clearErrors();
            return await verifyPasskeyEnrollment({ token });
        },
        enabled: !!token,
        retry: false,
        // 登録の途中でリンクの期限が切れても、確かめ直して申し込みの画面へ移さない
        staleTime: Infinity,
    });
};
