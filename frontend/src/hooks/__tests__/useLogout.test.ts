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
        // Zustandストアとモック関数をリセット
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockedNavigate.mockReset();
        // setLogoutをスパイ
        vi.spyOn(useUserAuthStore.getState(), "setLogout");
    });

    it("成功時はストアがクリアされ、画面遷移が実行されること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        // フックをレンダリング
        const { result } = renderHook(() => useLogout(), { wrapper });

        // ミューテート実行
        mutateHook(result, undefined);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // 今と同じ宛先、方法、Accept で、本文を付けずに送ること
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/auth/logout",
            method: "POST",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        // setLogoutが呼び出されること
        expect(useUserAuthStore.getState().setLogout).toHaveBeenCalled();

        // navigateが正しい引数で呼び出されること
        expect(mockedNavigate).toHaveBeenCalledWith(paths.login, { replace: true });
    });
});
