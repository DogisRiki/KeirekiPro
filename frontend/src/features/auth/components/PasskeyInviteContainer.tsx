import { Navigate, useNavigate } from "react-router";

import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { PasskeyInviteCard } from "@/features/auth";
import { useRegisterPasskey } from "@/hooks";
import { isPasskeySupported } from "@/lib/webauthn";
import { useUserAuthStore } from "@/stores";
import { isReauthenticationRequired } from "@/utils";

/**
 * パスワードでログインした直後の案内。ログインから時間が経って本人確認が要るときは、本人確認のできるユーザー設定の「ログイン方法」へ移す
 */
export const PasskeyInviteContainer = () => {
    const navigate = useNavigate();
    const { user } = useUserAuthStore();
    const registerMutation = useRegisterPasskey();

    if (!user || user.passkeys.length > 0 || !isPasskeySupported()) {
        return <Navigate to={paths.resume.list} replace />;
    }

    return (
        <PasskeyInviteCard
            onRegister={() =>
                registerMutation.mutate(undefined, {
                    onError: (error) => {
                        if (!isReauthenticationRequired(error)) return;
                        navigate(paths.userSettings.login, {
                            replace: true,
                            state: { errorResponse: { message: passkeyMessage.reauthenticationRequired, errors: {} } },
                        });
                    },
                })
            }
            onSkip={() => navigate(paths.resume.list, { replace: true })}
            loading={registerMutation.isPending}
        />
    );
};
