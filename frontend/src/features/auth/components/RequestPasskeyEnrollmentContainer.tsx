import { useState } from "react";

import { AuthCard, RequestPasswordResetForm, useRequestPasskeyEnrollment } from "@/features/auth";

export const RequestPasskeyEnrollmentContainer = () => {
    const [email, setEmail] = useState("");
    const requestMutation = useRequestPasskeyEnrollment();

    return (
        <AuthCard
            title="パスキーの再登録"
            lines={[
                "ご登録されているメールアドレスを入力してください。",
                "パスキーを再登録するためのメールを送信します。",
            ]}
            showBackToLogin
        >
            <RequestPasswordResetForm
                email={email}
                onEmailChange={setEmail}
                onSubmit={() => requestMutation.mutate({ email })}
                loading={requestMutation.isPending}
            />
        </AuthCard>
    );
};
