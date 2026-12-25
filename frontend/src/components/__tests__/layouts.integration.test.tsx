import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// ログインした画面のヘッダーは読んでいないお知らせの数を取るので、リクエストを送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, screen } from "@testing-library/react";
import type { ReactNode } from "react";
import { Route, Routes, useLocation, useNavigate } from "react-router";

import { ProtectedLayout, PublicLayout } from "@/components/layouts";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const testUser: User = {
    id: "user-1",
    email: "user@example.com",
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: [],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

const NavigateButton = ({ to, children }: { to: string; children: ReactNode }) => {
    const navigate = useNavigate();
    return <button onClick={() => navigate(to)}>{children}</button>;
};

const NavigateWithErrorButton = ({ to, errorResponse }: { to: string; errorResponse: ErrorResponse }) => {
    const navigate = useNavigate();
    return <button onClick={() => navigate(to, { state: { errorResponse } })}>navigate with error</button>;
};

const LocationStateStatus = () => {
    const { state } = useLocation();
    return <div>{state ? "navigation state retained" : "navigation state consumed"}</div>;
};

describe("layouts", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation((url: string) =>
            url === "/api/notices/unread-count"
                ? Promise.resolve(createApiResponse({ count: 0 }))
                : Promise.reject(new Error(`答えを決めていない要求: ${url}`)),
        );
    });

    it("ProtectedLayoutは子画面を表示しroute change時にエラーをクリアすること", async () => {
        useUserAuthStore.getState().setLogin(testUser);
        useErrorMessageStore.setState({ message: "before route change", errors: {}, errorId: "error-1" });

        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path="/protected" element={<ProtectedLayout />}>
                    <Route index element={<NavigateButton to="/protected/next">next protected</NavigateButton>} />
                    <Route path="next" element={<div>protected next page</div>} />
                </Route>
            </Routes>,
            { route: "/protected" },
        );

        expect(screen.getByText("KeirekiPro")).toBeInTheDocument();
        await uiUser.click(screen.getByRole("button", { name: "next protected" }));

        expect(await screen.findByText("protected next page")).toBeInTheDocument();
        expect(useErrorMessageStore.getState().message).toBeNull();
    });

    it("ProtectedLayoutは遷移時に引き継がれたエラーをroute change後も表示用storeへ復元すること", async () => {
        useUserAuthStore.getState().setLogin(testUser);
        const errorResponse = { message: "引き継ぐエラー", errors: {} };

        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path="/protected" element={<ProtectedLayout />}>
                    <Route
                        index
                        element={<NavigateWithErrorButton to="/protected/next" errorResponse={errorResponse} />}
                    />
                    <Route
                        path="next"
                        element={
                            <>
                                <div>protected next page</div>
                                <LocationStateStatus />
                            </>
                        }
                    />
                </Route>
            </Routes>,
            { route: "/protected" },
        );

        await uiUser.click(screen.getByRole("button", { name: "navigate with error" }));

        expect(await screen.findByText("protected next page")).toBeInTheDocument();
        expect(useErrorMessageStore.getState().message).toBe(errorResponse.message);
        expect(await screen.findByText("navigation state consumed")).toBeInTheDocument();
    });

    it("同じ画面へエラーを渡して移り直すと、検索文字列を消したあともエラーを出し、次の画面ではクリアすること", async () => {
        const errorResponse = { message: "引き継ぐエラー", errors: {} };
        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path="/public" element={<PublicLayout />}>
                    <Route
                        index
                        element={
                            <>
                                <NavigateWithErrorButton to="/public" errorResponse={errorResponse} />
                                <NavigateButton to="/public/next">next public</NavigateButton>
                                <LocationStateStatus />
                            </>
                        }
                    />
                    <Route path="next" element={<div>public next page</div>} />
                </Route>
            </Routes>,
            { route: "/public?error=admin" },
        );

        await uiUser.click(screen.getByRole("button", { name: "navigate with error" }));
        expect(await screen.findByText("navigation state consumed")).toBeInTheDocument();
        expect(useErrorMessageStore.getState().message).toBe(errorResponse.message);

        await uiUser.click(screen.getByRole("button", { name: "next public" }));
        expect(await screen.findByText("public next page")).toBeInTheDocument();
        expect(useErrorMessageStore.getState().message).toBeNull();
    });

    it("ProtectedLayoutはログインが終わると、次の画面に移る前でも子画面と利用者の名前を外すこと", () => {
        useUserAuthStore.getState().setLogin(testUser);
        renderWithProviders(
            <Routes>
                <Route path="/protected" element={<ProtectedLayout />}>
                    <Route index element={<div>protected page</div>} />
                </Route>
            </Routes>,
            { route: "/protected" },
        );
        expect(screen.getByText("protected page")).toBeInTheDocument();

        act(() => useUserAuthStore.getState().setLogout());

        expect(screen.queryByText("protected page")).not.toBeInTheDocument();
        expect(screen.queryByText(testUser.username)).not.toBeInTheDocument();
    });

    it("ProtectedLayoutは別の利用者に替わると、子画面の入力を引き継がないこと", async () => {
        useUserAuthStore.getState().setLogin(testUser);
        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path="/protected" element={<ProtectedLayout />}>
                    <Route index element={<input aria-label="入力" />} />
                </Route>
            </Routes>,
            { route: "/protected" },
        );
        await uiUser.type(screen.getByRole("textbox", { name: "入力" }), "前の利用者の入力");

        act(() => useUserAuthStore.getState().updateUserInfo({ username: "new-name" }));
        expect(screen.getByRole("textbox", { name: "入力" })).toHaveValue("前の利用者の入力");

        act(() => useUserAuthStore.getState().setLogin({ ...testUser, id: "user-2" }));
        expect(screen.getByRole("textbox", { name: "入力" })).toHaveValue("");
    });

    it("PublicLayoutは子画面を表示しroute change時にエラーをクリアすること", async () => {
        useErrorMessageStore.setState({ message: "before route change", errors: {}, errorId: "error-1" });

        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path="/public" element={<PublicLayout />}>
                    <Route index element={<NavigateButton to="/public/next">next public</NavigateButton>} />
                    <Route path="next" element={<div>public next page</div>} />
                </Route>
            </Routes>,
            { route: "/public" },
        );

        await uiUser.click(screen.getByRole("button", { name: "next public" }));

        expect(await screen.findByText("public next page")).toBeInTheDocument();
        expect(useErrorMessageStore.getState().message).toBeNull();
    });
});
