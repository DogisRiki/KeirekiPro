import { useCallback } from "react";
import { useLocation, useNavigate } from "react-router";

/**
 * 1つ前の画面に戻る関数を返す
 * - アプリの中で移ってきた画面なら、ブラウザの履歴の1つ前に戻る
 * - URL を直接開いたときのように、アプリの中に1つ前の画面が無いときは、fallbackPath に移る
 *   (React Router は、最初に開いた画面の履歴に "default" の key を付ける)
 */
export const useGoBack = (fallbackPath: string) => {
    const navigate = useNavigate();
    const { key } = useLocation();

    return useCallback(() => {
        if (key === "default") {
            navigate(fallbackPath, { replace: true });
            return;
        }
        navigate(-1);
    }, [key, navigate, fallbackPath]);
};
