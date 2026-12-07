import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

const mockedNavigate = vi.hoisted(() => vi.fn());
vi.mock("react-router", async () => {
    const actual = await vi.importActual<typeof ReactRouter>("react-router");
    return {
        ...actual,
        useNavigate: () => mockedNavigate,
    };
});

import { renderHook, waitFor } from "@testing-library/react";

import { paths } from "@/config/paths";
import { useDeleteUser } from "@/features/user";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useDeleteUser", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        // Zustandストアをクリアし、モック関数をリセット
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockedNavigate.mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        vi.spyOn(useUserAuthStore.getState(), "setLogout");
    });

    it("成功時はエラーストアクリア後、ログアウト・通知・リダイレクトが実行されること", async () => {
        // protectedFetchの成功レスポンスをセット
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        // フックをレンダリング
        const { result } = renderHook(() => useDeleteUser(), { wrapper });

        // ミューテート実行
        mutateHook(result, undefined);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // 退会の API を呼ぶこと
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me",
            method: "DELETE",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // setLogoutが呼ばれること
        expect(useUserAuthStore.getState().setLogout).toHaveBeenCalled();

        // setNotificationが正しい引数で呼び出されること
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "退会が完了しました。ご利用ありがとうございました。",
            "success",
        );

        // navigateが正しい引数で呼び出されること
        expect(mockedNavigate).toHaveBeenCalledWith(paths.login, { replace: true });
    });
});
