import { renderHook, waitFor } from "@testing-library/react";
import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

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

import { paths } from "@/config/paths";
import { useResetPassword } from "@/features/auth";
import type { ResetPasswordRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useResetPassword", () => {
    const wrapper = createQueryWrapper();
    const payload: ResetPasswordRequest = {
        token: "tok",
        password: "newpass",
        confirmPassword: "newpass",
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        mockedNavigate.mockReset();
    });

    it("成功時はエラーストアをクリアし、通知とリダイレクトが行われること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { result } = renderHook(() => useResetPassword(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/password/reset",
            method: "POST",
            body: payload,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "パスワードを変更しました。ログインしてください。",
            "success",
        );

        expect(mockedNavigate).toHaveBeenCalledWith(paths.login, { replace: true });
    });
});
