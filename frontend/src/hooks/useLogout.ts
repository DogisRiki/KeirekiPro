import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { logout } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { useUserAuthStore } from "@/stores";

/**
 * ログアウトフック
 * @returns ログアウトミューテーション
 */
export const useLogout = () => {
    const { setLogout } = useUserAuthStore();
    const navigate = useNavigate();

    return useMutation<Awaited<ReturnType<typeof logout>>, ApiError, void>({
        mutationFn: () => logout(),
        onSuccess: () => {
            setLogout();
            navigate(paths.login, { replace: true });
        },
    });
};
