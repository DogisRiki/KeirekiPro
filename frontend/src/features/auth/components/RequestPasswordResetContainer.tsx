import { useState } from "react";

import { RequestPasswordResetForm, useRequestPasswordReset } from "@/features/auth";

/**
 * パスワードリセット要求コンテナ
 */
export const RequestPasswordResetContainer = () => {
    const [email, setEmail] = useState("");
    const requestResetMutation = useRequestPasswordReset();

    return (
        <RequestPasswordResetForm
            email={email}
            onEmailChange={(v) => {
                setEmail(v);
            }}
            onSubmit={() => requestResetMutation.mutate({ email })}
            loading={requestResetMutation.isPending}
        />
    );
};
