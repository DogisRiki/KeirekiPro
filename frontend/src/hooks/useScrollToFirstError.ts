import { useEffect, type RefObject } from "react";

import { useLocationBarStore } from "@/stores";

/** 画面の上に固定したヘッダーの高さ(64px)に、少しの余白を足した高さ */
const SCROLL_OFFSET = 80;
/** LocationBar の行と、行を戻すボタンに付けた高さと同じ値にする */
const LOCATION_BAR_HEIGHT = 40;
const SHOW_BUTTON_HEIGHT = 24;

/**
 * 入力のエラーが出たときに、containerRef の中でいちばん上にあるエラーの欄まで画面を移す
 * - MUI は、エラーの欄のラベルと枠に "Mui-error" のクラスを付ける。文書の順で最初のものを、いちばん上のエラーとする
 * - 移った先の入力項目が上に固定したヘッダーに隠れないよう、ヘッダーと、その下に出る行かボタンの高さの分だけ上に余白を残す
 */
export const useScrollToFirstError = (
    containerRef: RefObject<HTMLElement | null>,
    errors: Record<string, string[]>,
) => {
    useEffect(() => {
        if (Object.keys(errors).length === 0) return;
        const firstError = containerRef.current?.querySelector(".Mui-error");
        if (!firstError) return;
        const { isHidden } = useLocationBarStore.getState();
        const offset = SCROLL_OFFSET + (isHidden ? SHOW_BUTTON_HEIGHT : LOCATION_BAR_HEIGHT);
        const top = firstError.getBoundingClientRect().top + window.scrollY - offset;
        window.scrollTo({ top: Math.max(top, 0), behavior: "smooth" });
    }, [containerRef, errors]);
};
