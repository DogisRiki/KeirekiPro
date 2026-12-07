import { screen } from "@testing-library/react";
import { vi } from "vitest";

import { ErrorBoundary } from "@/components/errors/ErrorBoundary";
import { renderWithProviders } from "@/test";

const Broken = (): never => {
    throw new Error("描画に失敗");
};

describe("ErrorBoundary", () => {
    it("エラーを受け止めて alert の画面と Refresh のボタンを出す", () => {
        const consoleError = vi.spyOn(console, "error").mockImplementation(() => {});

        renderWithProviders(
            <ErrorBoundary>
                <Broken />
            </ErrorBoundary>,
        );

        expect(screen.getByRole("alert")).toHaveTextContent("Ooops, something went wrong :(");
        expect(screen.getByRole("button", { name: "Refresh" })).toBeInTheDocument();
        // どの部品で起きたかをコンソールに残す
        expect(consoleError).toHaveBeenCalledWith(
            expect.objectContaining({ message: "描画に失敗" }),
            expect.stringContaining("Broken"),
        );
    });

    it("エラーが無ければ中身を出す", () => {
        renderWithProviders(
            <ErrorBoundary>
                <div>中身</div>
            </ErrorBoundary>,
        );

        expect(screen.getByText("中身")).toBeInTheDocument();
        expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    });
});
