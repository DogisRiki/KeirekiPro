import { Alert } from "@mui/material";
import { useState } from "react";
import { useSearchParams } from "react-router";

import {
    EmailVerificationNotice,
    LoginForm,
    useAuthorizeOidc,
    useLogin,
    useResendEmailVerificationForLogin,
} from "@/features/auth";
import { EmailNotVerifiedErrorResponseKind } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

const UNVERIFIED_EMAIL_MESSAGE =
    "このメールアドレスのアカウントがすでにあります。先にメールアドレスとパスワードでログインし、メールアドレスの確認を済ませてください。";

/**
 * ログインの失敗が、メールアドレスの確認がまだであることの 409 かを調べる
 * @param error ログインの失敗
 * @returns メールアドレスの確認がまだなら true
 */
const isEmailNotVerified = (error: ApiError | null): boolean =>
    error?.status === 409 &&
    (error.data as { kind?: unknown } | undefined)?.kind === EmailNotVerifiedErrorResponseKind.UNVERIFIED_ACCOUNT_EMAIL;

/**
 * ログインコンテナ
 */
export const LoginContainer = () => {
    const [email, setEmail] = useState("");
    const [password, setPassword] = useState("");
    const [searchParams] = useSearchParams();
    const loginMutation = useLogin();
    const oidcMutation = useAuthorizeOidc();
    const resendMutation = useResendEmailVerificationForLogin();

    // クエリの文字列は画面に出さず、決まった値のときだけ決まった文を出す
    const showUnverifiedEmailMessage = searchParams.get("error") === "unverified_email";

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
            <LoginForm
                email={email}
                password={password}
                onEmailChange={(v) => {
                    setEmail(v);
                }}
                onPasswordChange={(v) => {
                    setPassword(v);
                }}
                onSubmit={() => loginMutation.mutate({ email, password })}
                onOidcLogin={(provider) => oidcMutation.mutate(provider)}
                loading={loginMutation.isPending || oidcMutation.isPending}
            />
        </>
    );
};
