import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { verifyPasswordResetToken } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";

type VerifyPasswordResetTokenResult = Awaited<ReturnType<typeof verifyPasswordResetToken>>;

/**
 * パスワードリセットトークン検証フック
 * @param token 検証するトークン
 * @returns パスワードリセットトークン検証クエリ結果
 */
export const useVerifyPasswordResetToken = (
    token: string,
): UseQueryResult<VerifyPasswordResetTokenResult, ApiError> => {
    const { clearErrors } = useErrorMessageStore();

    return useQuery<VerifyPasswordResetTokenResult, ApiError>({
        queryKey: ["verifyPasswordResetToken", token],
        queryFn: async () => {
            clearErrors();
            return await verifyPasswordResetToken({ token });
        },
        enabled: !!token,
        retry: false,
    });
};
