import { screen } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { paths } from "@/config/paths";
import { UserRegisterContainer } from "@/features/auth";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";

/** 新規登録の画面を出し、メールアドレスを入れて規約とプライバシーポリシーに同意する */
const renderAndAgree = async () => {
    const rendered = renderWithProviders(
        <Routes>
            <Route path={paths.register} element={<UserRegisterContainer />} />
            <Route path={paths.login} element={<div>login destination</div>} />
        </Routes>,
        { route: paths.register },
    );
    const { user } = rendered;
    await user.type(screen.getByRole("textbox", { name: /メールアドレス/ }), "new-user@example.com");
    await user.click(screen.getByRole("checkbox", { name: /利用規約/ }));
    await user.click(screen.getByRole("checkbox", { name: /プライバシーポリシー/ }));
    return rendered;
};

describe("UserRegisterContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.mocked(publicFetch).mockResolvedValue(createApiResponse(undefined, 202));
    });

    it("チェックを外すと adminMailOptIn に偽を送る", async () => {
        const { user } = await renderAndAgree();

        await user.click(screen.getByRole("checkbox", { name: "運営からのお知らせメールを受け取る" }));
        await user.click(screen.getByRole("button", { name: "登録" }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/register",
            method: "POST",
            body: { email: "new-user@example.com", adminMailOptIn: false },
            accept: DEFAULT_ACCEPT,
        });
    });

    it("チェックを入れたままなら adminMailOptIn に真を送る", async () => {
        const { user } = await renderAndAgree();

        await user.click(screen.getByRole("button", { name: "登録" }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/register",
            method: "POST",
            body: { email: "new-user@example.com", adminMailOptIn: true },
            accept: DEFAULT_ACCEPT,
        });
    });
});
