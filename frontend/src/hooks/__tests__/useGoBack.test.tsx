import { screen } from "@testing-library/react";
import { Link, Route, Routes } from "react-router";

import { BackButton } from "@/components/ui";
import { renderWithProviders } from "@/test";

/** 戻るのボタンを置いた画面と、その前の画面と、戻り先の画面 */
const renderPages = (route: string) =>
    renderWithProviders(
        <Routes>
            <Route path="/fallback" element={<div>戻り先の画面</div>} />
            <Route path="/first" element={<Link to="/previous">前の画面へ</Link>} />
            <Route
                path="/previous"
                element={
                    <>
                        <Link to="/current">次の画面へ</Link>
                        <Link to="/current" state={{ backSteps: 2 }}>
                            2つ戻る次の画面へ
                        </Link>
                    </>
                }
            />
            <Route
                path="/current"
                element={
                    <>
                        <div>戻るのある画面</div>
                        <BackButton fallbackPath="/fallback" />
                    </>
                }
            />
        </Routes>,
        { route },
    );

describe("BackButton と useGoBack", () => {
    it("アプリの中で移ってきた画面では、1つ前の画面に戻る", async () => {
        const { user } = renderPages("/previous");
        await user.click(screen.getByRole("link", { name: "次の画面へ" }));
        expect(screen.getByText("戻るのある画面")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "戻る" }));

        expect(screen.getByRole("link", { name: "次の画面へ" })).toBeInTheDocument();
        expect(screen.queryByText("戻り先の画面")).not.toBeInTheDocument();
    });

    it("location.state の backSteps があると、その数だけ履歴を戻る", async () => {
        const { user } = renderPages("/first");
        await user.click(screen.getByRole("link", { name: "前の画面へ" }));
        await user.click(screen.getByRole("link", { name: "2つ戻る次の画面へ" }));
        expect(screen.getByText("戻るのある画面")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "戻る" }));

        expect(screen.getByRole("link", { name: "前の画面へ" })).toBeInTheDocument();
    });

    it("URL を直接開いた画面では、戻り先の画面に移る", async () => {
        const { user } = renderPages("/current");

        await user.click(screen.getByRole("button", { name: "戻る" }));

        expect(screen.getByText("戻り先の画面")).toBeInTheDocument();
    });
});
