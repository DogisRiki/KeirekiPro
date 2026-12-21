import { useState } from "react";

import { UserRegisterForm, useUserRegister } from "@/features/auth";

/**
 * ユーザー新規登録コンテナ
 */
export const UserRegisterContainer = () => {
    const [email, setEmail] = useState("");
    const [adminMailOptIn, setAdminMailOptIn] = useState(true);

    const registerMutation = useUserRegister();

    return (
        <UserRegisterForm
            email={email}
            onEmailChange={setEmail}
            adminMailOptIn={adminMailOptIn}
            onAdminMailOptInChange={setAdminMailOptIn}
            onSubmit={() => registerMutation.mutate({ email, adminMailOptIn })}
            loading={registerMutation.isPending}
        />
    );
};
