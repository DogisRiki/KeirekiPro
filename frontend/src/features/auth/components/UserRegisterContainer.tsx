import { useState } from "react";

import { UserRegisterForm, useUserRegister } from "@/features/auth";

/**
 * ユーザー新規登録コンテナ
 */
export const UserRegisterContainer = () => {
    const [email, setEmail] = useState("");

    const registerMutation = useUserRegister();

    return (
        <UserRegisterForm
            email={email}
            onEmailChange={setEmail}
            onSubmit={() => registerMutation.mutate({ email })}
            loading={registerMutation.isPending}
        />
    );
};
