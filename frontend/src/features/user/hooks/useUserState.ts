import { useMemo } from "react";

import { UserState } from "@/features/user";
import { useUserAuthStore } from "@/stores";
import type { User } from "@/types";

export const getUserState = (user: User | null): UserState => {
    if (!user) return UserState.UNKNOWN;

    const hasEmail = Boolean(user.email);
    const hasPassword = user.hasPassword;
    const providerCount = Array.isArray(user.authProviders) ? user.authProviders.length : 0;
    const hasProvider = providerCount > 0;

    switch (true) {
        case hasEmail && hasPassword && !hasProvider:
            return UserState.EMAIL_PASSWORD;

        case hasEmail && !hasPassword && hasProvider:
            return UserState.EMAIL_WITH_PROVIDER;

        case !hasEmail && !hasPassword && hasProvider:
            return UserState.PROVIDER_ONLY;

        case hasEmail && hasPassword && hasProvider:
            return UserState.EMAIL_PASSWORD_WITH_PROVIDER;

        case !hasEmail && hasPassword && hasProvider:
            return UserState.PASSWORD_WITH_PROVIDER;

        default:
            return UserState.UNKNOWN; // ここには基本来ない
    }
};

export const useUserState = (): UserState => {
    const { user } = useUserAuthStore();
    return useMemo(() => getUserState(user), [user]);
};
