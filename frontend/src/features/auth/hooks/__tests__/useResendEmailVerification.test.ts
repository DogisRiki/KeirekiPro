import { renderHook, waitFor } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { useResendEmailVerification } from "@/features/auth";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useResendEmailVerification", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        // Zustandストアをクリア
        resetStoresAndMocks([]);
        // publicFetchのモックをリセット
        vi.mocked(publicFetch).mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("成功時はトークンで送り直しの API を呼び、送り直したことを通知すること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { result } = renderHook(() => useResendEmailVerification(), { wrapper });

        mutateHook(result, { token: "expired-token" });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/email-verification/resend",
            method: "POST",
            body: { token: "expired-token" },
            accept: DEFAULT_ACCEPT,
        });
        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "確認のメールを送り直しました。メールの中の確認のリンクを押してください。",
            "success",
        );
    });

    it("失敗時は通知を出さないこと", async () => {
        vi.mocked(publicFetch).mockRejectedValueOnce(new Error("failed"));

        const { result } = renderHook(() => useResendEmailVerification(), { wrapper });

        mutateHook(result, { token: "expired-token" });

        await waitFor(() => expect(result.current.isError).toBe(true));
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });
});
