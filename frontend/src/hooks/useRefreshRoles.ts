import { useQueryClient } from "@tanstack/react-query";
import { useEffect } from "react";
import { useLocation } from "react-router";

import { getUserInfo } from "@/hooks/useGetUserInfo";
import { isApiError } from "@/lib/apiClient";
import { useUserAuthStore } from "@/stores";

const refreshRoles = async () => {
    try {
        const { roles } = await getUserInfo();
        useUserAuthStore.getState().updateUserInfo({ roles });
    } catch {
        // 誤りは apiClient が画面に出す。役割は今のままにする
    }
};

const isForbidden = (error: unknown) => isApiError(error) && error.status === 403;

/**
 * 画面を移ったときと、要求が 403 で断られたときに、利用者の役割を取り直す。
 * 権限はほかの管理者がいつでも解除でき、解除された人はログインしたままなので、画面が持つ役割が古くなる
 * @param enabled 偽のときは取り直さない
 */
export const useRefreshRoles = (enabled: boolean) => {
    const queryClient = useQueryClient();
    const { pathname } = useLocation();

    useEffect(() => {
        if (enabled) void refreshRoles();
    }, [enabled, pathname]);

    useEffect(() => {
        if (!enabled) return;
        const unsubscribes = [
            queryClient.getQueryCache().subscribe((event) => {
                if (event.type === "updated" && event.action.type === "error" && isForbidden(event.action.error)) {
                    void refreshRoles();
                }
            }),
            queryClient.getMutationCache().subscribe((event) => {
                if (event.type === "updated" && event.action.type === "error" && isForbidden(event.action.error)) {
                    void refreshRoles();
                }
            }),
        ];
        return () => unsubscribes.forEach((unsubscribe) => unsubscribe());
    }, [enabled, queryClient]);
};
