import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useRequestPasswordReset } from "@/features/auth";
import type { RequestPasswordResetRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useRequestPasswordReset", () => {
    const wrapper = createQueryWrapper();
    const payload: RequestPasswordResetRequest = { email: "test-user@example.com" };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("成功時はエラーストアをクリアし、通知が設定されること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { result } = renderHook(() => useRequestPasswordReset(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/password/reset/request",
            method: "POST",
            body: payload,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "パスワードリセット用メールを送信しました。",
            "success",
        );
    });
});
