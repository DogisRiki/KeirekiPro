import { Box, DialogActions, DialogContent, DialogContentText, DialogTitle, Dialog as MuiDialog } from "@mui/material";
import type { ReactNode } from "react";
import { useState } from "react";

import { Button, OtpInput, PasswordTextField } from "@/components/ui";
import type { ReauthenticationPurpose } from "@/features/user";
import {
    useReauthenticateWithPasskey,
    useReauthenticateWithPassword,
    useReauthenticateWithTwoFactorCode,
    useStartOidcReauthentication,
} from "@/features/user";
import { useErrorMessageStore } from "@/stores";
import type { AuthProvider, User } from "@/types";
import { stringListToBulletList } from "@/utils";

const PROVIDER_LABEL: Record<AuthProvider, string> = { google: "Google", github: "Github" };

interface StepProps {
    onClose: () => void;
    onVerified: () => void;
}

const DialogBody = ({ text, children, actions }: { text: string; children?: ReactNode; actions: ReactNode }) => (
    <>
        {/* form で包むと見出しの隣の要素でなくなり、MUI が上の余白を消さない */}
        <DialogContent sx={{ pt: 0 }}>
            <DialogContentText sx={{ whiteSpace: "pre-line" }}>{text}</DialogContentText>
            {children}
        </DialogContent>
        <DialogActions>{actions}</DialogActions>
    </>
);

const CancelButton = ({ onClick }: { onClick: () => void }) => (
    <Button variant="text" onClick={onClick}>
        キャンセル
    </Button>
);

const PasskeyStep = ({ onClose, onVerified }: StepProps) => {
    const mutation = useReauthenticateWithPasskey();

    return (
        <DialogBody
            text="続けるには、登録済みのパスキーで本人確認をしてください。"
            actions={
                <>
                    <CancelButton onClick={onClose} />
                    <Button
                        variant="text"
                        onClick={() => mutation.mutate(undefined, { onSuccess: onVerified })}
                        disabled={mutation.isPending}
                    >
                        パスキーで確認
                    </Button>
                </>
            }
        />
    );
};

const PasswordStep = ({
    purpose,
    onClose,
    onVerified,
    onCodeSent,
}: StepProps & { purpose: ReauthenticationPurpose; onCodeSent: () => void }) => {
    const [password, setPassword] = useState("");
    const { errors } = useErrorMessageStore();
    const mutation = useReauthenticateWithPassword();

    return (
        <form
            onSubmit={(e) => {
                e.preventDefault();
                mutation.mutate(
                    { password },
                    { onSuccess: ({ status }) => (status === 202 ? onCodeSent() : onVerified()) },
                );
            }}
        >
            <DialogBody
                text={
                    purpose === "passkey"
                        ? "続けるには、パスワードを入力してください。\nパスキーを登録すると、パスワードは削除されます。次回からはパスキーでログインしてください。"
                        : "続けるには、パスワードを入力してください。"
                }
                actions={
                    <>
                        <CancelButton onClick={onClose} />
                        <Button type="submit" variant="text" disabled={mutation.isPending}>
                            確認
                        </Button>
                    </>
                }
            >
                <PasswordTextField
                    label="パスワード"
                    fullWidth
                    required
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    error={!!errors.password?.length}
                    helperText={stringListToBulletList(errors.password)}
                    slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                    sx={{ mt: 3 }}
                />
            </DialogBody>
        </form>
    );
};

const CodeStep = ({ onClose, onVerified, onRejected }: StepProps & { onRejected: () => void }) => {
    const [code, setCode] = useState("");
    const mutation = useReauthenticateWithTwoFactorCode();

    return (
        <form
            onSubmit={(e) => {
                e.preventDefault();
                mutation.mutate(
                    { code },
                    {
                        onSuccess: onVerified,
                        onError: ({ status }) => {
                            if (status === 400) onRejected();
                        },
                    },
                );
            }}
        >
            <DialogBody
                text={
                    "登録されたメールアドレスに認証コードを送信しました。\nメールをご確認のうえ認証コードを入力してください。"
                }
                actions={
                    <>
                        <CancelButton onClick={onClose} />
                        <Button type="submit" variant="text" disabled={code.length !== 6 || mutation.isPending}>
                            確認
                        </Button>
                    </>
                }
            >
                <Box sx={{ display: "flex", justifyContent: "center", mt: 3, mx: { xs: -2, sm: 0 } }}>
                    <OtpInput value={code} onChange={setCode} length={6} />
                </Box>
            </DialogBody>
        </form>
    );
};

const ProviderStep = ({
    purpose,
    providers,
    onClose,
}: {
    purpose: ReauthenticationPurpose;
    providers: AuthProvider[];
    onClose: () => void;
}) => {
    const mutation = useStartOidcReauthentication();

    return (
        <DialogBody
            text="続けるには、連携しているアカウントで本人確認をしてください。"
            actions={
                <>
                    <CancelButton onClick={onClose} />
                    {providers.map((provider) => (
                        <Button
                            key={provider}
                            variant="text"
                            onClick={() => mutation.mutate({ provider, purpose })}
                            disabled={mutation.isPending}
                        >
                            {PROVIDER_LABEL[provider]}で確認
                        </Button>
                    ))}
                </>
            }
        />
    );
};

export interface ReauthenticationDialogProps extends StepProps {
    user: User;
    purpose: ReauthenticationPurpose;
}

/**
 * 本人確認の方法は backend と同じ順で選ぶ。パスキー、パスワード、連携先のアカウントの順に、持っているものを使う
 */
export const ReauthenticationDialog = ({ user, purpose, onClose, onVerified }: ReauthenticationDialogProps) => {
    const [codeSent, setCodeSent] = useState(false);

    const step = () => {
        if (user.passkeys.length > 0) return <PasskeyStep onClose={onClose} onVerified={onVerified} />;
        if (!user.hasPassword) {
            return <ProviderStep purpose={purpose} providers={user.authProviders} onClose={onClose} />;
        }
        // 認証コードを断られたときは、backend の文言のとおり最初の段からやり直す
        return codeSent ? (
            <CodeStep onClose={onClose} onVerified={onVerified} onRejected={() => setCodeSent(false)} />
        ) : (
            <PasswordStep
                purpose={purpose}
                onClose={onClose}
                onVerified={onVerified}
                onCodeSent={() => setCodeSent(true)}
            />
        );
    };

    return (
        <MuiDialog open maxWidth="sm" fullWidth onClose={onClose} aria-labelledby="reauthentication-dialog-title">
            <DialogTitle id="reauthentication-dialog-title">本人確認</DialogTitle>
            {step()}
        </MuiDialog>
    );
};
