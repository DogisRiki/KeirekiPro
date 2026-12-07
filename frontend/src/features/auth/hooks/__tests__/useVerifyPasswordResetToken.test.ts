import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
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
        // Zustandストアをクリア
        resetStoresAndMocks([]);
        // publicFetchのモックをリセット
        vi.mocked(publicFetch).mockReset();
        // clearErrorsをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
    });

    it("tokenが空文字の場合、クエリが実行されないこと", async () => {
        // フックをレンダリング（enabled=falseのため実行されない）
        const { result } = renderHook(() => useVerifyPasswordResetToken(""), { wrapper });

        // statusが'pending'であること（enabled=falseでも初期状態はpending）
        expect(result.current.status).toBe("pending");

        // clearErrorsは呼ばれないこと
        expect(useErrorMessageStore.getState().clearErrors).not.toHaveBeenCalled();

        // API呼び出しは行われないこと
        expect(publicFetch).not.toHaveBeenCalled();
    });

    it("成功時はエラーストアをクリアし、API が呼び出されること", async () => {
        // publicFetchの成功レスポンスをセット
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        // フックをレンダリング（enabled=true）
        const { result } = renderHook(() => useVerifyPasswordResetToken(token), { wrapper });

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // clearErrorsが1回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(1);

        // APIが正しい引数で呼び出されること
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/password/reset/verify",
            method: "POST",
            body: { token },
            accept: DEFAULT_ACCEPT,
        });
    });
});
