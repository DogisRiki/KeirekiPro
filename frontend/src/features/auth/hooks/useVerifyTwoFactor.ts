import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { getUserInfo } from "@/hooks";
import { verifyTwoFactorAuth } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";

/**
 * 二段階認証コード検証フック
 * @returns 二段階認証コード検証ミューテーション
 */
export const useVerifyTwoFactor = () => {
    const navigate = useNavigate();
    const { setLogin } = useUserAuthStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof verifyTwoFactorAuth>>, ApiError, string>({
        mutationFn: (code: string) => verifyTwoFactorAuth({ code }),
        onMutate: () => {
            clearErrors();
        },
        onSuccess: async () => {
            clearErrors();
            const data = await getUserInfo();
            setLogin(data);
            navigate(paths.resume.list, { replace: true });
        },
    });
};
