import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useGetResumeList } from "@/features/resume";
import type { GetResumeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useGetResumeList", () => {
    const wrapper = createQueryWrapper();

    const mockResumeList: GetResumeListResponse = {
        resumes: [
            {
                id: "resume-1",
                resumeName: "職務経歴書1",
                createdAt: "2024-01-01T00:00:00.000Z",
                updatedAt: "2024-01-01T00:00:00.000Z",
                missingExportItemCount: 0,
            },
        ],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("取得開始時に既存エラーを消去せず、データが取得されること", async () => {
        const mockResponse = createApiResponse(mockResumeList, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);
        useErrorMessageStore.getState().setErrors({ message: "維持するエラー", errors: {} });

        const { result } = renderHook(() => useGetResumeList(), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().message).toBe("維持するエラー");
        expect(result.current.data).toEqual(mockResumeList);
    });
});
