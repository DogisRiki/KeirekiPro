import { fireEvent, screen } from "@testing-library/react";
import { useState } from "react";

import { OtpInput } from "@/components/ui/OtpInput";
import { renderWithProviders } from "@/test";

const OtpInputWithState = ({ length }: { length?: number }) => {
    const [value, setValue] = useState("");
    return <OtpInput value={value} onChange={setValue} length={length} />;
};

const getCodeInput = () => screen.getByRole<HTMLInputElement>("textbox", { name: "verification input" });

describe("OtpInput", () => {
    it("入力欄の文字の大きさと inputMode と autoComplete", () => {
        renderWithProviders(<OtpInputWithState />);

        // iPhone の Safari は、文字の大きさが 16px より小さい入力欄に触れると画面を拡大する
        expect(getCodeInput()).toHaveStyle({ fontSize: "16px" });
        expect(getCodeInput()).toHaveAttribute("inputmode", "numeric");
        expect(getCodeInput()).toHaveAttribute("autocomplete", "one-time-code");
        expect(getCodeInput()).toHaveAttribute("spellcheck", "false");
    });

    it("文字の間を動かすキーを効かせず、選んだ位置を最後に戻す", async () => {
        const { user } = renderWithProviders(<OtpInputWithState />);
        await user.type(getCodeInput(), "123");

        // 文字の間を動かすキーは、押しても入力欄に届かない
        for (const key of ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End"]) {
            expect(fireEvent.keyDown(getCodeInput(), { key })).toBe(false);
        }

        // 押した位置などで文字の間が選ばれても、文字を足す位置を最後に戻す
        getCodeInput().setSelectionRange(1, 1);
        fireEvent.select(getCodeInput());
        expect(getCodeInput().selectionStart).toBe(3);
        expect(getCodeInput().selectionEnd).toBe(3);
    });

    it("枠を入力欄のすぐあとに同じ親の下に並べる", async () => {
        const { user } = renderWithProviders(<OtpInputWithState />);
        await user.type(getCodeInput(), "12");

        // 比べる E2E のテストは、入力欄のあとに並ぶ要素を枠として測る
        const siblings: Element[] = [];
        for (let next = getCodeInput().nextElementSibling; next; next = next.nextElementSibling) {
            siblings.push(next);
        }
        expect(siblings.map((frame) => frame.textContent)).toEqual(["1", "2", "", "", "", ""]);
    });

    it("桁数までの数字を受け付ける", async () => {
        const { user } = renderWithProviders(<OtpInputWithState length={4} />);

        await user.type(getCodeInput(), "12345");

        expect(getCodeInput()).toHaveValue("1234");
        expect(screen.queryAllByText(/^\d$/).map((frame) => frame.textContent)).toEqual(["1", "2", "3", "4"]);
    });
});
