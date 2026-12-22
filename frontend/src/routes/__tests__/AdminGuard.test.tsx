import { screen } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ErrorsModule from "@/components/errors";
import { AdminGuard } from "@/routes/AdminGuard";
import { useUserAuthStore } from "@/stores";
import { renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

// どちらの見た目の NotFound を出したかを確かめるため、見た目の指定を文字で出す部品に差し替える
vi.mock("@/components/errors", async (importOriginal) => ({
    ...(await importOriginal<typeof ErrorsModule>()),
    NotFound: ({ variant }: { variant?: string }) => <div>not-found:{variant ?? "page"}</div>,
}));

const userWithRoles = (roles: string[]): User => ({
    id: "user-1",
    email: "user@example.com",
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles,
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
});

const renderGuarded = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin" element={<AdminGuard />}>
                <Route path="child" element={<div>admin child</div>} />
            </Route>
        </Routes>,
        { route: "/admin/child" },
    );

describe("AdminGuard", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("ADMIN の利用者には子の画面を描く", () => {
        useUserAuthStore.getState().setLogin(userWithRoles(["USER", "ADMIN"]));

        renderGuarded();

        expect(screen.getByText("admin child")).toBeInTheDocument();
        expect(screen.queryByText(/^not-found:/)).not.toBeInTheDocument();
    });

    it.each([
        ["ADMIN の無い利用者", ["USER"]],
        ["役割の無い利用者", []],
    ])("%sには NotFound を出し、子の画面を描かない", (_, roles) => {
        useUserAuthStore.getState().setLogin(userWithRoles(roles));

        renderGuarded();

        expect(screen.getByText("not-found:content")).toBeInTheDocument();
        expect(screen.queryByText("admin child")).not.toBeInTheDocument();
    });

    it("利用者の情報が無いときは NotFound を出し、子の画面を描かない", () => {
        renderGuarded();

        expect(screen.getByText("not-found:content")).toBeInTheDocument();
        expect(screen.queryByText("admin child")).not.toBeInTheDocument();
    });
});
