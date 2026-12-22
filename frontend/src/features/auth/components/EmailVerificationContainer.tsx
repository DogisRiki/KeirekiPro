import { Alert, Box, Typography } from "@mui/material";
import { useEffect, useState } from "react";
import { generatePath, Navigate, useLocation, useNavigate } from "react-router";

import { Button, Link, Loading } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import {
    CompleteRegistrationForm,
    ResetPasswordForm,
    SocialButtons,
    useAuthorizeOidc,
    useCompleteUserRegistration,
    useResendEmailVerification,
    useResetPassword,
    useVerifyEmail,
} from "@/features/auth";
import type { VerifyEmailResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { isPasskeySupported, PasskeyCeremonyError } from "@/lib/webauthn";

const INVALID_MESSAGE = "このリンクは正しくありません。";

const PasswordResetSection = ({ passwordResetToken }: { passwordResetToken: string }) => {
    const [password, setPassword] = useState("");
    const [confirmPassword, setConfirmPassword] = useState("");
    const resetPasswordMutation = useResetPassword();

    return (
        <>
            <Typography variant="body1" sx={{ mb: 2 }}>
                メールアドレスの確認が済みました。続けて新しいパスワードを設定してください。
            </Typography>
            <ResetPasswordForm
                password={password}
                confirmPassword={confirmPassword}
                onPasswordChange={setPassword}
                onConfirmPasswordChange={setConfirmPassword}
                onSubmit={() => resetPasswordMutation.mutate({ token: passwordResetToken, password, confirmPassword })}
                loading={resetPasswordMutation.isPending}
            />
        </>
    );
};

const CompleteRegistrationSection = ({
    token,
    onCompleted,
}: {
    token: string;
    onCompleted: (response: VerifyEmailResponse) => void;
}) => {
    const [username, setUsername] = useState("");
    const [ceremonyFailed, setCeremonyFailed] = useState(false);
    const completeMutation = useCompleteUserRegistration();
    const oidcMutation = useAuthorizeOidc();

    const socialButtons = (
        <Box sx={{ display: "flex", flexDirection: "column", alignItems: "center" }}>
            <SocialButtons
                action="登録"
                onSelect={(provider) => oidcMutation.mutate(provider)}
                disabled={oidcMutation.isPending || completeMutation.isPending}
            />
        </Box>
    );

    if (!isPasskeySupported()) {
        return (
            <>
                <Alert severity="warning" sx={{ textAlign: "left", mb: 3 }}>
                    {passkeyMessage.unsupported}
                    対応している端末でこのリンクを開くか、GoogleまたはGitHubのアカウントで登録してください。
                </Alert>
                {socialButtons}
            </>
        );
    }

    return (
        <>
            <Typography variant="body1" sx={{ mb: 2 }}>
                ユーザー名を決めて、パスキーを登録してください。パスキーを登録すると、指紋認証や顔認証、端末のPINでログインできます。
            </Typography>
            <CompleteRegistrationForm
                username={username}
                onUsernameChange={setUsername}
                onSubmit={() =>
                    completeMutation.mutate(
                        { token, username },
                        {
                            onSuccess: onCompleted,
                            onError: (error) => {
                                if (error instanceof PasskeyCeremonyError) setCeremonyFailed(true);
                            },
                        },
                    )
                }
                loading={completeMutation.isPending}
            />
            {ceremonyFailed && (
                <>
                    <Typography variant="body2" sx={{ mt: 4, mb: 2 }}>
                        パスキーを登録できない場合は、GoogleまたはGitHubのアカウントで登録できます。
                    </Typography>
                    {socialButtons}
                </>
            )}
        </>
    );
};

const VerificationResult = ({
    response,
    registered,
    token,
    onRegistrationCompleted,
}: {
    response: VerifyEmailResponse;
    /** response が、リンクを開いたときの結果でなく、登録の仕上げの結果なら true */
    registered: boolean;
    token: string;
    onRegistrationCompleted: (response: VerifyEmailResponse) => void;
}) => {
    const navigate = useNavigate();
    const resendMutation = useResendEmailVerification();

    const loginButton = (
        <Button sx={{ mt: 2 }} onClick={() => navigate(paths.login, { replace: true })}>
            ログイン画面へ
        </Button>
    );

    switch (response.result) {
        case "VERIFIED":
            return (
                <>
                    <Typography variant="body1">
                        {registered
                            ? "登録が完了しました。パスキーでログインしてください。"
                            : "メールアドレスの確認が済み、手続きが完了しました。ログインしてください。"}
                    </Typography>
                    {loginButton}
                </>
            );
        case "REGISTRATION_READY":
            return <CompleteRegistrationSection token={token} onCompleted={onRegistrationCompleted} />;
        case "PASSWORD_RESET_READY":
            return response.passwordResetToken ? (
                <PasswordResetSection passwordResetToken={response.passwordResetToken} />
            ) : (
                <Typography variant="body1">{INVALID_MESSAGE}</Typography>
            );
        case "PASSKEY_ENROLLMENT_READY":
            return response.passkeyRegistrationToken ? (
                <Navigate
                    to={generatePath(paths.passkey.reset, { token: response.passkeyRegistrationToken })}
                    replace
                />
            ) : (
                <Typography variant="body1">{INVALID_MESSAGE}</Typography>
            );
        case "ALREADY_VERIFIED":
            return (
                <>
                    <Typography variant="body1">
                        メールアドレスの確認はすでに済んでいます。ログインしてください。
                    </Typography>
                    {loginButton}
                </>
            );
        case "EXPIRED":
            return (
                <>
                    <Typography variant="body1">
                        このリンクは使えなくなっています。確認のメールを送り直してください。
                    </Typography>
                    <Button
                        sx={{ mt: 2 }}
                        onClick={() => resendMutation.mutate({ token })}
                        disabled={resendMutation.isPending}
                    >
                        確認のメールを送り直す
                    </Button>
                </>
            );
        case "REGISTRATION_GONE":
            return (
                <>
                    <Typography variant="body1" sx={{ mb: 2 }}>
                        このリンクは使えなくなっています。お手数ですが、もう一度登録してください。
                    </Typography>
                    <Link to={paths.register} variant="body2">
                        登録の画面へ
                    </Link>
                </>
            );
        case "EMAIL_TAKEN":
            return (
                <Typography variant="body1">
                    このメールアドレスは、すでにほかのアカウントが使っているため、使えません。
                </Typography>
            );
        default:
            return <Typography variant="body1">{INVALID_MESSAGE}</Typography>;
    }
};

/**
 * URL の # 以降からトークンを読み、確認の API を1回だけ呼んで、結果ごとの文とボタンを出す
 */
export const EmailVerificationContainer = () => {
    const { hash } = useLocation();
    const [token] = useState(() => hash.replace(/^#/, ""));
    const { data, isPending, isError } = useVerifyEmail(token);
    // 登録の仕上げを送ったあとは、リンクを開いたときの結果の代わりに、仕上げの結果を出す
    const [registrationResponse, setRegistrationResponse] = useState<VerifyEmailResponse | null>(null);

    // トークンを読んだあと、ブラウザの履歴とアドレスバーにトークンを残さない
    useEffect(() => {
        if (window.location.hash) {
            window.history.replaceState(
                window.history.state,
                "",
                `${window.location.pathname}${window.location.search}`,
            );
        }
    }, []);

    if (!token || isError) {
        return <Typography variant="body1">{INVALID_MESSAGE}</Typography>;
    }

    if (isPending) {
        return <Loading active variant="content" />;
    }

    return (
        <Box>
            <VerificationResult
                response={registrationResponse ?? data}
                registered={registrationResponse !== null}
                token={token}
                onRegistrationCompleted={setRegistrationResponse}
            />
        </Box>
    );
};
