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
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        mockedNavigate.mockReset();
    });

    it("登録が 202 で終わると、メールを送ったことと、メールの案内に沿って進めることを伝える文を出す", async () => {
        // 1分の制限で送らなかったときも 202 が返る
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 202));

        const { result } = renderHook(() => useUserRegister(), { wrapper });

        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/register",
            method: "POST",
            body: payload,
            accept: DEFAULT_ACCEPT,
        });

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "メールを送りました。\nメールの案内に沿って進めてください。",
            "success",
        );

        expect(mockedNavigate).toHaveBeenCalledWith(paths.login, { replace: true });
    });
});
