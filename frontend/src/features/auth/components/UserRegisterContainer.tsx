import { useState } from "react";

import { OidcRegisterForm, useAuthorizeOidc, UserRegisterForm, useUserRegister } from "@/features/auth";
import { isPasskeySupported } from "@/lib/webauthn";

export const UserRegisterContainer = () => {
    const [email, setEmail] = useState("");
    const [adminMailOptIn, setAdminMailOptIn] = useState(true);

    const registerMutation = useUserRegister();
    const oidcMutation = useAuthorizeOidc();

    if (!isPasskeySupported()) {
        return (
            <OidcRegisterForm onSelect={(provider) => oidcMutation.mutate(provider)} loading={oidcMutation.isPending} />
        );
    }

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
