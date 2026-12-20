import { useCallback } from "react";
import { useLocation, useNavigate } from "react-router";

/**
 * 移る前の画面が location.state に入れると、戻るときに履歴をいくつ戻るかを変えられる値
 * (例: 送ったあとの画面から戻るときに、もう使わない入力の画面を飛ばす)
 */
export type GoBackState = { backSteps: number };

/** location.state から、履歴をいくつ戻るかを取る。値が無ければ1つ戻る */
const backStepsOf = (state: unknown) =>
    typeof state === "object" && state !== null && "backSteps" in state && typeof state.backSteps === "number"
        ? state.backSteps
        : 1;

/**
 * 1つ前の画面に戻る関数を返す
 * - アプリの中で移ってきた画面なら、ブラウザの履歴の1つ前に戻る(location.state の backSteps があれば、その数だけ戻る)
 * - URL を直接開いたときのように、アプリの中に1つ前の画面が無いときは、fallbackPath に移る
 *   (React Router は、最初に開いた画面の履歴に "default" の key を付ける)
 */
export const useGoBack = (fallbackPath: string) => {
    const navigate = useNavigate();
    const { key, state } = useLocation();
    const backSteps = backStepsOf(state);

    return useCallback(() => {
        if (key === "default") {
            navigate(fallbackPath, { replace: true });
            return;
        }
        navigate(-backSteps);
    }, [key, backSteps, navigate, fallbackPath]);
};
