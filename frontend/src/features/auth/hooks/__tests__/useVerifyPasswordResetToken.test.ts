import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useVerifyPasswordResetToken } from "@/features/auth";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useVerifyPasswordResetToken", () => {
    const wrapper = createQueryWrapper();
    const token = "valid-token";

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
    });

    it("tokenが空文字の場合、クエリが実行されないこと", async () => {
        // enabled=falseのため実行されない
        const { result } = renderHook(() => useVerifyPasswordResetToken(""), { wrapper });

        // enabled=falseでも初期状態はpending
        expect(result.current.status).toBe("pending");

        expect(useErrorMessageStore.getState().clearErrors).not.toHaveBeenCalled();

        expect(publicFetch).not.toHaveBeenCalled();
    });

    it("成功時はエラーストアをクリアし、API が呼び出されること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { result } = renderHook(() => useVerifyPasswordResetToken(token), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(1);

        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/password/reset/verify",
            method: "POST",
            body: { token },
            accept: DEFAULT_ACCEPT,
        });
    });
});
