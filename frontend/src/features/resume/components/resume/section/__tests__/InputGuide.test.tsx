import { screen } from "@testing-library/react";

import { InputGuide } from "@/features/resume";
import { renderWithProviders } from "@/test";

describe("InputGuide", () => {
    it("記入例を「（例）」に続けて表示し、複数行の記入例は「（例）」の次の行から表示すること", () => {
        const { rerender } = renderWithProviders(<InputGuide example="株式会社ABC" />);
        expect(screen.getByText("（例）株式会社ABC")).toBeInTheDocument();

        rerender(<InputGuide example={"・1行目\n・2行目"} />);
        expect(screen.getByText(/1行目/)).toHaveTextContent(/^（例）\n・1行目\n・2行目$/, {
            normalizeWhitespace: false,
        });
    });

    it("保存のエラーがあっても、記入例を表示したままにすること", () => {
        renderWithProviders(<InputGuide errors={["1つ目", "2つ目"]} example="山田" />);

        const error = screen.getByText(/1つ目/);
        const example = screen.getByText("（例）山田");
        expect(error).toHaveTextContent(/^・ 1つ目\n・ 2つ目$/, { normalizeWhitespace: false });
        expect(error.compareDocumentPosition(example)).toBe(Node.DOCUMENT_POSITION_FOLLOWING);
    });

    it.each([
        { value: "", text: "0 / 1000", fontWeight: "400" },
        { value: "あ\nい", text: "3 / 1000", fontWeight: "400" },
        { value: "あ".repeat(1000), text: "1000 / 1000", fontWeight: "400" },
        { value: "あ".repeat(1001), text: "1001 / 1000", fontWeight: "700" },
    ])("文字数を $text と表示し、上限を超えたときだけ太字にすること", ({ value, text, fontWeight }) => {
        renderWithProviders(<InputGuide count={{ value, max: 1000 }} />);

        expect(screen.getByText(text)).toHaveStyle({ fontWeight });
    });
});
