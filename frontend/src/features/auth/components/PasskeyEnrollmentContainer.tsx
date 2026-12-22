import { Alert } from "@mui/material";
import { Navigate, useParams } from "react-router";

import { Loading } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import {
    AuthCard,
    PasskeyRegistrationActions,
    useCompletePasskeyEnrollment,
    useVerifyPasskeyEnrollment,
} from "@/features/auth";
import { isPasskeySupported } from "@/lib/webauthn";

/**
 * 再登録のメールのリンクから開く画面
 */
export const PasskeyEnrollmentContainer = () => {
    const { token = "" } = useParams<{ token: string }>();
    const { isPending, error } = useVerifyPasskeyEnrollment(token);
    const enrollMutation = useCompletePasskeyEnrollment();

    if (error) {
        // 通信の失敗などでは、リンクが使えないとは限らないので、無効とは伝えない
        const state =
            error.status === 400
                ? { errorResponse: { message: passkeyMessage.invalidEnrollmentLink, errors: {} } }
                : undefined;
        return <Navigate to={paths.passkey.resetRequest} replace state={state} />;
    }

    if (isPending) {
        return <Loading active variant="content" />;
    }

    if (!isPasskeySupported()) {
        return (
            <AuthCard title="パスキーの再登録" lines={[]}>
                <Alert severity="warning" sx={{ textAlign: "left" }}>
                    {passkeyMessage.unsupported}対応している端末でこのリンクを開いてください。
                </Alert>
            </AuthCard>
        );
    }

    return (
        <AuthCard
            title="パスキーの再登録"
            lines={[
                "新しいパスキーを登録してください。",
                "登録後、以前のパスキーは使用できなくなり、",
                "ほかの端末からはログアウトされます。",
            ]}
        >
            <PasskeyRegistrationActions
                onRegister={() => enrollMutation.mutate({ token, logsIn: false })}
                loading={enrollMutation.isPending}
            />
        </AuthCard>
    );
};
