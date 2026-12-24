import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { screen, waitFor } from "@testing-library/react";
import { Route, Routes } from "react-router";

import { NoticeBell } from "@/components/ui";
import { paths } from "@/config/paths";
import { UNREAD_NOTICE_COUNT_QUERY_KEY } from "@/hooks";
import { protectedFetch } from "@/lib/apiClient";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const loginUser: User = {
    id: "user-1",
    email: "user@example.com",
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

const renderBell = () =>
    renderWithProviders(
        <>
            <NoticeBell />
            <Routes>
                <Route path="/" element={<div>top</div>} />
                <Route path={paths.notices.list} element={<div>notice list destination</div>} />
            </Routes>
        </>,
    );

describe("NoticeBell", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        useUserAuthStore.getState().setLogin(loginUser);
    });

    it("数が1以上なら数を出し、0なら鈴だけを出す", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ count: 3 }));
        const { unmount } = renderBell();

        const bell = await screen.findByRole("button", { name: "お知らせ(未読 3 件)" });
        expect(bell).toHaveTextContent("3");
        unmount();

        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ count: 0 }));
        const { queryClient } = renderBell();

        // 数が届く前も鈴だけなので、数が届いてから確かめる
        await waitFor(() => expect(queryClient.getQueryState(UNREAD_NOTICE_COUNT_QUERY_KEY)?.data).toBe(0));
        const emptyBell = await screen.findByRole("button", { name: "お知らせ" });
        expect(emptyBell).toHaveTextContent("");
        expect(emptyBell.querySelector("svg")).not.toBeNull();
    });

    it("押すと /notices に移る", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ count: 2 }));
        const { user } = renderBell();

        await user.click(await screen.findByRole("button", { name: "お知らせ(未読 2 件)" }));

        expect(paths.notices.list).toBe("/notices");
        expect(screen.getByText("notice list destination")).toBeInTheDocument();
    });

    it("数を取れないときは鈴だけを出す", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new Error("server error"));
        const { queryClient } = renderBell();

        // 数が届く前も鈴だけなので、取れなかったと決まってから確かめる
        await waitFor(() => expect(queryClient.getQueryState(UNREAD_NOTICE_COUNT_QUERY_KEY)?.status).toBe("error"));
        const bell = await screen.findByRole("button", { name: "お知らせ" });
        expect(bell).toHaveTextContent("");
        expect(bell.querySelector("svg")).not.toBeNull();
    });

    it("開いている間に新しいお知らせが届いたら、画面を移ったときに数を出す", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ count: 0 }));
        const { user, queryClient } = renderBell();
        await waitFor(() => expect(queryClient.getQueryState(UNREAD_NOTICE_COUNT_QUERY_KEY)?.data).toBe(0));

        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ count: 1 }));
        await user.click(screen.getByRole("button", { name: "お知らせ" }));

        expect(screen.getByText("notice list destination")).toBeInTheDocument();
        expect(await screen.findByRole("button", { name: "お知らせ(未読 1 件)" })).toHaveTextContent("1");
        expect(protectedFetch).toHaveBeenCalledTimes(2);
    });
});
