import { fireEvent, screen } from "@testing-library/react";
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

    it("色を選ぶ欄で変えた色を、カラーコードにして反映すること", () => {
        const { onChange } = renderForm({ ...baseSettings, tableHeaderColor: { hex: "ff0000" } });
        openColor();

        fireEvent.keyDown(screen.getByRole("slider", { name: "Hue" }), { key: "ArrowRight", keyCode: 39 });

        expect(onChange).toHaveBeenCalledTimes(1);
        const hex = onChange.mock.calls[0]![0].tableHeaderColor.hex;
        expect(hex).toMatch(/^[0-9a-f]{6}$/);
        expect(hex).not.toBe("ff0000");
    });
});
