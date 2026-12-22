import { useState } from "react";

/** 本人確認を有効とみなす時間。backend の10分が切れる直前に操作を始めないように、短くしてある */
const VERIFIED_DURATION_MS = 9 * 60 * 1000;

export const useReauthenticationGate = (initiallyVerified: boolean) => {
    const [verifiedAt, setVerifiedAt] = useState(() => (initiallyVerified ? Date.now() : null));
    const [pendingAction, setPendingAction] = useState<(() => void) | null>(null);

    return {
        isAsking: pendingAction !== null,
        run: (action: () => void) => {
            if (verifiedAt !== null && Date.now() - verifiedAt < VERIFIED_DURATION_MS) {
                action();
                return;
            }
            setPendingAction(() => action);
        },
        cancel: () => setPendingAction(null),
        complete: () => {
            setVerifiedAt(Date.now());
            setPendingAction(null);
            pendingAction?.();
        },
        /** 操作が済んだときと、backend が確認を求めたときに呼ぶ */
        reset: () => setVerifiedAt(null),
    };
};
