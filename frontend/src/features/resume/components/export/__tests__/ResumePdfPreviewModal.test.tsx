import { act, fireEvent, screen } from "@testing-library/react";
import { useState } from "react";
import { vi } from "vitest";

import { ResumePdfPreviewModal } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

const baseSettings: PdfSettings = {
    layout: "standard",
    companyPageBreak: true,
    fontFamily: "NotoSansJP",
    fontSizes: { title: 16, date: 10, fullName: 10, sectionHeading: 11.5 },
    tableHeaderColor: { hex: "336699" },
};

const createHandlers = () => ({
    onSettingsChange: vi.fn<(settings: PdfSettings) => void>(),
    onRefresh: vi.fn(),
    onReset: vi.fn(),
    onExport: vi.fn(),
    onClose: vi.fn(),
});

const renderModal = ({
    settings = baseSettings,
    previewUrl = "blob:preview",
    open = true,
}: { settings?: PdfSettings; previewUrl?: string | null; open?: boolean } = {}) => {
    const handlers = createHandlers();
    const utils = renderWithProviders(
        <ResumePdfPreviewModal open={open} previewUrl={previewUrl} settings={settings} {...handlers} />,
    );
    return { ...handlers, ...utils };
};

const hexInput = () => screen.getByRole("textbox", { name: "カラーコード" });

const rgbInput = (key: "R" | "G" | "B") => screen.getByRole("spinbutton", { name: key });

const fontSizeInput = (label: string) => screen.getByRole("combobox", { name: label });

describe("ResumePdfPreviewModal", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("閉じているときは、何も表示しないこと", () => {
        renderModal({ open: false });

        expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    });

    it("プレビューのURLに表示の指定を付けて、PDFを表示すること", () => {
        renderModal({ previewUrl: "blob:preview-1" });

        expect(screen.getByTitle("PDFプレビュー")).toHaveAttribute(
            "src",
            "blob:preview-1#toolbar=1&navpanes=0&zoom=100",
        );
    });

    it("プレビューのURLが無いときは、PDFを表示しないこと", () => {
        renderModal({ previewUrl: null });

        expect(screen.queryByTitle("PDFプレビュー")).not.toBeInTheDocument();
    });

    it("今の設定を各欄に表示すること", () => {
        renderModal();

        expect(screen.getByRole("combobox", { name: "フォント" })).toHaveTextContent("ゴシック系（Noto Sans JP）");
        expect(fontSizeInput("タイトルフォントサイズ")).toHaveValue("16");
        expect(fontSizeInput("日付フォントサイズ")).toHaveValue("10");
        expect(fontSizeInput("氏名フォントサイズ")).toHaveValue("10");
        expect(fontSizeInput("セクション見出しフォントサイズ")).toHaveValue("11.5");
        expect(hexInput()).toHaveValue("336699");
        expect(rgbInput("R")).toHaveValue(51);
        expect(rgbInput("G")).toHaveValue(102);
        expect(rgbInput("B")).toHaveValue(153);
    });

    it("明朝系のフォントが設定されているときは、明朝系を選んだ状態で表示すること", () => {
        renderModal({ settings: { ...baseSettings, fontFamily: "NotoSerifJP" } });

        expect(screen.getByRole("combobox", { name: "フォント" })).toHaveTextContent("明朝系（Noto Serif JP）");
    });

    it("表ヘッダー色がRGBだけで指定されているときは、カラーコードに直して表示すること", () => {
        renderModal({ settings: { ...baseSettings, tableHeaderColor: { rgb: { r: 255, g: 0, b: 16 } } } });

        expect(hexInput()).toHaveValue("ff0010");
        expect(rgbInput("R")).toHaveValue(255);
    });

    it("表ヘッダー色の指定が無いときは、薄い灰色(d9d9d9)を表示すること", () => {
        renderModal({ settings: { ...baseSettings, tableHeaderColor: {} } });

        expect(hexInput()).toHaveValue("d9d9d9");
        expect(rgbInput("R")).toHaveValue(217);
        expect(rgbInput("G")).toHaveValue(217);
        expect(rgbInput("B")).toHaveValue(217);
    });

    it("レイアウトと改ページの設定を表示し、選ぶとほかの設定を残したままその項目だけを変えること", async () => {
        const { user, onSettingsChange } = renderModal();
        const layout = screen.getByRole("combobox", { name: "レイアウト" });
        const pageBreak = screen.getByRole("checkbox", { name: "会社ごとに改ページする" });
        expect(layout).toHaveTextContent("標準（表形式）");
        expect(pageBreak).toBeChecked();
        expect(screen.getByText("設定は職務経歴書ごとに自動で保存されます。")).toBeInTheDocument();

        await user.click(pageBreak);
        expect(onSettingsChange).toHaveBeenLastCalledWith({ ...baseSettings, companyPageBreak: false });

        await user.click(layout);
        expect(screen.getAllByRole("option").map(({ textContent }) => textContent)).toEqual([
            "標準（表形式）",
            "シンプル（見出し形式）",
            "コンパクト（省スペース）",
        ]);
        await user.click(screen.getByRole("option", { name: "シンプル（見出し形式）" }));
        expect(onSettingsChange).toHaveBeenLastCalledWith({ ...baseSettings, layout: "simple" });
    });

    it("フォントを選ぶと、ほかの設定を残したままフォントを変えること", async () => {
        const { user, onSettingsChange } = renderModal();

        await user.click(screen.getByRole("combobox", { name: "フォント" }));
        await user.click(screen.getByRole("option", { name: "明朝系（Noto Serif JP）" }));

        expect(onSettingsChange).toHaveBeenCalledWith({ ...baseSettings, fontFamily: "NotoSerifJP" });
    });

    it("フォントサイズを候補から選ぶと、ほかの設定を残したままその項目だけを変えること", async () => {
        const { user, onSettingsChange } = renderModal();

        await user.click(fontSizeInput("日付フォントサイズ"));
        await user.click(screen.getByRole("option", { name: "12" }));

        expect(onSettingsChange).toHaveBeenLastCalledWith({
            ...baseSettings,
            fontSizes: { ...baseSettings.fontSizes, date: 12 },
        });
    });

    it("フォントサイズを入力してEnterを押すと、数値にして反映すること", async () => {
        const { user, onSettingsChange } = renderModal();

        await user.clear(fontSizeInput("タイトルフォントサイズ"));
        await user.type(fontSizeInput("タイトルフォントサイズ"), "13.5{Enter}");

        expect(onSettingsChange).toHaveBeenCalledWith({
            ...baseSettings,
            fontSizes: { ...baseSettings.fontSizes, title: 13.5 },
        });
        expect(onSettingsChange.mock.calls.every(([settings]) => settings.fontSizes.title === 13.5)).toBe(true);
    });

    it("フォントサイズを入力して欄を離れると、数値にして反映すること", async () => {
        const { user, onSettingsChange } = renderModal();

        await user.clear(fontSizeInput("氏名フォントサイズ"));
        await user.type(fontSizeInput("氏名フォントサイズ"), "9");
        fireEvent.blur(fontSizeInput("氏名フォントサイズ"));

        expect(onSettingsChange).toHaveBeenLastCalledWith({
            ...baseSettings,
            fontSizes: { ...baseSettings.fontSizes, fullName: 9 },
        });
    });

    it("フォントサイズの入力が空のときは、設定を変えないこと", async () => {
        const { user, onSettingsChange } = renderModal();

        await user.clear(fontSizeInput("タイトルフォントサイズ"));
        fireEvent.blur(fontSizeInput("タイトルフォントサイズ"));

        expect(onSettingsChange).not.toHaveBeenCalled();
    });

    it("フォントサイズの入力が数値でないときは、設定を変えないこと", async () => {
        const { user, onSettingsChange } = renderModal();

        await user.clear(fontSizeInput("タイトルフォントサイズ"));
        await user.type(fontSizeInput("タイトルフォントサイズ"), "abc{Enter}");
        fireEvent.blur(fontSizeInput("タイトルフォントサイズ"));

        expect(onSettingsChange).not.toHaveBeenCalled();
    });

    it("Enter以外のキーでは、フォントサイズを反映しないこと", async () => {
        const { user, onSettingsChange } = renderModal();

        await user.clear(fontSizeInput("タイトルフォントサイズ"));
        await user.type(fontSizeInput("タイトルフォントサイズ"), "20");

        expect(onSettingsChange).not.toHaveBeenCalled();
    });

    it("カラーコードは、記号と16進数以外の文字を除き、小文字にして反映すること", () => {
        const { onSettingsChange } = renderModal();

        fireEvent.change(hexInput(), { target: { value: "#AbC-1z23" } });

        expect(onSettingsChange).toHaveBeenCalledWith({ ...baseSettings, tableHeaderColor: { hex: "abc123" } });
    });

    it("カラーコードは、7文字目以降を捨てて反映すること", () => {
        const { onSettingsChange } = renderModal();

        fireEvent.change(hexInput(), { target: { value: "1234567" } });

        expect(onSettingsChange).toHaveBeenCalledWith({ ...baseSettings, tableHeaderColor: { hex: "123456" } });
    });

    it("カラーコードが6桁そろうまでは、入力中の値を表示するだけで反映しないこと", () => {
        const { onSettingsChange } = renderModal();

        fireEvent.change(hexInput(), { target: { value: "12a" } });

        expect(onSettingsChange).not.toHaveBeenCalled();
        expect(hexInput()).toHaveValue("12a");
        expect(rgbInput("R")).toHaveValue(51);
    });

    it("入力中のカラーコードがあっても、設定の色が変わったら新しい色を表示すること", () => {
        const Harness = () => {
            const [settings, setSettings] = useState(baseSettings);
            return (
                <ResumePdfPreviewModal
                    {...createHandlers()}
                    open
                    previewUrl={null}
                    settings={settings}
                    onSettingsChange={setSettings}
                />
            );
        };
        renderWithProviders(<Harness />);
        fireEvent.change(hexInput(), { target: { value: "12a" } });
        expect(hexInput()).toHaveValue("12a");

        fireEvent.change(rgbInput("G"), { target: { value: "255" } });

        expect(hexInput()).toHaveValue("33ff99");
    });

    it("RGBを変えると、ほかの色の値を残したカラーコードにして反映すること", () => {
        const { onSettingsChange } = renderModal();

        fireEvent.change(rgbInput("G"), { target: { value: "255" } });

        expect(onSettingsChange).toHaveBeenCalledWith({ ...baseSettings, tableHeaderColor: { hex: "33ff99" } });
    });

    it.each(["0", "255"])("RGBが範囲の端(%s)のときも反映すること", (value) => {
        const { onSettingsChange } = renderModal();

        fireEvent.change(rgbInput("R"), { target: { value } });

        expect(onSettingsChange).toHaveBeenCalledTimes(1);
    });

    it.each(["-1", "256", "1.5"])("RGBが0〜255の整数でない(%s)ときは、設定を変えないこと", (value) => {
        const { onSettingsChange } = renderModal();

        fireEvent.change(rgbInput("B"), { target: { value } });

        expect(onSettingsChange).not.toHaveBeenCalled();
    });

    it("カラーピッカーで色を変えると、カラーコードにして反映すること", () => {
        const { onSettingsChange } = renderModal({
            settings: { ...baseSettings, tableHeaderColor: { hex: "ff0000" } },
        });

        fireEvent.keyDown(screen.getByRole("slider", { name: "Hue" }), { key: "ArrowRight", keyCode: 39 });

        expect(onSettingsChange).toHaveBeenCalledTimes(1);
        const [settings] = onSettingsChange.mock.calls[0];
        expect(settings.fontSizes).toEqual(baseSettings.fontSizes);
        expect(settings.tableHeaderColor.hex).toMatch(/^[0-9a-f]{6}$/);
        expect(settings.tableHeaderColor.hex).not.toBe("ff0000");
    });

    describe("色を選ぶ欄", () => {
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
            const { user, onSettingsChange } = renderModal({
                settings: { ...baseSettings, tableHeaderColor: { hex: "ff0000" } },
            });

            // 左から 25%、上から 25% の位置は、濃さ 25%、明るさ 75% にあたる
            await user.pointer({ keys: "[MouseLeft]", target: square(), coords: at(50, 25) });

            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 25%, Brightness 75%");
            expect(onSettingsChange.mock.calls.map(hexOf)).toEqual(["bf8f8f"]);

            // 左から 50% の位置は 180 にあたる
            await user.pointer({ keys: "[MouseLeft]", target: hueBar(), coords: at(100) });

            expect(hueBar()).toHaveValue(180);
            expect(onSettingsChange.mock.calls.map(hexOf)).toEqual(["bf8f8f", "8fbfbf"]);
        });

        it("スライダーをなぞると値が追う", async () => {
            layOutPicker();
            const { user, onSettingsChange } = renderModal({
                settings: { ...baseSettings, tableHeaderColor: { hex: "ff0000" } },
            });
            const outside = screen.getByText("表ヘッダー色");

            await user.pointer([
                { keys: "[MouseLeft>]", target: hueBar(), coords: at(20) },
                { target: hueBar(), coords: at(100) },
            ]);

            expect(hueBar()).toHaveValue(180);
            expect(onSettingsChange.mock.calls.map(hexOf)).toEqual(["ff9900", "00ffff"]);

            // 押したまま欄の外へ出ても追い、右の端で止める
            await user.pointer({ target: outside, coords: at(400) });

            expect(hueBar()).toHaveValue(360);

            // 左の端の 0 は、色が右の端の 360 と同じなので知らせない
            await user.pointer({ target: outside, coords: at(-100) });

            expect(hueBar()).toHaveValue(0);
            expect(onSettingsChange.mock.calls.map(hexOf)).toEqual(["ff9900", "00ffff", "ff0000"]);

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
            expect(onSettingsChange).toHaveBeenLastCalledWith({ ...baseSettings, tableHeaderColor: { hex: "000000" } });
        });

        it("指でなぞっても値が追い、指を離したあとのマウスの出来事では動かない", async () => {
            layOutPicker();
            const { user, onSettingsChange } = renderModal({
                settings: { ...baseSettings, tableHeaderColor: { hex: "ff0000" } },
            });
            const outside = screen.getByText("表ヘッダー色");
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
            expect(onSettingsChange.mock.calls.map(hexOf)).toEqual(["ff9900", "ff0000"]);
        });

        it("主のボタンのほかを受け付けない", async () => {
            layOutPicker();
            const { user, onSettingsChange } = renderModal();

            for (const target of [square(), hueBar()]) {
                await user.pointer({ keys: "[MouseRight]", target, coords: at(150, 80) });
                await user.pointer({ keys: "[MouseMiddle]", target, coords: at(150, 80) });
                // ボタンを押さずに動かしても、値は動かない
                await user.pointer({ target, coords: at(30, 10) });
            }

            expect(onSettingsChange).not.toHaveBeenCalled();
            expect(hueBar()).toHaveValue(210);
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 67%, Brightness 60%");
        });

        it("矢印のキーでスライダーと四角が決めた幅で動く", async () => {
            const { user, onSettingsChange } = renderModal();
            // 今の色 336699 は、色合い 210、濃さ 約 66.7%、明るさ 60% にあたる

            act(() => fontSizeInput("セクション見出しフォントサイズ").focus());
            await user.tab();
            expect(square()).toHaveFocus();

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
            const callsBefore = onSettingsChange.mock.calls.length;
            expect(pressKeys(hueBar(), "ArrowUp", "ArrowDown")).toEqual([false, false]);

            const otherKeys = ["Home", "End", "PageUp", "PageDown", "Enter", "a"] as const;
            expect(pressKeys(hueBar(), ...otherKeys)).toEqual(otherKeys.map(() => true));
            await user.tab({ shift: true });
            expect(square()).toHaveFocus();
            expect(pressKeys(square(), ...otherKeys)).toEqual(otherKeys.map(() => true));

            expect(hueBar()).toHaveValue(192);
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 67%, Brightness 55%");
            expect(onSettingsChange).toHaveBeenCalledTimes(callsBefore);
        });

        it("スライダーと四角の読み上げの名前と値", () => {
            renderModal();

            expect(hueBar()).toHaveValue(210);
            expect(hueBar()).toHaveAttribute("aria-valuemin", "0");
            expect(hueBar()).toHaveAttribute("aria-valuemax", "360");
            expect(square()).toHaveAttribute("aria-valuetext", "Saturation 67%, Brightness 60%");
        });

        it("値は小文字の #rrggbb で変わったときだけ知らせる", () => {
            const onSettingsChange = vi.fn<(settings: PdfSettings) => void>();
            const Harness = () => {
                const [settings, setSettings] = useState<PdfSettings>({
                    ...baseSettings,
                    tableHeaderColor: { hex: "808080" },
                });
                return (
                    <ResumePdfPreviewModal
                        {...createHandlers()}
                        open
                        previewUrl={null}
                        settings={settings}
                        onSettingsChange={(next) => {
                            onSettingsChange(next);
                            setSettings(next);
                        }}
                    />
                );
            };
            renderWithProviders(<Harness />);

            // 灰色は色合いを変えても色が変わらないので知らせない。濃さ 0% で左へ動かしても値は変わらない
            act(() => hueBar().focus());
            pressKeys(hueBar(), "ArrowRight");
            act(() => square().focus());
            pressKeys(square(), "ArrowLeft");

            expect(hueBar()).toHaveValue(18);
            expect(onSettingsChange).not.toHaveBeenCalled();

            pressKeys(square(), "ArrowRight");

            expect(onSettingsChange).toHaveBeenCalledTimes(1);
            expect(hexOf(onSettingsChange.mock.calls[0])).toBe("807c7a");

            // カラーコードの欄から色を変えたときは、色を選ぶ欄は新しい色を表すが、知らせ直さない
            fireEvent.change(hexInput(), { target: { value: "123456" } });

            expect(onSettingsChange).toHaveBeenCalledTimes(2);
            expect(hueBar()).toHaveValue(210);
        });
    });

    it.each([
        ["プレビュー更新", "onRefresh"],
        ["設定値リセット", "onReset"],
        ["エクスポート", "onExport"],
        ["とじる", "onClose"],
        ["PDFプレビューを閉じる", "onClose"],
    ] as const)("%s を押すと、%s を呼ぶこと", async (name, handler) => {
        const view = renderModal();

        await view.user.click(screen.getByRole("button", { name }));

        expect(view[handler]).toHaveBeenCalledTimes(1);
        expect(view.onSettingsChange).not.toHaveBeenCalled();
    });
});
