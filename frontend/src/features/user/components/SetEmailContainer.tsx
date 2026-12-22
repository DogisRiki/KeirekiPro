import { useState } from "react";
import { Navigate, useNavigate } from "react-router";

import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { SetEmailForm, useSetEmail } from "@/features/user";
import { useUserAuthStore } from "@/stores";
import { isReauthenticationRequired } from "@/utils";

/**
 * 本人確認は、この画面へ移る前にユーザー設定で済ませる。期限が切れていたら、ユーザー設定に戻す
 */
export const SetEmailContainer = () => {
    const [email, setEmail] = useState("");
    const { user } = useUserAuthStore();
    const navigate = useNavigate();
    const setEmailMutation = useSetEmail();

    if (!user || user.email) {
        return <Navigate to={paths.user} replace />;
    }

    const handleSubmit = () => {
        setEmailMutation.mutate(
            { email },
            {
                onError: (error) => {
                    if (!isReauthenticationRequired(error)) return;
                    navigate(paths.user, {
                        replace: true,
                        state: { errorResponse: { message: passkeyMessage.reauthenticationRequired, errors: {} } },
                    });
                },
            },
        );
    };

    return (
        <SetEmailForm
            email={email}
            onEmailChange={setEmail}
            onSubmit={handleSubmit}
            loading={setEmailMutation.isPending}
        />
    );
};
