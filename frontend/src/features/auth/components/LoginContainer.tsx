import { Alert } from "@mui/material";
import { useEffect, useState } from "react";
import { useNavigate, useSearchParams } from "react-router";

import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import {
    EmailVerificationNotice,
    LoginForm,
    LoginMethods,
    useAuthorizeOidc,
    useLogin,
    usePasskeyLogin,
    useResendEmailVerificationForLogin,
} from "@/features/auth";
import { EmailNotVerifiedErrorResponseKind } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { isPasskeySupported } from "@/lib/webauthn";
import { useErrorMessageStore } from "@/stores";

const UNVERIFIED_EMAIL_MESSAGE =
    "このメールアドレスのアカウントがすでにあります。先にメールアドレスとパスワードでログインし、メールアドレスの確認を済ませてください。";

const isEmailNotVerified = (error: ApiError | null): boolean =>
    error?.status === 409 &&
    (error.data as { kind?: unknown } | undefined)?.kind === EmailNotVerifiedErrorResponseKind.UNVERIFIED_ACCOUNT_EMAIL;

export const LoginContainer = () => {
    const [showPassword, setShowPassword] = useState(false);
    const [email, setEmail] = useState("");
    const [password, setPassword] = useState("");
    const [searchParams] = useSearchParams();
    const navigate = useNavigate();
    const { clearErrors } = useErrorMessageStore();
    const loginMutation = useLogin();
    const passkeyLoginMutation = usePasskeyLogin();
    const oidcMutation = useAuthorizeOidc();
    const resendMutation = useResendEmailVerificationForLogin();

    // クエリの文字列は画面に出さず、決まった値のときだけ決まった文を出す
    const oidcError = searchParams.get("error");
    const showUnverifiedEmailMessage = oidcError === "unverified_email";
    const adminNeedsPasskeyLogin = oidcError === passkeyMessage.adminNeedsPasskeyLogin;

    useEffect(() => {
        if (!adminNeedsPasskeyLogin) return;
        navigate(paths.login, {
            replace: true,
            state: { errorResponse: { message: passkeyMessage.adminNeedsPasskeyLogin, errors: {} } },
        });
    }, [adminNeedsPasskeyLogin, navigate]);

    const switchMethod = (toPassword: boolean) => {
        clearErrors();
        loginMutation.reset();
        setShowPassword(toPassword);
    };

    return (
        <>
            {showUnverifiedEmailMessage && (
                <Alert severity="info" sx={{ mb: 3, textAlign: "left" }}>
                    {UNVERIFIED_EMAIL_MESSAGE}
                </Alert>
            )}
            {isEmailNotVerified(loginMutation.error) && (
                <EmailVerificationNotice
                    onSend={() => resendMutation.mutate({ email, password })}
                    loading={resendMutation.isPending}
                />
            )}
            {showPassword ? (
                <LoginForm
                    email={email}
                    password={password}
                    onEmailChange={setEmail}
                    onPasswordChange={setPassword}
                    onSubmit={() => loginMutation.mutate({ email, password })}
                    onUseOtherMethods={() => switchMethod(false)}
                    loading={loginMutation.isPending}
                />
            ) : (
                <LoginMethods
                    passkeySupported={isPasskeySupported()}
                    onPasskeyLogin={() => passkeyLoginMutation.mutate()}
                    onOidcLogin={(provider) => oidcMutation.mutate(provider)}
                    onUsePassword={() => switchMethod(true)}
                    loading={passkeyLoginMutation.isPending || oidcMutation.isPending}
                />
            )}
        </>
    );
};
