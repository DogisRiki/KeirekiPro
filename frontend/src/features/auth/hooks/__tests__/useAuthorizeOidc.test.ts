import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useAuthorizeOidc } from "@/features/auth";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";
import type { AuthProvider } from "@/types";

describe("useAuthorizeOidc", () => {
    const wrapper = createQueryWrapper();
    const mockUrl = "https://example.com/auth";

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        // @ts-expect-error book-keeping for test
        delete window.location;
        // @ts-expect-error book-keeping for test
        window.location = { href: "" };
    });

    it("成功時はエラーストアをクリアし、window.location.href が設定されること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(mockUrl));

        const { result } = renderHook(() => useAuthorizeOidc(), { wrapper });

        mutateHook(result, "github" as AuthProvider);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(window.location.href).toBe(mockUrl);

        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/oidc/authorize?provider=github",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
    });
});
