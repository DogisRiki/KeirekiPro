import { useEffect, type RefObject } from "react";

import { useLocationBarStore } from "@/stores";

/** 画面の上に固定した帯の高さ(64px)に、少しの余白を足した高さ */
const SCROLL_OFFSET = 80;
/** LocationBar の行に付けた高さと同じ値にする */
const LOCATION_BAR_HEIGHT = 40;

/**
 * 入力のエラーが出たときに、containerRef の中でいちばん上にあるエラーの欄まで画面を移す
 * - MUI は、エラーの欄のラベルと枠に "Mui-error" のクラスを付ける。文書の順で最初のものを、いちばん上のエラーとする
 * - 移った先の欄が上に固定した帯に隠れないよう、帯と「いまの場所」の行の高さの分だけ上に余白を残す
 */
export const useScrollToFirstError = (
    containerRef: RefObject<HTMLElement | null>,
    errors: Record<string, string[]>,
) => {
    useEffect(() => {
        if (Object.keys(errors).length === 0) return;
        const firstError = containerRef.current?.querySelector(".Mui-error");
        if (!firstError) return;
        const offset = SCROLL_OFFSET + (useLocationBarStore.getState().isHidden ? 0 : LOCATION_BAR_HEIGHT);
        const top = firstError.getBoundingClientRect().top + window.scrollY - offset;
        window.scrollTo({ top: Math.max(top, 0), behavior: "smooth" });
    }, [containerRef, errors]);
};
