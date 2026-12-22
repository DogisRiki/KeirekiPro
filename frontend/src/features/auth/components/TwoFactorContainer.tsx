import { useState } from "react";

import { TwoFactorForm, useVerifyTwoFactor } from "@/features/auth";

export const TwoFactorContainer = () => {
    const [code, setCode] = useState("");
    const verifyMutation = useVerifyTwoFactor();

    return (
        <TwoFactorForm
            code={code}
            onCodeChange={(v) => {
                setCode(v);
            }}
            onSubmit={() => verifyMutation.mutate(code)}
            loading={verifyMutation.isPending}
        />
    );
};
