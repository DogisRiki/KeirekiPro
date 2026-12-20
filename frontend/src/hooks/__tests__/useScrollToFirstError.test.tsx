import { render } from "@testing-library/react";
import { useRef } from "react";

import { useScrollToFirstError } from "@/hooks";

/** エラーの欄を並べた入力の枠。errorFields に挙げた欄に Mui-error のクラスを付ける */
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
    });

    afterEach(() => {
        vi.restoreAllMocks();
    });

    it("いちばん上のエラーの欄が、上に固定した帯のすぐ下に来るまで画面を移す", () => {
        const { getByTestId, rerender } = render(<Form errors={{}} errorFields={[]} />);
        placeAt(getByTestId("first"), 500);
        placeAt(getByTestId("second"), 900);

        rerender(<Form errors={{ second: ["誤り"] }} errorFields={["second"]} />);

        // 欄の位置 900 + 今の位置 300 - 帯の高さと余白 80
        expect(scrollTo).toHaveBeenCalledTimes(1);
        expect(scrollTo).toHaveBeenCalledWith({ top: 1120, behavior: "smooth" });

        // エラーの欄が2つあるときは、文書の順で前のものまで移る
        rerender(<Form errors={{ first: ["誤り"], second: ["誤り"] }} errorFields={["first", "second"]} />);
        expect(scrollTo).toHaveBeenLastCalledWith({ top: 720, behavior: "smooth" });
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
