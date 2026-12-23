import { useState } from "react";
import { Navigate } from "react-router";

import { paths } from "@/config/paths";
import { ChangePasswordForm, useChangePassword } from "@/features/user";
import { useUserAuthStore } from "@/stores";

export const ChangePasswordContainer = () => {
    const [nowPassword, setNowPassword] = useState("");
    const [newPassword, setNewPassword] = useState("");

    const { user } = useUserAuthStore();
    const changePasswordMutation = useChangePassword();

    // パスワードの変更はメールアドレスを使わないため、メールアドレスが設定待ちでも変更できる
    if (!user?.hasPassword) {
        return <Navigate to={paths.login} replace />;
    }

    const handleSubmit = () => {
        changePasswordMutation.mutate(
            { nowPassword, newPassword },
            {
                onSuccess: () => {
                    setNowPassword("");
                    setNewPassword("");
                },
            },
        );
    };

    return (
        <ChangePasswordForm
            nowPassword={nowPassword}
            newPassword={newPassword}
            onNowPasswordChange={(v) => {
                setNowPassword(v);
            }}
            onNewPasswordChange={(v) => {
                setNewPassword(v);
            }}
            onSubmit={handleSubmit}
            loading={changePasswordMutation.isPending}
        />
    );
};
