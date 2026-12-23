import { useMutation } from "@tanstack/react-query";

import { passkeyMessage } from "@/config/messages";
import { reauthenticateWithPasskey, startPasskeyReauthentication } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";
import { getPasskey, PasskeyCeremonyError } from "@/lib/webauthn";
import { useErrorMessageStore } from "@/stores";

export const useReauthenticateWithPasskey = () => {
    const { clearErrors, setErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof reauthenticateWithPasskey>>, ApiError | PasskeyCeremonyError, void>({
        mutationFn: async () => {
            const { data: options } = await startPasskeyReauthentication();
            return reauthenticateWithPasskey(await getPasskey(options));
        },
        onMutate: () => {
            clearErrors();
        },
        onSuccess: () => {
            clearErrors();
        },
        onError: (error) => {
            if (error instanceof PasskeyCeremonyError) {
                setErrors({ message: passkeyMessage.reauthenticationFailed, errors: {} });
            }
        },
    });
};
