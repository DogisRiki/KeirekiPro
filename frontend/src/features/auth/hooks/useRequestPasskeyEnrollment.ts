import { useMutation } from "@tanstack/react-query";

import { requestPasskeyEnrollment } from "@/lib/api/generated";
import type { RequestPasskeyEnrollmentRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

export const useRequestPasskeyEnrollment = () => {
    const { setNotification } = useNotificationStore();
    const { clearErrors } = useErrorMessageStore();

    return useMutation<Awaited<ReturnType<typeof requestPasskeyEnrollment>>, ApiError, RequestPasskeyEnrollmentRequest>(
        {
            mutationFn: (payload) => requestPasskeyEnrollment(payload),
            onMutate: () => {
                clearErrors();
            },
            onSuccess: () => {
                clearErrors();
                setNotification("パスキー再登録用メールを送信しました。", "success");
            },
        },
    );
};
