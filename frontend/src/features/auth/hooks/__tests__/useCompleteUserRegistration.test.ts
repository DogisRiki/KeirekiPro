import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { renderHook } from "@testing-library/react";

import { passkeyMessage } from "@/config/messages";
import { useCompleteUserRegistration } from "@/features/auth";
import type { VerifyEmailResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import {
    createApiResponse,
    createCancelError,
    createQueryWrapper,
    installPasskeyMock,
    mutateHook,
    passkeyCreationOptions,
    readRequest,
    registrationCredentialJson,
    removePasskeyMock,
    resetStoresAndMocks,
    waitForHookError,
    waitForHookSuccess,
} from "@/test";

describe("useCompleteUserRegistration", () => {
    const wrapper = createQueryWrapper();
    const payload = { token: "verification-token", username: "test-user" };
    let passkey: ReturnType<typeof installPasskeyMock>;

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        passkey = installPasskeyMock();
    });

    afterEach(removePasskeyMock);

    it("パスキーを作り、入力した値と一緒に登録の仕上げの API に送り、結果を返すこと", async () => {
        const response: VerifyEmailResponse = {
            result: "VERIFIED",
            passwordResetToken: null,
            passkeyRegistrationToken: null,
        };
        vi.mocked(publicFetch)
            .mockResolvedValueOnce(
                createApiResponse({ result: "REGISTRATION_READY", publicKey: passkeyCreationOptions }),
            )
            .mockResolvedValueOnce(createApiResponse(response));

        const { result } = renderHook(() => useCompleteUserRegistration(), { wrapper });
        mutateHook(result, payload);

        await waitForHookSuccess(result);
        expect(result.current.data).toEqual(response);
        expect(readRequest(publicFetch)).toMatchObject({ method: "POST", body: payload });
        expect(readRequest(publicFetch, 1)).toEqual({
            url: "/api/auth/register/complete",
            method: "POST",
            body: { ...payload, credential: registrationCredentialJson },
            accept: DEFAULT_ACCEPT,
        });
        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
    });

    it("リンクが使えなくなっていたら、パスキーを作らずに、その結果を返すこと", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse({ result: "EXPIRED", publicKey: null }));

        const { result } = renderHook(() => useCompleteUserRegistration(), { wrapper });
        mutateHook(result, payload);

        await waitForHookSuccess(result);
        expect(result.current.data?.result).toBe("EXPIRED");
        expect(passkey.create).not.toHaveBeenCalled();
        expect(publicFetch).toHaveBeenCalledTimes(1);
    });

    it("パスキーの作成を取り消したら、登録を送らずに、もう一度試すよう伝えること", async () => {
        passkey.create.mockRejectedValue(createCancelError());
        vi.mocked(publicFetch).mockResolvedValueOnce(
            createApiResponse({ result: "REGISTRATION_READY", publicKey: passkeyCreationOptions }),
        );

        const { result } = renderHook(() => useCompleteUserRegistration(), { wrapper });
        mutateHook(result, payload);

        await waitForHookError(result);
        expect(publicFetch).toHaveBeenCalledTimes(1);
        expect(useErrorMessageStore.getState().message).toBe(passkeyMessage.registrationFailed);
    });
});
