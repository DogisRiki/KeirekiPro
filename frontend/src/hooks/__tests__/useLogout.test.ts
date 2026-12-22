import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

const mockedNavigate = vi.fn();
vi.mock("react-router", () => ({
    useNavigate: () => mockedNavigate,
}));

import { renderHook, waitFor } from "@testing-library/react";

import { paths } from "@/config/paths";
import { useLogout } from "@/hooks";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";

describe("useLogout", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockedNavigate.mockReset();
        vi.spyOn(useUserAuthStore.getState(), "setLogout");
    });

    it("成功時はストアがクリアされ、画面遷移が実行されること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { result } = renderHook(() => useLogout(), { wrapper });

        mutateHook(result, undefined);

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/auth/logout",
            method: "POST",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useUserAuthStore.getState().setLogout).toHaveBeenCalled();

        expect(mockedNavigate).toHaveBeenCalledWith(paths.login, { replace: true });
    });
});
