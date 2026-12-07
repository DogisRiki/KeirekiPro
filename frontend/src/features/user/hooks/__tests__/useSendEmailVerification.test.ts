import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";
import { act } from "react";

import { useSendEmailVerification } from "@/features/user";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useSendEmailVerification", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        // Zustandストアとモック関数をリセット
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("POST /api/users/me/email-verification を呼び、確認のメールを送ったことを伝える文を出す", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        // フックをレンダリング
        const { result } = renderHook(() => useSendEmailVerification(), { wrapper });

        // ミューテート実行
        act(() => {
            result.current.mutate();
        });

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // 送り先のAPIが呼ばれること
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me/email-verification",
            method: "POST",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // setNotificationが正しい引数で呼び出されること
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "確認のメールを送りました。メールの中の確認のリンクを押してください。",
            "success",
        );
    });

    it("送れなかったときは、確認のメールを送ったことを伝える文を出さない", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(400, { message: "failed" }, new Headers()));

        const { result } = renderHook(() => useSendEmailVerification(), { wrapper });

        act(() => {
            result.current.mutate();
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });
});
