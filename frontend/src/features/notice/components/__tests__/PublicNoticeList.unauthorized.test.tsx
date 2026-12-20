import { waitFor } from "@testing-library/react";
import { vi } from "vitest";

import { PUBLIC_NOTICES_QUERY_KEY, PublicNoticeList } from "@/features/notice";
import { useUserAuthStore } from "@/stores";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

const API_URL = "http://localhost:8080/api";

/**
 * 要求を送る部品を差し替えずに、ログインしていない画面で 401 が返ったときの動きを確かめる
 */
describe("PublicNoticeList の 401", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.stubEnv("VITE_API_URL", API_URL);
    });

    afterEach(() => {
        vi.unstubAllEnvs();
        vi.unstubAllGlobals();
    });

    it("401 が返っても、トークンを取り直さず、画面を移さず、欄を出さない", async () => {
        const fetchMock = vi.fn(
            async (_url: string) =>
                new Response(JSON.stringify({ message: "unauthorized" }), {
                    status: 401,
                    headers: { "Content-Type": "application/json" },
                }),
        );
        vi.stubGlobal("fetch", fetchMock);
        const pathBefore = window.location.pathname;

        const { queryClient, container } = renderWithProviders(<PublicNoticeList />);

        await waitFor(() => expect(queryClient.getQueryState(PUBLIC_NOTICES_QUERY_KEY)?.status).toBe("error"));
        expect(fetchMock.mock.calls.map(([url]) => url)).toEqual([`${API_URL}/public/notices`]);
        expect(window.location.pathname).toBe(pathBefore);
        expect(sessionStorage.getItem("global-toast")).toBeNull();
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
        expect(container).toBeEmptyDOMElement();
    });
});
