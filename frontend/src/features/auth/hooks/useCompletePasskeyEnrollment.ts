import { useMutation } from "@tanstack/react-query";
import { useNavigate } from "react-router";

import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { getUserInfo } from "@/hooks";
import { completePasskeyEnrollment, startPasskeyEnrollment } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { createPasskey, PasskeyCeremonyError } from "@/lib/webauthn";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import type { User } from "@/types";

export interface CompletePasskeyEnrollmentPayload {
    token: string;
    /** 登録を終えるとログインも済むトークンなら true */
    logsIn: boolean;
}

/**
 * ログインしていない利用者のパスキーを、メールのリンクかログインの途中で受け取ったトークンで登録する
 */
export const useCompletePasskeyEnrollment = () => {
    const navigate = useNavigate();
    const { setLogin } = useUserAuthStore();
    const { setNotification } = useNotificationStore();
    const { clearErrors, setErrors } = useErrorMessageStore();

    return useMutation<User | null, ApiError | PasskeyCeremonyError, CompletePasskeyEnrollmentPayload>({
        mutationFn: async ({ token, logsIn }) => {
            const { data: options } = await startPasskeyEnrollment({ token });
            const credential = await createPasskey(options);
            await completePasskeyEnrollment({ token, credential });
            return logsIn ? getUserInfo() : null;
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: (user) => {
            clearErrors();
            if (user) {
                setLogin(user);
                setNotification(passkeyMessage.registered, "success");
                navigate(paths.resume.list, { replace: true });
                return;
            }
            setNotification(passkeyMessage.registeredNeedsLogin, "success");
            navigate(paths.login, { replace: true });
        },
        onError: (error) => {
            if (error instanceof PasskeyCeremonyError) {
                setErrors({ message: passkeyMessage.registrationFailed, errors: {} });
            }
        },
    });
};
