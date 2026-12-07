import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useVerifyEmail } from "@/features/auth";
import type { VerifyEmailResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useVerifyEmail", () => {
    const token = "verification-token";
    const response: VerifyEmailResponse = { result: "PASSWORD_RESET_READY", passwordResetToken: "reset-token" };

    beforeEach(() => {
        // Zustandストアをクリア
        resetStoresAndMocks([]);
        // publicFetchのモックをリセット
        vi.mocked(publicFetch).mockReset();
        // clearErrorsをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
    });

    it("tokenが空文字の場合、確認の API を呼ばないこと", () => {
        const { result } = renderHook(() => useVerifyEmail(""), { wrapper: createQueryWrapper() });

        expect(result.current.status).toBe("pending");
        expect(useErrorMessageStore.getState().clearErrors).not.toHaveBeenCalled();
        expect(publicFetch).not.toHaveBeenCalled();
    });

    it("成功時はエラーストアをクリアし、トークンで確認の API を呼び、結果を返すこと", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(response));

        const { result } = renderHook(() => useVerifyEmail(token), { wrapper: createQueryWrapper() });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));
        expect(result.current.data).toEqual(response);
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(1);
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/email-verification/verify",
            method: "POST",
            body: { token },
            accept: DEFAULT_ACCEPT,
        });
    });

    it("同じトークンで出し直しても、確認の API を2回呼ばないこと", async () => {
        vi.mocked(publicFetch).mockResolvedValue(createApiResponse(response));
        const wrapper = createQueryWrapper();

        const { result: firstResult, unmount } = renderHook(() => useVerifyEmail(token), { wrapper });
        await waitFor(() => expect(firstResult.current.isSuccess).toBe(true));
        unmount();

        const { result: secondResult } = renderHook(() => useVerifyEmail(token), { wrapper });

        expect(secondResult.current.data).toEqual(response);
        expect(publicFetch).toHaveBeenCalledTimes(1);
    });

    it("失敗しても、確認の API を呼び直さないこと", async () => {
        vi.mocked(publicFetch).mockRejectedValue(new Error("failed"));

        const { result } = renderHook(() => useVerifyEmail(token), { wrapper: createQueryWrapper() });

        await waitFor(() => expect(result.current.isError).toBe(true));
        expect(publicFetch).toHaveBeenCalledTimes(1);
    });
});
