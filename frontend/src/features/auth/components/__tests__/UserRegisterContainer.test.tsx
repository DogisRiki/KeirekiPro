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
import {
    createApiResponse,
    installPasskeyMock,
    readRequest,
    removePasskeyMock,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";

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
        installPasskeyMock();
    });

    afterEach(removePasskeyMock);

    it("パスキーを使えない端末では、メールアドレスの欄を出さず、同意のあとに Google と GitHub で登録できる", async () => {
        removePasskeyMock();

        const { user } = renderWithProviders(<UserRegisterContainer />, { route: paths.register });

        expect(screen.getByRole("alert")).toHaveTextContent(
            "お使いの端末またはブラウザは、パスキーに対応していません。GoogleまたはGitHubのアカウントで登録してください。",
        );
        expect(screen.queryByRole("textbox")).not.toBeInTheDocument();
        expect(screen.getByRole("button", { name: "Googleで登録" })).toBeDisabled();

        await user.click(screen.getByRole("checkbox", { name: /利用規約/ }));
        expect(screen.getByRole("button", { name: "Githubで登録" })).toBeDisabled();
        await user.click(screen.getByRole("checkbox", { name: /プライバシーポリシー/ }));

        expect(screen.getByRole("button", { name: "Googleで登録" })).toBeEnabled();
        expect(screen.getByRole("button", { name: "Githubで登録" })).toBeEnabled();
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
