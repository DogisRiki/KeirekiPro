import { screen } from "@testing-library/react";
import { Route, Routes } from "react-router";

import { MainMenu } from "@/components/ui";
import { paths } from "@/config/paths";
import { useUserAuthStore } from "@/stores";
import { renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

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
});

const renderMenu = () =>
    renderWithProviders(
        <>
            <MainMenu />
            <Routes>
                <Route path="/" element={<div>top</div>} />
                <Route path={paths.admin.announcements} element={<div>admin destination</div>} />
            </Routes>
        </>,
    );

describe("MainMenu", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("ADMIN の利用者にだけ「管理」を出し、/admin/announcements に移る", async () => {
        useUserAuthStore.getState().setLogin(userWithRoles(["USER", "ADMIN"]));
        const { user } = renderMenu();

        await user.click(screen.getByRole("button", { name: "menu" }));
        const items = screen.getAllByRole("menuitem");
        expect(items[items.length - 1]).toHaveTextContent("管理");

        await user.click(screen.getByRole("menuitem", { name: "管理" }));

        expect(paths.admin.announcements).toBe("/admin/announcements");
        expect(screen.getByText("admin destination")).toBeInTheDocument();
    });

    it.each([
        ["ADMIN の無い利用者", ["USER"]],
        ["役割の無い利用者", []],
    ])("%sには「管理」を出さない", async (_, roles) => {
        useUserAuthStore.getState().setLogin(userWithRoles(roles));
        const { user } = renderMenu();

        await user.click(screen.getByRole("button", { name: "menu" }));

        expect(screen.getAllByRole("menuitem")).toHaveLength(4);
        expect(screen.queryByRole("menuitem", { name: "管理" })).not.toBeInTheDocument();
    });

    it("ログインしていないときは「管理」を出さない", async () => {
        const { user } = renderMenu();

        await user.click(screen.getByRole("button", { name: "menu" }));

        expect(screen.queryByRole("menuitem", { name: "管理" })).not.toBeInTheDocument();
    });
});
