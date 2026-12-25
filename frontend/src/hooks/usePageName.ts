import { useEffect } from "react";

import { usePageNameStore } from "@/stores";

/**
 * 開いているデータの名前を、帯の下の「いまの場所」の行に出す。画面を離れると消す
 * @param pageName 読み込み中のように、まだ分からないときは null
 */
export const usePageName = (pageName: string | null) => {
    const setPageName = usePageNameStore((state) => state.setPageName);

    useEffect(() => {
        setPageName(pageName);
        return () => setPageName(null);
    }, [pageName, setPageName]);
};
