import { useState } from "react";

/** 本人確認を有効とみなす時間。backend の10分が切れる直前に操作を始めないように、短くしてある */
const VERIFIED_DURATION_MS = 9 * 60 * 1000;

/**
 * 本人確認が要る操作を、確認が済んでから動かす。
 * 確認のあとに操作が失敗しても backend の確認は残るので、有効なうちは確認し直さずに操作を動かす
 * @param initiallyVerified 画面を開いた時点で確認が済んでいれば true
 */
export const useReauthenticationGate = (initiallyVerified: boolean) => {
    const [verifiedAt, setVerifiedAt] = useState(() => (initiallyVerified ? Date.now() : null));
    const [pendingAction, setPendingAction] = useState<(() => void) | null>(null);

    return {
        /** 確認の画面を出しているか */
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
