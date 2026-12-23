import { act, render, screen } from "@testing-library/react";
import { vi } from "vitest";

import { Footer } from "@/components/ui";

const WINDOW_HEIGHT = 650;
const FOOTER_HEIGHT = 36;

const footer = () => screen.getByRole("contentinfo");
const isStatic = () => getComputedStyle(footer()).position === "static";

/** happy-dom は並びの高さを計算しないので、ブラウザと同じく、末尾に置いたフッターの高さを足して返す */
const setContentHeight = (contentHeight: number) => {
    vi.spyOn(document.documentElement, "scrollHeight", "get").mockImplementation(() =>
        Math.max(WINDOW_HEIGHT, contentHeight + (isStatic() ? FOOTER_HEIGHT : 0)),
    );
    vi.spyOn(footer(), "offsetHeight", "get").mockReturnValue(FOOTER_HEIGHT);
};

const resize = () => act(() => void window.dispatchEvent(new Event("resize")));

describe("Footer", () => {
    beforeEach(() => {
        vi.restoreAllMocks();
        vi.spyOn(window, "innerHeight", "get").mockReturnValue(WINDOW_HEIGHT);
        render(<Footer />);
    });

    it("中身が画面より長ければ末尾に置き、画面に収まる長さに変わったら下端の固定に戻すこと", () => {
        setContentHeight(900);
        resize();
        expect(footer()).toHaveStyle({ position: "static" });

        setContentHeight(632);
        resize();
        expect(footer()).toHaveStyle({ position: "fixed" });
    });

    it("中身が画面より長いままなら、末尾に置き続けること", () => {
        setContentHeight(660);
        resize();
        resize();

        expect(footer()).toHaveStyle({ position: "static" });
    });
});
