import { useTheme } from "@mui/material";

import githubMarkWhite from "@/assets/brand/github-mark-white.svg";
import githubMark from "@/assets/brand/github-mark.svg";
import googleG from "@/assets/brand/google-g.svg";

/** 記号を出す会社 */
export type Brand = "github" | "google";

export interface BrandIconProps {
    /** 記号を出す会社 */
    brand: Brand;
    /** 幅と高さ。数は px で読む。省くと文字と同じ大きさにする */
    size?: number | string;
}

/**
 * GitHub と Google が配る公式の記号を、形と色を変えずに出す。
 * GitHub の記号は、明るい画面の色の設定で黒の版、暗い設定で白の版を使う。Google の記号は、色の付いた版を使う。
 * 記号は飾りなので、読み上げられないよう alt を空にする
 */
export const BrandIcon = ({ brand, size = "1em" }: BrandIconProps) => {
    const { palette } = useTheme();
    const githubSrc = palette.mode === "dark" ? githubMarkWhite : githubMark;
    const length = typeof size === "number" ? `${size}px` : size;

    return <img src={brand === "google" ? googleG : githubSrc} alt="" style={{ width: length, height: length }} />;
};
