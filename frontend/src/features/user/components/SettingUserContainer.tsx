import { useCallback, useEffect, useState } from "react";
import { Navigate, useNavigate, useSearchParams } from "react-router";

import { Dialog } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import type { ReauthenticationPurpose } from "@/features/user";
import {
    createUserSettingMessages,
    isPasskeyRemovable,
    isProviderRemovable,
    isTwoFactorDisabled,
    PasskeyRegistrationDialog,
    PROFILE_IMAGE_TYPES,
    ReauthenticationDialog,
    SettingUserForm,
    useDeletePasskey,
    useDeleteUser,
    useReauthenticationGate,
    useRemoveAuthProvider,
    useUpdateUserInfo,
} from "@/features/user";
import { useGetUserInfo, useRegisterPasskey } from "@/hooks";
import { isPasskeySupported } from "@/lib/webauthn";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import type { Passkey } from "@/types";
import { isReauthenticationRequired } from "@/utils";

const MAX_FILE_SIZE = 1024 * 1024;

export const SettingUserContainer = () => {
    const { user, setLogin } = useUserAuthStore();
    const { setErrors } = useErrorMessageStore();
    const navigate = useNavigate();
    const [searchParams] = useSearchParams();
    // 連携先のアカウントでの本人確認から戻ったときの結果
    const reauthenticationResult = searchParams.get("reauthentication");

    const [username, setUsername] = useState(user?.username ?? "");
    const [profileImageFile, setProfileImageFile] = useState<File | null>(null);
    // 選んだ画像のプレビュー。選んでいないときは今の画像を出す
    const [previewUrl, setPreviewUrl] = useState<string | null>(null);
    // 利用者が触ったスイッチの値。触っていないときは、サーバーから届いた最新の設定を出す
    const [twoFactorInput, setTwoFactorInput] = useState<boolean | null>(null);
    const twoFactor = twoFactorInput ?? user?.twoFactorAuthEnabled ?? false;
    // 受信の設定のスイッチも、触っていないときはサーバーから届いた最新の設定を出す
    const [adminMailOptInInput, setAdminMailOptInInput] = useState<boolean | null>(null);
    const adminMailOptIn = adminMailOptInInput ?? user?.adminMailOptIn ?? true;

    const gate = useReauthenticationGate(reauthenticationResult === "passkey");
    const [purpose, setPurpose] = useState<ReauthenticationPurpose>("passkey");
    const [registrationDialogOpen, setRegistrationDialogOpen] = useState(reauthenticationResult === "passkey");
    const [removingPasskey, setRemovingPasskey] = useState<Passkey | null>(null);

    const { data, isSuccess } = useGetUserInfo();
    const updateMutation = useUpdateUserInfo();
    const removeProviderMutation = useRemoveAuthProvider();
    const deleteUserMutation = useDeleteUser();
    const registerPasskeyMutation = useRegisterPasskey();
    const deletePasskeyMutation = useDeletePasskey();

    // 画面を読み直したときに同じ結果をもう一度扱わないように、URL から結果を消す
    useEffect(() => {
        if (reauthenticationResult !== "passkey" && reauthenticationResult !== "failed") return;
        const state =
            reauthenticationResult === "failed"
                ? { errorResponse: { message: passkeyMessage.reauthenticationFailed, errors: {} } }
                : undefined;
        navigate(paths.user, { replace: true, state });
    }, [reauthenticationResult, navigate]);

    useEffect(() => {
        if (isSuccess && data) {
            setLogin(data);
        }
    }, [isSuccess, data, setLogin]);

    // 画像を選び直したときと画面を離れるときに、前のプレビューをブラウザのメモリから外す
    useEffect(() => {
        if (!previewUrl) return;
        return () => URL.revokeObjectURL(previewUrl);
    }, [previewUrl]);

    const handleProfileImageChange = (file: File | null) => {
        if (!file) return;

        if (!PROFILE_IMAGE_TYPES.includes(file.type)) {
            setErrors({
                message: "プロフィール画像はJPEG、PNG、GIFのいずれかである必要があります。",
                errors: {},
            });
            return;
        }

        if (file.size > MAX_FILE_SIZE) {
            setErrors({
                message: "プロフィール画像のサイズは1MB以下である必要があります。",
                errors: {},
            });
            return;
        }

        setProfileImageFile(file);
        setPreviewUrl(URL.createObjectURL(file));
    };

    const handleSave = useCallback(() => {
        if (!user) return;

        updateMutation.mutate({
            username: username !== user.username ? username : undefined,
            profileImage: profileImageFile ?? undefined,
            twoFactorAuthEnabled: user.hasPassword && twoFactor !== user.twoFactorAuthEnabled ? twoFactor : undefined,
            adminMailOptIn: adminMailOptIn !== user.adminMailOptIn ? adminMailOptIn : undefined,
        });
    }, [username, profileImageFile, twoFactor, adminMailOptIn, user, updateMutation]);

    const handleDelete = () => {
        deleteUserMutation.mutate();
    };

    const askAndRun = (nextPurpose: ReauthenticationPurpose, action: () => void) => {
        setPurpose(nextPurpose);
        gate.run(action);
    };

    const passkeyOperationOptions = {
        onSuccess: gate.reset,
        onError: (error: unknown) => {
            if (!isReauthenticationRequired(error)) return;
            gate.reset();
            setErrors({ message: passkeyMessage.reauthenticationRequired, errors: {} });
        },
    };

    const registerPasskey = () => registerPasskeyMutation.mutate(undefined, passkeyOperationOptions);

    const handleRemovePasskeyConfirmed = (confirmed: boolean) => {
        setRemovingPasskey(null);
        if (!confirmed || !removingPasskey) return;
        askAndRun("passkey", () => deletePasskeyMutation.mutate(removingPasskey.id, passkeyOperationOptions));
    };

    if (reauthenticationResult === "email") return <Navigate to={paths.email.set} replace />;

    if (!user) return <></>;

    return (
        <>
            <SettingUserForm
                email={user.email}
                emailVerified={user.emailVerified}
                pendingEmail={user.pendingEmail}
                username={username}
                onUsernameChange={setUsername}
                profileImageUrl={previewUrl ?? user.profileImage}
                onProfileImageChange={handleProfileImageChange}
                showTwoFactor={user.hasPassword}
                twoFactorEnabled={twoFactor}
                twoFactorDisabled={isTwoFactorDisabled(user)}
                onToggleTwoFactor={setTwoFactorInput}
                adminMailOptIn={adminMailOptIn}
                onToggleAdminMailOptIn={setAdminMailOptInInput}
                onSetEmail={() => askAndRun("email", () => navigate(paths.email.set))}
                passkeys={user.passkeys}
                passkeySupported={isPasskeySupported()}
                canRemovePasskey={isPasskeyRemovable(user)}
                onAddPasskey={() => askAndRun("passkey", registerPasskey)}
                onRemovePasskey={setRemovingPasskey}
                authProviders={user.authProviders}
                canRemoveProvider={isProviderRemovable(user)}
                onRemoveProvider={(p) => removeProviderMutation.mutate(p)}
                messages={createUserSettingMessages(user)}
                onSave={handleSave}
                onDelete={handleDelete}
                loading={[
                    updateMutation,
                    removeProviderMutation,
                    deleteUserMutation,
                    registerPasskeyMutation,
                    deletePasskeyMutation,
                ].some(({ isPending }) => isPending)}
            />
            <PasskeyRegistrationDialog
                open={registrationDialogOpen}
                onClose={() => setRegistrationDialogOpen(false)}
                onRegister={() => {
                    setRegistrationDialogOpen(false);
                    registerPasskey();
                }}
            />
            {removingPasskey && (
                <Dialog
                    open
                    variant="confirm"
                    title="パスキーの削除"
                    description={`「${removingPasskey.name}」を削除しますか？削除すると、このパスキーではログインできなくなります。`}
                    onClose={handleRemovePasskeyConfirmed}
                />
            )}
            {gate.isAsking && (
                <ReauthenticationDialog
                    user={user}
                    purpose={purpose}
                    onClose={gate.cancel}
                    onVerified={gate.complete}
                />
            )}
        </>
    );
};
