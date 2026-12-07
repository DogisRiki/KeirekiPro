import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { useGetResumeInfo, useResumeStore } from "@/features/resume";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useGetResumeInfo", () => {
    const wrapper = createQueryWrapper();

    const mockResume: Resume = {
        id: "resume-1",
        resumeName: "テスト職務経歴書",
        date: "2024-01-01",
        lastName: "山田",
        firstName: "太郎",
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-01T00:00:00.000Z",
        careers: [],
        projects: [],
        certifications: [],
        portfolios: [],
        snsPlatforms: [],
        selfPromotions: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        useResumeStore.getState().clearResume();
        vi.mocked(protectedFetch).mockReset();
        vi.spyOn(useResumeStore.getState(), "initializeResume");
    });

    it("取得開始時に既存エラーを消去せず、initializeResumeが呼ばれること", async () => {
        const mockResponse = createApiResponse(mockResume, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);
        useErrorMessageStore.getState().setErrors({ message: "維持するエラー", errors: {} });

        const { result } = renderHook(() => useGetResumeInfo("resume-1"), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().message).toBe("維持するエラー");
        expect(useResumeStore.getState().initializeResume).toHaveBeenCalledWith(mockResume);
        expect(result.current.data).toEqual(mockResume);
    });

    it("空セクションがレスポンスから省略された場合は空配列に正規化すること", async () => {
        const responseData = {
            id: mockResume.id,
            resumeName: mockResume.resumeName,
            date: mockResume.date,
            lastName: mockResume.lastName,
            firstName: mockResume.firstName,
            createdAt: mockResume.createdAt,
            updatedAt: mockResume.updatedAt,
        };
        const mockResponse = createApiResponse(responseData, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useGetResumeInfo("resume-1"), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useResumeStore.getState().initializeResume).toHaveBeenCalledWith(mockResume);
        expect(result.current.data).toEqual(mockResume);
    });

    it("resumeIdが空文字の場合はクエリが実行されないこと", async () => {
        const { result } = renderHook(() => useGetResumeInfo(""), { wrapper });

        await waitFor(() => expect(result.current.isFetching).toBe(false));

        expect(protectedFetch).not.toHaveBeenCalled();
    });
});
