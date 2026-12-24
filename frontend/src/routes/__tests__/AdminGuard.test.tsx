import { useMutation, useQuery } from "@tanstack/react-query";
import { screen, waitFor } from "@testing-library/react";
import { Link, Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ErrorsModule from "@/components/errors";
import type * as ApiClient from "@/lib/apiClient";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { AdminGuard } from "@/routes/AdminGuard";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

// どちらの見た目の NotFound を出したかを確かめるため、見た目の指定を文字で出す部品に差し替える
vi.mock("@/components/errors", async (importOriginal) => ({
    ...(await importOriginal<typeof ErrorsModule>()),
    NotFound: ({ variant }: { variant?: string }) => <div>not-found:{variant ?? "page"}</div>,
}));

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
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

const respondRoles = (roles: string[]) =>
    vi
        .mocked(protectedFetch)
        .mockImplementation((async () => createApiResponse(userWithRoles(roles))) as typeof protectedFetch);

const rejectForbidden = async () => {
    throw new ApiError(403, undefined, new Headers());
};

const QueryChild = () => {
    const query = useQuery({ queryKey: ["child"], queryFn: rejectForbidden, enabled: false });
    const mutation = useMutation({ mutationFn: rejectForbidden });
    return (
        <>
            <div>admin child</div>
            <button onClick={() => void query.refetch()}>読む</button>
            <button onClick={() => mutation.mutate()}>変える</button>
            <Link to="/admin/other">移る</Link>
        </>
    );
};

const renderGuarded = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin" element={<AdminGuard />}>
                <Route path="child" element={<QueryChild />} />
                <Route path="other" element={<div>admin other</div>} />
            </Route>
        </Routes>,
        { route: "/admin/child" },
    );

describe("AdminGuard", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        respondRoles(["USER", "ADMIN"]);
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

    it.each(["読む", "変える"])(
        "ほかの管理者に権限を解除されたあと、要求が 403 で断られると、NotFound に変わる（%s）",
        async (action) => {
            useUserAuthStore.getState().setLogin(userWithRoles(["USER", "ADMIN"]));
            const { user } = renderGuarded();
            await waitFor(() => expect(protectedFetch).toHaveBeenCalledTimes(1));
            respondRoles(["USER"]);

            await user.click(screen.getByRole("button", { name: action }));

            expect(await screen.findByText("not-found:content")).toBeInTheDocument();
            expect(screen.queryByText("admin child")).not.toBeInTheDocument();
            expect(useUserAuthStore.getState()).toMatchObject({ isAuthenticated: true, user: { roles: ["USER"] } });
        },
    );

    it("ほかの管理者に権限を解除されたあと、管理の中の別の画面に移ると、NotFound に変わる", async () => {
        useUserAuthStore.getState().setLogin(userWithRoles(["USER", "ADMIN"]));
        const { user } = renderGuarded();
        await waitFor(() => expect(protectedFetch).toHaveBeenCalledTimes(1));
        respondRoles(["USER"]);

        await user.click(screen.getByRole("link", { name: "移る" }));

        expect(await screen.findByText("not-found:content")).toBeInTheDocument();
        expect(screen.queryByText("admin other")).not.toBeInTheDocument();
    });

    it("役割を取り直せなかったときは、今の役割のまま子の画面を描く", async () => {
        useUserAuthStore.getState().setLogin(userWithRoles(["USER", "ADMIN"]));
        vi.mocked(protectedFetch).mockRejectedValue(new ApiError(500, undefined, new Headers()));
        renderGuarded();

        await waitFor(() => expect(protectedFetch).toHaveBeenCalledTimes(1));

        expect(screen.getByText("admin child")).toBeInTheDocument();
        expect(useUserAuthStore.getState().user?.roles).toEqual(["USER", "ADMIN"]);
    });

    it("ADMIN の無い利用者の役割は取り直さない", () => {
        useUserAuthStore.getState().setLogin(userWithRoles(["USER"]));

        renderGuarded();

        expect(protectedFetch).not.toHaveBeenCalled();
    });
});
