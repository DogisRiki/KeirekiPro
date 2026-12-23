import { useCallback, useEffect, useState } from "react";
import type { BlockerFunction } from "react-router";
import { useBlocker } from "react-router";

import { useLeaveGuardStore, useUserAuthStore } from "@/stores";

interface UseNavigationBlockerReturn {
    dialogProps: {
        open: boolean;
        onClose: (confirmed: boolean) => void;
    };
}

/**
 * 保存していない変更があるときに、画面を離れてよいかの確かめを出す。パスが同じままクエリだけが変わる移動は止めない
 */
export const useNavigationBlocker = (isDirty: boolean): UseNavigationBlockerReturn => {
    const setConfirmLeave = useLeaveGuardStore((state) => state.setConfirmLeave);
    // 画面の移動を伴わない操作(ログアウトなど)の確かめの答えを返す関数
    const [resolveLeave, setResolveLeave] = useState<((confirmed: boolean) => void) | null>(null);

    const shouldBlock = useCallback<BlockerFunction>(
        ({ currentLocation, nextLocation }) => {
            if (currentLocation.pathname === nextLocation.pathname) {
                return false;
            }
            // ログアウトしたあとのログイン画面への移動は、確かめを済ませているので止めない
            if (!useUserAuthStore.getState().isAuthenticated) {
                return false;
            }
            return isDirty;
        },
        [isDirty],
    );

    const blocker = useBlocker(shouldBlock);

    // 保存していない変更があるあいだ、画面の移動を伴わない操作の前に確かめを出せるようにする
    useEffect(() => {
        if (!isDirty) return;
        setConfirmLeave(() => new Promise<boolean>((resolve) => setResolveLeave(() => resolve)));
        return () => setConfirmLeave(null);
    }, [isDirty, setConfirmLeave]);

    useEffect(() => {
        if (!isDirty) return;
        const handleBeforeUnload = (event: BeforeUnloadEvent) => {
            // ログインが終わって編集中のデータを消したときは、描き直す前でも止めない
            if (useUserAuthStore.getState().isAuthenticated) {
                event.preventDefault();
            }
        };

        window.addEventListener("beforeunload", handleBeforeUnload);
        return () => {
            window.removeEventListener("beforeunload", handleBeforeUnload);
        };
    }, [isDirty]);

    const handleDialogClose = useCallback(
        (confirmed: boolean) => {
            if (resolveLeave) {
                resolveLeave(confirmed);
                setResolveLeave(null);
            } else if (confirmed) {
                blocker.proceed?.();
            } else {
                blocker.reset?.();
            }
        },
        [blocker, resolveLeave],
    );

    return {
        dialogProps: {
            open: blocker.state === "blocked" || resolveLeave !== null,
            onClose: handleDialogClose,
        },
    };
};
