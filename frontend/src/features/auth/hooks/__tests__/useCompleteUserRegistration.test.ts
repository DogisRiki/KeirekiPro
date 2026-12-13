import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useCompleteUserRegistration } from "@/features/auth";
import type { CompleteUserRegistrationRequest, VerifyEmailResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useCompleteUserRegistration", () => {
    const wrapper = createQueryWrapper();
    const payload: CompleteUserRegistrationRequest = {
        token: "verification-token",
        username: "test-user",
        password: "pass1234",
        confirmPassword: "pass1234",
    };

    beforeEach(() => {
        // 状態の置き場をクリア
        resetStoresAndMocks([]);
        // publicFetchのモックをリセット
        vi.mocked(publicFetch).mockReset();
        // clearErrorsをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
    });

    it("入力した値を登録の仕上げの API に送り、結果を返すこと", async () => {
        const response: VerifyEmailResponse = { result: "VERIFIED", passwordResetToken: null };
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(response));

        const { result } = renderHook(() => useCompleteUserRegistration(), { wrapper });
        mutateHook(result, payload);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));
        expect(result.current.data).toEqual(response);
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/register/complete",
            method: "POST",
            body: payload,
            accept: DEFAULT_ACCEPT,
        });
        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
    });
});
