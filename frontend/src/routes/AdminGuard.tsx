import { Outlet } from "react-router";

import { NotFound } from "@/components/errors";
import { useRefreshRoles } from "@/hooks";
import { useUserAuthStore } from "@/stores";

/**
 * 利用者が役割 ADMIN を持たないときは、見つからない画面を出し、子の画面を描かない
 */
export const AdminGuard = () => {
    const isAdmin = useUserAuthStore((state) => state.user?.roles.includes("ADMIN") ?? false);
    useRefreshRoles(isAdmin);

    if (!isAdmin) {
        return <NotFound variant="content" />;
    }
    return <Outlet />;
};
