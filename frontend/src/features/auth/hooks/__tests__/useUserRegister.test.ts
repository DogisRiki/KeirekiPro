import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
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
import { useUserRegister } from "@/features/auth";
import type { UserRegistrationRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useUserRegister", () => {
    const wrapper = createQueryWrapper();
    const payload: UserRegistrationRequest = {
        email: "test-user@example.com",
        username: "test-user",
        password: "pass123",
        confirmPassword: "pass123",
    };

    beforeEach(() => {
        // Zustandストアをクリア
        resetStoresAndMocks([]);
        // publicFetchのモックをリセット
        vi.mocked(publicFetch).mockReset();
        // 各種ストアをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        // navigateをリセット
        mockedNavigate.mockReset();
    });

    it("登録が 202 で終わると確認のメールを送ったことを伝える文を出す", async () => {
        // publicFetchの成功レスポンスをセット(1分の制限で送らなかったときも 202 が返る)
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 202));

        // フックをレンダリング
        const { result } = renderHook(() => useUserRegister(), { wrapper });

        // ミューテート実行
        mutateHook(result, payload);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // 登録の API に、入力した値を JSON で送ること
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/register",
            method: "POST",
            body: payload,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // setNotificationが正しい引数で呼び出されること
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "確認のメールを送りました。\nメールの中の確認のリンクを押して、登録を済ませてください。",
            "success",
        );

        // navigateが正しい引数で呼び出されること
        expect(mockedNavigate).toHaveBeenCalledWith(paths.login, { replace: true });
    });
});
