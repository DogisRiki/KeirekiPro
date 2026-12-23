import { Alert, Box } from "@mui/material";
import { Navigate, useLocation, useNavigate } from "react-router";

import { Button } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import type { PasskeyRegistrationState } from "@/features/auth";
import { AuthCard, PasskeyInviteCard, PasskeyRegistrationActions, useCompletePasskeyEnrollment } from "@/features/auth";
import { isPasskeySupported } from "@/lib/webauthn";

const ADMIN_LINES = ["管理者は、パスキーの登録が必要です。", "登録が完了するまで、ほかの画面は利用できません。"];

/**
 * ログインしていない利用者の登録の画面。トークンは、ログインか再設定の画面から移るときに受け取る
 */
export const PasskeyRegistrationContainer = () => {
    const navigate = useNavigate();
    const state = useLocation().state as PasskeyRegistrationState | null;
    const enrollMutation = useCompletePasskeyEnrollment();

    if (!state?.token) {
        return <Navigate to={paths.login} replace />;
    }

    const { token, reason } = state;
    const goToLogin = () => navigate(paths.login, { replace: true });

    if (reason === "passwordReset") {
        return (
            <PasskeyInviteCard
                onRegister={() => enrollMutation.mutate({ token, logsIn: false })}
                onSkip={goToLogin}
                loading={enrollMutation.isPending}
            />
        );
    }

    if (!isPasskeySupported()) {
        return (
            <AuthCard title="パスキーの登録" lines={ADMIN_LINES}>
                <Alert severity="warning" sx={{ textAlign: "left", mb: 3 }}>
                    {passkeyMessage.unsupported}対応している端末でログインしてください。
                </Alert>
                <Box sx={{ display: "flex", justifyContent: "center" }}>
                    <Button variant="text" sx={{ width: "240px" }} onClick={goToLogin}>
                        ログアウト
                    </Button>
                </Box>
            </AuthCard>
        );
    }

    return (
        <AuthCard title="パスキーの登録" lines={[...ADMIN_LINES, "登録後、パスワードは削除されます。"]}>
            <PasskeyRegistrationActions
                onRegister={() => enrollMutation.mutate({ token, logsIn: true })}
                secondary={{ label: "ログアウト", onClick: goToLogin }}
                loading={enrollMutation.isPending}
            />
        </AuthCard>
    );
};
