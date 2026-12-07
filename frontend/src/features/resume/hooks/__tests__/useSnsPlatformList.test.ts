import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useSnsPlatformList } from "@/features/resume";
import type { SnsPlatformListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useSnsPlatformList", () => {
    const wrapper = createQueryWrapper();

    const mockSnsPlatformList: SnsPlatformListResponse = {
        names: ["GitHub", "X（Twitter）", "LinkedIn", "Facebook", "Qiita", "Zenn", "note"],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("取得開始時に既存エラーを消去せず、データが取得されること", async () => {
        const mockResponse = createApiResponse(mockSnsPlatformList, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);
        useErrorMessageStore.getState().setErrors({ message: "維持するエラー", errors: {} });

        const { result } = renderHook(() => useSnsPlatformList(), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/sns-platforms",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().message).toBe("維持するエラー");
        expect(result.current.data).toEqual(mockSnsPlatformList);
    });
});
