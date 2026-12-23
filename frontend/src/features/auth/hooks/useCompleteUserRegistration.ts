import { useMutation } from "@tanstack/react-query";

import { passkeyMessage } from "@/config/messages";
import { completeUserRegistration, startRegistrationPasskey } from "@/lib/api/generated";
import type { StartRegistrationPasskeyRequest, VerifyEmailResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { createPasskey, PasskeyCeremonyError } from "@/lib/webauthn";
import { useErrorMessageStore } from "@/stores";

export const useCompleteUserRegistration = () => {
    const { clearErrors, setErrors } = useErrorMessageStore();

    return useMutation<VerifyEmailResponse, ApiError | PasskeyCeremonyError, StartRegistrationPasskeyRequest>({
        mutationFn: async ({ token, username }) => {
            const { data: registration } = await startRegistrationPasskey({ token, username });
            // リンクが使えなくなっていたときは、パスキーを作らずに、その結果を画面に出す
            if (!registration.publicKey) {
                return { result: registration.result, passwordResetToken: null, passkeyRegistrationToken: null };
            }
            const credential = await createPasskey(registration.publicKey);
            const { data } = await completeUserRegistration({ token, username, credential });
            return data;
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
        },
        onError: (error) => {
            if (error instanceof PasskeyCeremonyError) {
                setErrors({ message: passkeyMessage.registrationFailed, errors: {} });
            }
        },
    });
};
