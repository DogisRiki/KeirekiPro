import { act, fireEvent, screen } from "@testing-library/react";
import { useState } from "react";
import { vi } from "vitest";

import { ColorPicker } from "@/components/ui/ColorPicker";
import { renderWithProviders } from "@/test";

const square = () => screen.getByRole("slider", { name: "Color" });
const hueBar = () => screen.getByRole("slider", { name: "Hue" });

/** つまみ。欄の中の最初の要素 */
const knobOf = (slider: HTMLElement) => slider.firstElementChild as HTMLElement;

/**
 * 四角と帯を、画面の左上から幅 200、高さ 100 の位置に置く。happy-dom は部品の大きさを測らないため、測った値を決める
 */
const layOutPicker = () =>
    vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockReturnValue(new DOMRect(0, 0, 200, 100));

/** 画面の上の位置 */
const at = (x: number, y = 50) => ({ clientX: x, clientY: y, pageX: x, pageY: y });

describe("ColorPicker", () => {
    afterEach(() => {
        vi.restoreAllMocks();
    });

    it("色を、# で始まる小文字の6桁で知らせる", () => {
        const onChange = vi.fn<(color: string) => void>();
        renderWithProviders(<ColorPicker color="#FF0000" onChange={onChange} />);

        // 矢印のキーで画面が動かないよう、キーの既定の動きを止める
        expect(fireEvent.keyDown(hueBar(), { key: "ArrowRight" })).toBe(false);

        expect(onChange).toHaveBeenCalledTimes(1);
        expect(onChange).toHaveBeenCalledWith("#ff4d00");
    });

    it("主のボタンのほかのボタンと、矢印のほかのキーは受け付けない", async () => {
        layOutPicker();
        const onChange = vi.fn<(color: string) => void>();
        const { user } = renderWithProviders(<ColorPicker color="#ff0000" onChange={onChange} />);

        await user.pointer({ keys: "[MouseRight]", target: hueBar(), coords: at(100) });
        await user.pointer({ keys: "[MouseMiddle]", target: square(), coords: at(100) });
        expect(fireEvent.keyDown(hueBar(), { key: "Home" })).toBe(true);
        fireEvent.keyDown(square(), { key: "PageUp" });

        expect(hueBar()).toHaveValue(0);
        expect(square()).toHaveAttribute("aria-valuetext", "Saturation 100%, Brightness 100%");
        expect(onChange).not.toHaveBeenCalled();
    });

    it("なぞっている間は欄の外でも追い、端で止める", async () => {
        layOutPicker();
        const onChange = vi.fn<(color: string) => void>();
        const { user } = renderWithProviders(<ColorPicker color="#ff0000" onChange={onChange} />);

        await user.pointer({ keys: "[MouseLeft>]", target: hueBar(), coords: at(20) });
        expect(hueBar()).toHaveValue(36);
        expect(hueBar()).toHaveFocus();

        // 押したまま欄の外へ出ても追い、右の端と左の端で止める
        await user.pointer({ target: document.body, coords: at(400) });
        expect(hueBar()).toHaveValue(360);
        await user.pointer({ target: document.body, coords: at(-100) });
        expect(hueBar()).toHaveValue(0);

        // 離したあとは、動かしても追わない
        await user.pointer([{ keys: "[/MouseLeft]" }, { target: hueBar(), coords: at(100) }]);
        expect(hueBar()).toHaveValue(0);

        // 四角も、押したまま欄の外へ出ると、右下の端と左上の端で止める
        await user.pointer([
            { keys: "[MouseLeft>]", target: square(), coords: at(100, 50) },
            { target: document.body, coords: at(500, 300) },
        ]);
        expect(square()).toHaveAttribute("aria-valuetext", "Saturation 100%, Brightness 0%");
        await user.pointer([{ target: document.body, coords: at(-50, -50) }, { keys: "[/MouseLeft]" }]);
        expect(square()).toHaveAttribute("aria-valuetext", "Saturation 0%, Brightness 100%");

        expect(onChange.mock.calls.map(([color]) => color)).toEqual([
            "#ff9900",
            "#ff0000",
            "#804040",
            "#000000",
            "#ffffff",
        ]);
    });

    it("欄に移ったときにつまみを大きくする", () => {
        renderWithProviders(<ColorPicker color="#336699" onChange={vi.fn()} />);

        expect(knobOf(hueBar())).toHaveStyle({ transform: "translate(-50%, -50%)" });

        act(() => hueBar().focus());

        expect(knobOf(hueBar())).toHaveStyle({ transform: "translate(-50%, -50%) scale(1.1)" });
        expect(knobOf(square())).toHaveStyle({ transform: "translate(-50%, -50%)" });

        act(() => hueBar().blur());

        expect(knobOf(hueBar())).toHaveStyle({ transform: "translate(-50%, -50%)" });
    });

    it("つまみを、選んでいる位置に置く", () => {
        renderWithProviders(<ColorPicker color="#336699" onChange={vi.fn()} />);

        // 336699 は、色合い 210、濃さ 約 66.7%、明るさ 60% にあたる。濃さは、部品と同じ式で求めて小数の端まで比べる
        expect(knobOf(hueBar())).toHaveStyle({ left: `${(210 / 360) * 100}%`, top: "50%" });
        const saturation = ((0x99 - 0x33) / 0x99) * 100;
        expect(knobOf(square())).toHaveStyle({ left: `${(saturation / 100) * 100}%`, top: "40%" });
    });

    it("知らせた色が戻ってきたときは色合いを保ち、別の色を受け取ったときは表し直す", async () => {
        layOutPicker();
        const ColorState = () => {
            const [color, setColor] = useState("#00ff00");
            return (
                <>
                    <ColorPicker color={color} onChange={setColor} />
                    <button type="button" onClick={() => setColor("#0000FF")}>
                        青にする
                    </button>
                </>
            );
        };
        const { user } = renderWithProviders(<ColorState />);
        expect(hueBar()).toHaveValue(120);

        // 黒は色合いを持たないが、知らせた黒が戻ってきても、選んでいた色合いを保つ
        await user.pointer([{ keys: "[MouseLeft>]", target: square(), coords: at(0, 100) }, { keys: "[/MouseLeft]" }]);
        expect(square()).toHaveAttribute("aria-valuetext", "Saturation 0%, Brightness 0%");
        expect(hueBar()).toHaveValue(120);

        await user.click(screen.getByRole("button", { name: "青にする" }));
        expect(hueBar()).toHaveValue(240);
        expect(square()).toHaveAttribute("aria-valuetext", "Saturation 100%, Brightness 100%");

        // 受け取った色から続けて動かす
        fireEvent.keyDown(hueBar(), { key: "ArrowRight" });
        expect(hueBar()).toHaveValue(258);
        expect(square()).toHaveAttribute("aria-valuetext", "Saturation 100%, Brightness 100%");
    });

    it("ほかの指の動きは追わず、ボタンを離したまま戻った動きで追うのをやめる", async () => {
        layOutPicker();
        const { user } = renderWithProviders(<ColorPicker color="#ff0000" onChange={vi.fn()} />);
        const moveOnWindow = (init: PointerEventInit) =>
            act(() => {
                window.dispatchEvent(new PointerEvent("pointermove", { clientY: 50, ...init }));
            });

        await user.pointer({ keys: "[MouseLeft>]", target: hueBar(), coords: at(20) });
        expect(hueBar()).toHaveValue(36);
        const pointerId = 1;

        // 押した指と別の指の動きは追わない
        moveOnWindow({ pointerId: pointerId + 1, buttons: 1, clientX: 100 });
        expect(hueBar()).toHaveValue(36);
        moveOnWindow({ pointerId, buttons: 1, clientX: 100 });
        expect(hueBar()).toHaveValue(180);

        // 窓の外で離して戻ったときは、離したことが届かなくても、ボタンが押されていないので追うのをやめる
        moveOnWindow({ pointerId, buttons: 0, clientX: 40 });
        expect(hueBar()).toHaveValue(180);
        moveOnWindow({ pointerId, buttons: 1, clientX: 40 });
        expect(hueBar()).toHaveValue(180);
    });

    it("部品を外したあとは、なぞる動きを受けない", async () => {
        layOutPicker();
        const onChange = vi.fn<(color: string) => void>();
        const { user, unmount } = renderWithProviders(<ColorPicker color="#ff0000" onChange={onChange} />);

        await user.pointer({ keys: "[MouseLeft>]", target: hueBar(), coords: at(20) });
        expect(onChange).toHaveBeenCalledTimes(1);

        unmount();
        await user.pointer({ target: document.body, coords: at(100) });

        expect(onChange).toHaveBeenCalledTimes(1);
    });
});
