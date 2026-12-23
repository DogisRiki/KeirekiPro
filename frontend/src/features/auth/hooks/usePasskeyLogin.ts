import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { getUserInfo } from "@/hooks";
import { loginWithPasskey, startPasskeyLogin } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { getPasskey, PasskeyCeremonyError } from "@/lib/webauthn";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import type { User } from "@/types";

export const usePasskeyLogin = () => {
    const navigate = useNavigate();
    const { setLogin } = useUserAuthStore();
    const { clearErrors, setErrors } = useErrorMessageStore();

    return useMutation<User, ApiError | PasskeyCeremonyError, void>({
        mutationFn: async () => {
            const { data: options } = await startPasskeyLogin();
            await loginWithPasskey(await getPasskey(options));
            return getUserInfo();
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (user) => {
            clearErrors();
            setLogin(user);
            navigate(paths.resume.list, { replace: true });
        },
        onError: (error) => {
            if (error instanceof PasskeyCeremonyError) {
                setErrors({ message: passkeyMessage.loginFailed, errors: {} });
            }
        },
    });
};
