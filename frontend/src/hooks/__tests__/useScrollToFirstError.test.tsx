import { render } from "@testing-library/react";
import { useRef } from "react";

import { useScrollToFirstError } from "@/hooks";
import { useLocationBarStore } from "@/stores";

const Form = ({ errors, errorFields }: { errors: Record<string, string[]>; errorFields: string[] }) => {
    const ref = useRef<HTMLDivElement>(null);
    useScrollToFirstError(ref, errors);
    return (
        <div ref={ref}>
            {["first", "second"].map((field) => (
                <div
                    key={field}
                    data-testid={field}
                    className={errorFields.includes(field) ? "Mui-error" : undefined}
                />
            ))}
        </div>
    );
};

/** 欄の、見えている範囲の上の端からの位置を決める */
const placeAt = (element: HTMLElement, top: number) => {
    element.getBoundingClientRect = () => ({ top }) as DOMRect;
};

describe("useScrollToFirstError", () => {
    let scrollTo: ReturnType<typeof vi.spyOn>;

    beforeEach(() => {
        scrollTo = vi.spyOn(window, "scrollTo").mockImplementation(() => {});
        vi.spyOn(window, "scrollY", "get").mockReturnValue(300);
        useLocationBarStore.setState({ isHidden: false });
    });

    afterEach(() => {
        vi.restoreAllMocks();
    });

    it("いちばん上のエラーの入力項目が、上に固定したヘッダーのすぐ下に来るまで画面を移す", () => {
        const { getByTestId, rerender } = render(<Form errors={{}} errorFields={[]} />);
        placeAt(getByTestId("first"), 500);
        placeAt(getByTestId("second"), 900);

        rerender(<Form errors={{ second: ["誤り"] }} errorFields={["second"]} />);

        // 入力項目の位置 900 + 今の位置 300 - ヘッダーの高さと余白 80 - パンくずリストの行の高さ 40
        expect(scrollTo).toHaveBeenCalledTimes(1);
        expect(scrollTo).toHaveBeenCalledWith({ top: 1080, behavior: "smooth" });

        // エラーの欄が2つあるときは、文書の順で前のものまで移る
        rerender(<Form errors={{ first: ["誤り"], second: ["誤り"] }} errorFields={["first", "second"]} />);
        expect(scrollTo).toHaveBeenLastCalledWith({ top: 680, behavior: "smooth" });
    });

    it("いまの場所の行を隠しているときは、行の代わりに出るボタンの高さの分を空ける", () => {
        useLocationBarStore.setState({ isHidden: true });
        const { getByTestId, rerender } = render(<Form errors={{}} errorFields={[]} />);
        placeAt(getByTestId("first"), 500);

        rerender(<Form errors={{ first: ["誤り"] }} errorFields={["first"]} />);

        expect(scrollTo).toHaveBeenCalledWith({ top: 696, behavior: "smooth" });
    });

    it("画面の上の端より上へは移さない", () => {
        const { getByTestId, rerender } = render(<Form errors={{}} errorFields={[]} />);
        placeAt(getByTestId("first"), -400);

        rerender(<Form errors={{ first: ["誤り"] }} errorFields={["first"]} />);

        expect(scrollTo).toHaveBeenCalledWith({ top: 0, behavior: "smooth" });
    });

    it("エラーが無いときと、エラーの欄が枠の中に無いときは画面を移さない", () => {
        const { rerender } = render(<Form errors={{}} errorFields={["first"]} />);
        expect(scrollTo).not.toHaveBeenCalled();

        // 枠の外の欄のエラー(サーバーの誤りの文だけのときなど)
        rerender(<Form errors={{ other: ["誤り"] }} errorFields={[]} />);
        expect(scrollTo).not.toHaveBeenCalled();
    });
});
