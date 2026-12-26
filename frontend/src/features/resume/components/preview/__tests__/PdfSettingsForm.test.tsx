import { act, fireEvent, screen } from "@testing-library/react";
import { useState } from "react";
import { vi } from "vitest";

import { PdfSettingsForm } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

const baseSettings: PdfSettings = {
    layout: "standard",
    companyPageBreak: true,
    fontFamily: "NotoSansJP",
    fontSizes: { title: 16, date: 10, fullName: 10, sectionHeading: 11.5 },
    tableHeaderColor: { hex: "336699" },
};

const renderForm = (settings: PdfSettings = baseSettings) => {
    const onChange = vi.fn<(settings: PdfSettings) => void>();
    const utils = renderWithProviders(<PdfSettingsForm settings={settings} onChange={onChange} />);
    return { onChange, ...utils };
};

const openColor = () => fireEvent.click(screen.getByRole("button", { name: "表ヘッダー色を選択" }));

const hexInput = () => screen.getByRole("textbox", { name: "カラーコード" });

const rgbInput = (key: "R" | "G" | "B") => screen.getByRole("spinbutton", { name: key });

const fontSizeInput = (label: string) => screen.getByRole("combobox", { name: label });

describe("PdfSettingsForm", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("今の設定を各欄に表示すること", () => {
        renderForm();
        openColor();

        expect(screen.getByText("標準（表形式）")).toBeInTheDocument();
        expect(screen.getByText("ゴシック系（Noto Sans JP）")).toBeInTheDocument();
        expect(screen.getByLabelText("タイトルの文字サイズ")).toHaveValue("16");
        expect(screen.getByLabelText("日付の文字サイズ")).toHaveValue("10");
        expect(screen.getByLabelText("氏名の文字サイズ")).toHaveValue("10");
        expect(screen.getByLabelText("見出しの文字サイズ")).toHaveValue("11.5");
        expect(screen.getByLabelText("会社ごとに改ページする")).toBeChecked();
        expect(screen.getByLabelText("表ヘッダー色", { selector: "input" })).toHaveValue("#336699");
        expect(hexInput()).toHaveValue("336699");
        expect(rgbInput("R")).toHaveValue(51);
        expect(rgbInput("G")).toHaveValue(102);
        expect(rgbInput("B")).toHaveValue(153);
    });

    it.each([
        {
            name: "RGB だけで指定された色は、カラーコードに変換して",
            color: { rgb: { r: 255, g: 0, b: 16 } },
            hex: "ff0010",
        },
        { name: "色の指定が無いときは、薄い灰色を", color: {}, hex: "d9d9d9" },
    ])("$name 表示すること", ({ color, hex }) => {
        renderForm({ ...baseSettings, tableHeaderColor: color });
        openColor();

        expect(hexInput()).toHaveValue(hex);
        expect(rgbInput("R")).toHaveValue(Number.parseInt(hex.slice(0, 2), 16));
    });

    it("レイアウトは3種類から選べ、選ぶと、ほかの設定を残すこと", async () => {
        const { user, onChange } = renderForm();

        await user.click(screen.getByRole("combobox", { name: "レイアウト" }));
        expect(screen.getAllByRole("option").map(({ textContent }) => textContent)).toEqual([
            "標準（表形式）",
            "シンプル（見出し形式）",
            "コンパクト（省スペース）",
        ]);
        await user.click(screen.getByRole("option", { name: "コンパクト（省スペース）" }));

        expect(onChange).toHaveBeenLastCalledWith({ ...baseSettings, layout: "compact" });
    });

    it("文字サイズは、候補から選ぶと反映すること", async () => {
        const { user, onChange } = renderForm();

        await user.click(fontSizeInput("日付の文字サイズ"));
        await user.click(screen.getByRole("option", { name: "12" }));

        expect(onChange).toHaveBeenLastCalledWith({
            ...baseSettings,
            fontSizes: { ...baseSettings.fontSizes, date: 12 },
        });
    });

    it("文字サイズは、入力の途中では反映せず、Enter を押すと反映すること", async () => {
        const { user, onChange } = renderForm();
        await user.clear(fontSizeInput("タイトルの文字サイズ"));
        await user.type(fontSizeInput("タイトルの文字サイズ"), "13.5");
        expect(onChange).not.toHaveBeenCalled();

        await user.keyboard("{Enter}");

        expect(onChange).toHaveBeenLastCalledWith({
            ...baseSettings,
            fontSizes: { ...baseSettings.fontSizes, title: 13.5 },
        });
    });

    it("文字サイズを空にして離れたときは、設定を変えないこと", async () => {
        const { user, onChange } = renderForm();

        await user.clear(fontSizeInput("タイトルの文字サイズ"));
        await user.tab();

        expect(onChange).not.toHaveBeenCalled();
    });

    it.each([
        { value: "#AbC-1z23", hex: "abc123" },
        { value: "1234567", hex: "123456" },
    ])("カラーコードの $value は、使えない文字と7文字目以降を除いて $hex にすること", ({ value, hex }) => {
        const { onChange } = renderForm();
        openColor();

        fireEvent.change(hexInput(), { target: { value } });

        expect(onChange).toHaveBeenCalledWith({ ...baseSettings, tableHeaderColor: { hex } });
    });

    it("入力中のカラーコードがあっても、設定の色が変わったら新しい色を表示すること", () => {
        const Harness = () => {
            const [settings, setSettings] = useState(baseSettings);
            return <PdfSettingsForm settings={settings} onChange={setSettings} />;
        };
        renderWithProviders(<Harness />);
        openColor();
        fireEvent.change(hexInput(), { target: { value: "12a" } });
        expect(hexInput()).toHaveValue("12a");

        fireEvent.change(rgbInput("G"), { target: { value: "255" } });

        expect(hexInput()).toHaveValue("33ff99");
    });

    it.each([
        { value: "0", hex: "006699" },
        { value: "255", hex: "ff6699" },
    ])("RGB は、範囲の端の $value も反映すること", ({ value, hex }) => {
        const { onChange } = renderForm();
        openColor();

        fireEvent.change(rgbInput("R"), { target: { value } });

        expect(onChange.mock.calls).toEqual([[{ ...baseSettings, tableHeaderColor: { hex } }]]);
    });

    it.each(["-1", "256", "1.5"])("RGB が0〜255の整数でない(%s)ときは、設定を変えないこと", (value) => {
        const { onChange } = renderForm();
        openColor();

        fireEvent.change(rgbInput("B"), { target: { value } });

        expect(onChange).not.toHaveBeenCalled();
    });

    describe("色を選ぶ欄", () => {
        const renderColorForm = (settings?: PdfSettings) => {
            const utils = renderForm(settings);
            openColor();
            return utils;
        };

        const square = () => screen.getByRole("slider", { name: "Color" });
        const hueBar = () => screen.getByRole("slider", { name: "Hue" });
        const hexOf = (call: [PdfSettings]) => call[0].tableHeaderColor.hex;

        /**
         * 四角とスライダーを、画面の左上から幅 200、高さ 100 の位置に置く。happy-dom はコンポーネントの大きさを測らないため、測った値を決める
         */
        const layOutPicker = () =>
            vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockReturnValue(new DOMRect(0, 0, 200, 100));

        /** 画面の上の位置。画面は動かしていないので、ページの上の位置と同じにする */
        const at = (x: number, y = 50) => ({ clientX: x, clientY: y, pageX: x, pageY: y });

        /** ブラウザがキーに付ける番号。キーを名前で見分ける部品にも番号で見分ける部品にも同じ押し方になるよう、名前と番号の両方を渡す */
        const keyCodes = {
            ArrowLeft: 37,
            ArrowUp: 38,
            ArrowRight: 39,
            ArrowDown: 40,
            Home: 36,
            End: 35,
            PageUp: 33,
            PageDown: 34,
            Enter: 13,
            a: 65,
        } as const;

        /**
         * 欄で、キーを順に押して離す。user-event は矢印のキーに番号を付けないので、ブラウザと同じ番号を付けて送る。
         * キーごとに、ブラウザがそのキーで普段する動き(画面を動かすことなど)を、欄が取り消さなかったかを返す
         */
        const pressKeys = (target: HTMLElement, ...keys: (keyof typeof keyCodes)[]) =>
            keys.map((key) => {
                const init = { key, code: key === "a" ? "KeyA" : key, keyCode: keyCodes[key] };
                const notCanceled = fireEvent.keyDown(target, init);
                fireEvent.keyUp(target, init);
                return notCanceled;
            });

        it("四角を押した位置に値が移る", async () => {
            layOutPicker();
            const { user, onChange } = renderColorForm({ ...baseSettings, tableHeaderColor: { hex: "ff0000" } });

            // 左から 25%、上から 25% の位置は、濃さ 25%、明るさ 75% にあたる
            await user.pointer({ keys: "[MouseLeft]", target: square(), coords: at(50, 25) });

            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 25%, Brightness 75%");
            expect(onChange.mock.calls.map(hexOf)).toEqual(["bf8f8f"]);

            // 左から 50% の位置は 180 にあたる
            await user.pointer({ keys: "[MouseLeft]", target: hueBar(), coords: at(100) });

            expect(hueBar()).toHaveValue(180);
            expect(onChange.mock.calls.map(hexOf)).toEqual(["bf8f8f", "8fbfbf"]);
        });

        it("スライダーをなぞると値が追う", async () => {
            layOutPicker();
            const { user, onChange } = renderColorForm({ ...baseSettings, tableHeaderColor: { hex: "ff0000" } });
            const outside = document.body;

            await user.pointer([
                { keys: "[MouseLeft>]", target: hueBar(), coords: at(20) },
                { target: hueBar(), coords: at(100) },
            ]);

            expect(hueBar()).toHaveValue(180);
            expect(onChange.mock.calls.map(hexOf)).toEqual(["ff9900", "00ffff"]);

            // 押したまま欄の外へ出ても追い、右の端で止める
            await user.pointer({ target: outside, coords: at(400) });

            expect(hueBar()).toHaveValue(360);

            // 左の端の 0 は、色が右の端の 360 と同じなので知らせない
            await user.pointer({ target: outside, coords: at(-100) });

            expect(hueBar()).toHaveValue(0);
            expect(onChange.mock.calls.map(hexOf)).toEqual(["ff9900", "00ffff", "ff0000"]);

            // 離したあとは、動かしても追わない
            await user.pointer([{ keys: "[/MouseLeft]" }, { target: hueBar(), coords: at(100) }]);

            expect(hueBar()).toHaveValue(0);

            // 四角も、押したまま欄の外へ出ると、右下の端で止める
            await user.pointer([
                { keys: "[MouseLeft>]", target: square(), coords: at(100, 50) },
                { target: outside, coords: at(500, 300) },
                { keys: "[/MouseLeft]" },
            ]);

            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 100%, Brightness 0%");
            expect(onChange).toHaveBeenLastCalledWith({ ...baseSettings, tableHeaderColor: { hex: "000000" } });
        });

        it("指でなぞっても値が追い、指を離したあとのマウスの出来事では動かない", async () => {
            layOutPicker();
            const { user, onChange } = renderColorForm({ ...baseSettings, tableHeaderColor: { hex: "ff0000" } });
            const outside = document.body;
            const touchPoint = (target: HTMLElement, x: number) => [{ identifier: 0, target, ...at(x) }];

            // ブラウザは、指の操作で、指のポインターの出来事と、指の出来事の両方を送る
            await user.pointer({ keys: "[TouchA>]", target: hueBar(), coords: at(20) });
            fireEvent.touchStart(hueBar(), {
                touches: touchPoint(hueBar(), 20),
                changedTouches: touchPoint(hueBar(), 20),
            });

            expect(hueBar()).toHaveValue(36);

            // 触れたまま欄の外へ出ても追い、右の端で止める
            await user.pointer({ pointerName: "TouchA", target: outside, coords: at(400) });
            fireEvent.touchMove(outside, {
                touches: touchPoint(outside, 400),
                changedTouches: touchPoint(outside, 400),
            });

            expect(hueBar()).toHaveValue(360);

            await user.pointer({ keys: "[/TouchA]", target: outside, coords: at(400) });
            fireEvent.touchEnd(outside, { touches: [], changedTouches: touchPoint(outside, 400) });

            // ブラウザは、指を離したすぐあとに、古いページのためのマウスの出来事も送る。その出来事では値を動かさない
            fireEvent.mouseDown(hueBar(), { button: 0, buttons: 1, ...at(100) });
            fireEvent.mouseUp(hueBar(), { button: 0, buttons: 0, ...at(100) });

            expect(hueBar()).toHaveValue(360);
            expect(onChange.mock.calls.map(hexOf)).toEqual(["ff9900", "ff0000"]);
        });

        it("主のボタンのほかを受け付けない", async () => {
            layOutPicker();
            const { user, onChange } = renderColorForm();

            for (const target of [square(), hueBar()]) {
                await user.pointer({ keys: "[MouseRight]", target, coords: at(150, 80) });
                await user.pointer({ keys: "[MouseMiddle]", target, coords: at(150, 80) });
                // ボタンを押さずに動かしても、値は動かない
                await user.pointer({ target, coords: at(30, 10) });
            }

            expect(onChange).not.toHaveBeenCalled();
            expect(hueBar()).toHaveValue(210);
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 67%, Brightness 60%");
        });

        it("矢印のキーでスライダーと四角が決めた幅で動く", async () => {
            const { user, onChange } = renderColorForm();
            // 今の色 336699 は、色合い 210、濃さ 約 66.7%、明るさ 60% にあたる

            act(() => square().focus());

            pressKeys(square(), "ArrowRight");
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 72%, Brightness 60%");
            pressKeys(square(), "ArrowUp");
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 72%, Brightness 65%");
            pressKeys(square(), "ArrowLeft", "ArrowDown", "ArrowDown");
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 67%, Brightness 55%");

            await user.tab();
            expect(hueBar()).toHaveFocus();

            pressKeys(hueBar(), "ArrowRight");
            expect(hueBar()).toHaveValue(228);
            pressKeys(hueBar(), "ArrowLeft", "ArrowLeft");
            expect(hueBar()).toHaveValue(192);

            // 矢印のキーは、画面を動かす普段の動きを取り消す
            const callsBefore = onChange.mock.calls.length;
            expect(pressKeys(hueBar(), "ArrowUp", "ArrowDown")).toEqual([false, false]);

            const otherKeys = ["Home", "End", "PageUp", "PageDown", "Enter", "a"] as const;
            expect(pressKeys(hueBar(), ...otherKeys)).toEqual(otherKeys.map(() => true));
            await user.tab({ shift: true });
            expect(square()).toHaveFocus();
            expect(pressKeys(square(), ...otherKeys)).toEqual(otherKeys.map(() => true));

            expect(hueBar()).toHaveValue(192);
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 67%, Brightness 55%");
            expect(onChange).toHaveBeenCalledTimes(callsBefore);
        });

        it("スライダーと四角の読み上げの名前と値", () => {
            renderColorForm();

            expect(hueBar()).toHaveValue(210);
            expect(hueBar()).toHaveAttribute("aria-valuemin", "0");
            expect(hueBar()).toHaveAttribute("aria-valuemax", "360");
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 67%, Brightness 60%");
        });

        it("値は小文字の #rrggbb で変わったときだけ知らせる", () => {
            const onChange = vi.fn<(settings: PdfSettings) => void>();
            const Harness = () => {
                const [settings, setSettings] = useState<PdfSettings>({
                    ...baseSettings,
                    tableHeaderColor: { hex: "808080" },
                });
                return (
                    <PdfSettingsForm
                        settings={settings}
                        onChange={(next) => {
                            onChange(next);
                            setSettings(next);
                        }}
                    />
                );
            };
            renderWithProviders(<Harness />);
            openColor();

            // 灰色は色合いを変えても色が変わらないので知らせない。濃さ 0% で左へ動かしても値は変わらない
            act(() => hueBar().focus());
            pressKeys(hueBar(), "ArrowRight");
            act(() => square().focus());
            pressKeys(square(), "ArrowLeft");

            expect(hueBar()).toHaveValue(18);
            expect(onChange).not.toHaveBeenCalled();

            pressKeys(square(), "ArrowRight");

            expect(onChange).toHaveBeenCalledTimes(1);
            expect(hexOf(onChange.mock.calls[0])).toBe("807c7a");

            // カラーコードの欄から色を変えたときは、色を選ぶ欄は新しい色を表すが、知らせ直さない
            fireEvent.change(hexInput(), { target: { value: "123456" } });

            expect(onChange).toHaveBeenCalledTimes(2);
            expect(hueBar()).toHaveValue(210);
        });
    });
});
