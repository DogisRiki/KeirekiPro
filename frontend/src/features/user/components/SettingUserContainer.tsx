import { Box, Tab, Tabs } from "@mui/material";
import { useEffect, useRef, useState } from "react";
import { Navigate, useNavigate, useSearchParams } from "react-router";

import { Dialog } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import type { ReauthenticationPurpose } from "@/features/user";
import {
    LoginSettings,
    NoticeSettings,
    PasskeyRegistrationDialog,
    PROFILE_IMAGE_TYPES,
    ProfileSettings,
    ReauthenticationDialog,
    useDeletePasskey,
    useDeleteUser,
    useReauthenticationGate,
    useRemoveAuthProvider,
    useUpdateUserInfo,
} from "@/features/user";
import { useGetUserInfo, useNavigationBlocker, useRegisterPasskey } from "@/hooks";
import { isPasskeySupported } from "@/lib/webauthn";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import type { Passkey } from "@/types";
import { isReauthenticationRequired } from "@/utils";

const MAX_FILE_SIZE = 1024 * 1024;

const TABS = [
    { value: "profile", label: "プロフィール", path: paths.user },
    { value: "login", label: "ログイン方法", path: paths.userSettings.login },
    { value: "notice", label: "お知らせと退会", path: paths.userSettings.notice },
] as const;

const TAB_PANEL_ID = "user-setting-tabpanel";

const getTabId = (value: string): string => `user-setting-tab-${value}`;

interface SelectedImage {
    file: File;
    previewUrl: string;
}

export const SettingUserContainer = () => {
    const { user, setLogin } = useUserAuthStore();
    const { setErrors } = useErrorMessageStore();
    const navigate = useNavigate();
    const [searchParams] = useSearchParams();
    // 連携先のアカウントでの本人確認から戻ったときの結果
    const reauthenticationResult = searchParams.get("reauthentication");

    const currentTab = TABS.find(({ value }) => value === searchParams.get("tab")) ?? TABS[0];
    const tabPanelRef = useRef<HTMLDivElement>(null);

    // 触っていないときは null にし、サーバーから届いた最新の値を出す
    const [usernameInput, setUsernameInput] = useState<string | null>(null);
    const [selectedImage, setSelectedImage] = useState<SelectedImage | null>(null);
    const isUsernameChanged = usernameInput !== null && usernameInput !== user?.username;
    const { dialogProps } = useNavigationBlocker(isUsernameChanged || selectedImage !== null);

    const gate = useReauthenticationGate(reauthenticationResult === "passkey");
    const [purpose, setPurpose] = useState<ReauthenticationPurpose>("passkey");
    const [registrationDialogOpen, setRegistrationDialogOpen] = useState(reauthenticationResult === "passkey");
    const [removingPasskey, setRemovingPasskey] = useState<Passkey | null>(null);

    const { data, isSuccess } = useGetUserInfo();
    // 後の操作が前の操作の結果を消さないように、送る部品を設定ごとに分ける
    const saveMutation = useUpdateUserInfo();
    const twoFactorMutation = useUpdateUserInfo();
    const adminMailMutation = useUpdateUserInfo();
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
        navigate(currentTab.path, { replace: true, state });
    }, [reauthenticationResult, navigate, currentTab.path]);

    useEffect(() => {
        if (isSuccess && data) {
            setLogin(data);
        }
    }, [isSuccess, data, setLogin]);

    // 画像を選び直したときと画面を離れるときに、前のプレビューをブラウザのメモリから外す
    useEffect(() => {
        if (!selectedImage) return;
        return () => URL.revokeObjectURL(selectedImage.previewUrl);
    }, [selectedImage]);

    // 種類の切り替えで「戻る」の行き先を増やさないように、履歴を置き換える
    const openTab = (path: string) => navigate(path, { replace: true });

    const handleMoveToProfile = () => {
        openTab(paths.user);
        // 押したリンクは画面から消えるので、キーボードの操作の続きを新しい中身から始められるようにする
        tabPanelRef.current?.focus();
    };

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

        setSelectedImage({ file, previewUrl: URL.createObjectURL(file) });
    };

    const handleSave = () => {
        saveMutation.mutate(
            {
                username: isUsernameChanged ? usernameInput : undefined,
                profileImage: selectedImage?.file,
            },
            {
                // 答えを待つ間に変えた内容は、保存していない変更として残す
                onSuccess: () => {
                    setUsernameInput((current) => (current === usernameInput ? null : current));
                    setSelectedImage((current) => (current === selectedImage ? null : current));
                },
            },
        );
    };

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

    // 答えを待つ間だけ押したあとの向きを出すので、失敗すると元の向きに戻る
    const pendingTwoFactor = twoFactorMutation.isPending ? twoFactorMutation.variables : undefined;
    const pendingAdminMail = adminMailMutation.isPending ? adminMailMutation.variables : undefined;

    const loading = [
        saveMutation,
        twoFactorMutation,
        adminMailMutation,
        removeProviderMutation,
        deleteUserMutation,
        registerPasskeyMutation,
        deletePasskeyMutation,
    ].some(({ isPending }) => isPending);

    return (
        <>
            <Box
                sx={{
                    mt: 3,
                    maxWidth: 720,
                    mx: "auto",
                    bgcolor: "background.paper",
                    borderRadius: 2,
                    boxShadow: 1,
                }}
            >
                <Tabs
                    value={currentTab.value}
                    variant="fullWidth"
                    aria-label="設定の種類"
                    sx={{ borderBottom: 1, borderColor: "divider" }}
                >
                    {TABS.map(({ value, label, path }) => (
                        <Tab
                            key={value}
                            value={value}
                            label={label}
                            id={getTabId(value)}
                            aria-controls={TAB_PANEL_ID}
                            onClick={() => openTab(path)}
                            sx={{ textTransform: "none", px: 1 }}
                        />
                    ))}
                </Tabs>
                <Box
                    ref={tabPanelRef}
                    role="tabpanel"
                    id={TAB_PANEL_ID}
                    aria-labelledby={getTabId(currentTab.value)}
                    tabIndex={-1}
                    sx={{ outline: "none" }}
                >
                    {currentTab.value === "profile" && (
                        <ProfileSettings
                            user={user}
                            username={usernameInput ?? user.username}
                            onUsernameChange={setUsernameInput}
                            profileImageUrl={selectedImage?.previewUrl ?? user.profileImage}
                            onProfileImageChange={handleProfileImageChange}
                            onSetEmail={() => askAndRun("email", () => navigate(paths.email.set))}
                            onSave={handleSave}
                            loading={loading}
                        />
                    )}
                    {currentTab.value === "login" && (
                        <LoginSettings
                            user={user}
                            twoFactorEnabled={pendingTwoFactor?.twoFactorAuthEnabled ?? user.twoFactorAuthEnabled}
                            onToggleTwoFactor={(twoFactorAuthEnabled) =>
                                twoFactorMutation.mutate({ twoFactorAuthEnabled })
                            }
                            passkeySupported={isPasskeySupported()}
                            onAddPasskey={() => askAndRun("passkey", registerPasskey)}
                            onRemovePasskey={setRemovingPasskey}
                            removingProvider={removeProviderMutation.variables}
                            onRemoveProvider={(provider) => removeProviderMutation.mutate(provider)}
                            onMoveToProfile={handleMoveToProfile}
                            loading={loading}
                        />
                    )}
                    {currentTab.value === "notice" && (
                        <NoticeSettings
                            adminMailOptIn={pendingAdminMail?.adminMailOptIn ?? user.adminMailOptIn}
                            onToggleAdminMailOptIn={(adminMailOptIn) => adminMailMutation.mutate({ adminMailOptIn })}
                            onDelete={handleDelete}
                        />
                    )}
                </Box>
            </Box>
            <Dialog
                open={dialogProps.open}
                variant="confirm"
                title="このページを離れますか？"
                description="保存されていない変更があります。このまま離れると、変更内容は失われます。"
                onClose={dialogProps.onClose}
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
