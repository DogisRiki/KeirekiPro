import { screen } from "@testing-library/react";
import { useState } from "react";
import { vi } from "vitest";

import { TwoFactorForm } from "@/features/auth";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

// 2段階認証の番号の入力欄が、利用者に見せている動きを確かめる。
// TwoFactorForm.test.tsx と違い、番号の入力欄の部品を差し替えずに、利用者の操作と読み上げの名前で確かめる。
// 部品を自前の入力欄に入れ替えたあとも、同じテストが通ることを確かめるためである

const TwoFactorFormWithState = ({ initialCode = "" }: { initialCode?: string }) => {
    const [code, setCode] = useState(initialCode);
    return <TwoFactorForm code={code} onCodeChange={setCode} onSubmit={vi.fn()} />;
};

const getCodeInput = () => screen.getByRole("textbox", { name: "verification input" });

// 枠に出ている数字を、画面に並んだ順に返す。入力欄の値は文字として画面に出ないので、枠の数字だけが取れる
const getFrameDigits = () => screen.queryAllByText(/^\d$/).map((frame) => frame.textContent);

describe("2段階認証の番号の入力欄", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("6つの枠に1文字ずつ出す", async () => {
        const { user } = renderWithProviders(<TwoFactorFormWithState />);

        await user.type(getCodeInput(), "352861");

        expect(getFrameDigits()).toEqual(["3", "5", "2", "8", "6", "1"]);
    });

    it("数字のほかを受け付けない", async () => {
        const { user } = renderWithProviders(<TwoFactorFormWithState />);

        await user.type(getCodeInput(), "1a2 b3");

        expect(getCodeInput()).toHaveValue("123");
        expect(getFrameDigits()).toEqual(["1", "2", "3"]);
    });

    it("6桁の貼り付けを6つの枠に入れる", async () => {
        const { user } = renderWithProviders(<TwoFactorFormWithState />);

        await user.click(getCodeInput());
        await user.paste("123456");

        expect(getCodeInput()).toHaveValue("123456");
        expect(getFrameDigits()).toEqual(["1", "2", "3", "4", "5", "6"]);

        // SMS やメールの番号は間に空白を挟むことがある。空白を除いて6つの枠に入れる
        await user.clear(getCodeInput());
        await user.paste("654 321");

        expect(getCodeInput()).toHaveValue("654321");
        expect(getFrameDigits()).toEqual(["6", "5", "4", "3", "2", "1"]);
    });

    it("矢印のキーで文字の間を動かず、文字を最後に足す", async () => {
        const { user } = renderWithProviders(<TwoFactorFormWithState />);

        await user.type(getCodeInput(), "123");
        await user.keyboard("{ArrowLeft}{ArrowLeft}4");

        expect(getCodeInput()).toHaveValue("1234");
        expect(getFrameDigits()).toEqual(["1", "2", "3", "4"]);
    });

    it("7桁と数字でない文字を含む貼り付けを受け付けない", async () => {
        const { user } = renderWithProviders(<TwoFactorFormWithState />);

        await user.click(getCodeInput());
        await user.paste("1234567");

        expect(getCodeInput()).toHaveValue("");

        await user.paste("12a456");

        expect(getCodeInput()).toHaveValue("");
        expect(getFrameDigits()).toEqual([]);
    });

    it("数字のキーボードと番号の候補の属性を持つ", () => {
        renderWithProviders(<TwoFactorFormWithState />);

        expect(getCodeInput()).toHaveAttribute("inputmode", "numeric");
        expect(getCodeInput()).toHaveAttribute("autocomplete", "one-time-code");
    });

    it("入力欄の文字は iPhone で拡大しない大きさである", () => {
        renderWithProviders(<TwoFactorFormWithState />);

        // iPhone の Safari は、文字の大きさが 16px より小さい入力欄に触れると画面を拡大する
        expect(Number.parseFloat(getComputedStyle(getCodeInput()).fontSize)).toBeGreaterThanOrEqual(16);
    });

    it("6桁がそろうまで認証のボタンを押せない", async () => {
        const { user } = renderWithProviders(<TwoFactorFormWithState />);
        const submitButton = screen.getByRole("button", { name: "認証" });

        expect(submitButton).toBeDisabled();

        await user.type(getCodeInput(), "12345");

        expect(submitButton).toBeDisabled();

        await user.type(getCodeInput(), "6");

        expect(submitButton).toBeEnabled();
    });

    it("どの枠を押しても入力欄に移る", async () => {
        const { user } = renderWithProviders(<TwoFactorFormWithState initialCode="123456" />);

        for (const digit of ["1", "2", "3", "4", "5", "6"]) {
            await user.click(screen.getByText(digit));

            expect(getCodeInput()).toHaveFocus();

            // 次の枠を押す前に、入力欄から認証のボタンへ移っておく
            await user.tab();

            expect(getCodeInput()).not.toHaveFocus();
        }
    });

    it("読み上げの名前は verification input である", () => {
        renderWithProviders(<TwoFactorFormWithState />);

        expect(screen.getByRole("textbox", { name: "verification input" })).toBeInTheDocument();
    });
});
