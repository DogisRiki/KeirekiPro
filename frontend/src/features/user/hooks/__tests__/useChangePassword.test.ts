import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useChangePassword } from "@/features/user";
import type { ChangePasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useChangePassword", () => {
    const wrapper = createQueryWrapper();
    const payload: ChangePasswordRequest = {
        nowPassword: "current-pass",
        newPassword: "new-pass",
    };

    beforeEach(() => {
        // Zustandストアをクリア
        resetStoresAndMocks([]);
        // protectedFetchのモックをリセット
        vi.mocked(protectedFetch).mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("成功時はエラーストアをクリアし、成功通知がセットされること", async () => {
        // protectedFetchの成功レスポンスをセット
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        // フックをレンダリング
        const { result } = renderHook(() => useChangePassword(), { wrapper });

        // ミューテート実行
        mutateHook(result, payload);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // パスワードを変える API に、入力したパスワードを送ること
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me/password",
            method: "PATCH",
            body: { nowPassword: "current-pass", newPassword: "new-pass" },
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // setNotificationが正しい引数で呼び出されること
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "パスワードを変更しました。",
            "success",
        );
    });
});
