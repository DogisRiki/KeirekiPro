import { ThemeProvider } from "@mui/material";
import { screen } from "@testing-library/react";

import githubMarkWhite from "@/assets/brand/github-mark-white.svg";
import githubMark from "@/assets/brand/github-mark.svg";
import googleG from "@/assets/brand/google-g.svg";
import { type Brand, BrandIcon, type BrandIconProps } from "@/components/ui/BrandIcon";
import { darkTheme, lightTheme } from "@/config/theme";
import { getBrandIcons, getIconSize, renderWithProviders } from "@/test";

/** 画面の色の設定を決めて記号を出し、出した要素を返す */
const renderIcon = (props: BrandIconProps, mode: "light" | "dark" = "light") => {
    const { container } = renderWithProviders(
        <ThemeProvider theme={mode === "light" ? lightTheme : darkTheme}>
            <BrandIcon {...props} />
        </ThemeProvider>,
    );
    const icons = getBrandIcons(container);
    expect(icons).toHaveLength(1);
    return icons[0];
};

describe("BrandIcon", () => {
    it.each<[Brand, "light" | "dark", string]>([
        ["github", "light", githubMark],
        ["github", "dark", githubMarkWhite],
        ["google", "light", googleG],
        ["google", "dark", googleG],
    ])("画面の色の設定に合う記号のファイルを img で出す(%s の %s)", (brand, mode, expected) => {
        const icon = renderIcon({ brand }, mode);

        expect(icon.tagName).toBe("IMG");
        // 小さいファイルは、組み立てたときに中身を書いた URL になるので、読み込んだ値と比べる
        expect(icon).toHaveAttribute("src", expected);
    });

    it.each<Brand>(["github", "google"])("%s の記号は読み上げられない", (brand) => {
        const icon = renderIcon({ brand });

        expect(icon).toHaveAttribute("alt", "");
        expect(icon).not.toHaveAccessibleName();
        expect(screen.queryAllByRole("img")).toHaveLength(0);
    });

    it("大きさを省くと文字と同じ大きさにし、数は px で読む", () => {
        expect(getIconSize(renderIcon({ brand: "google" }))).toEqual({ width: "1em", height: "1em" });
        expect(getIconSize(renderIcon({ brand: "google", size: 24 }))).toEqual({ width: "24px", height: "24px" });
        expect(getIconSize(renderIcon({ brand: "github", size: "2rem" }))).toEqual({ width: "2rem", height: "2rem" });
    });
});
