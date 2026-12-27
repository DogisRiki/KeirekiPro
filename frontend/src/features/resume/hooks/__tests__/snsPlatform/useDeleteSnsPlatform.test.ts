import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { useDeleteSnsPlatform, useResumeStore } from "@/features/resume";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useDeleteSnsPlatform", () => {
    const wrapper = createQueryWrapper();

    const localResume: Resume = {
        id: "resume-1",
        resumeName: "テスト職務経歴書",
        occupation: null,
        date: "2024-01-01",
        lastName: "山田",
        firstName: "太郎",
        summary: "要約",
        workingConditions: { availableDays: "", availableFrom: "", workStyle: "", nearestStation: "", desiredRate: "" },
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-01T00:00:00.000Z",
        careers: [],
        projects: [],
        certifications: [],
        portfolios: [],
        snsPlatforms: [
            {
                id: "sns-platform-1",
                name: "削除対象",
                link: "https://example.com/delete",
            },
            {
                id: "sns-platform-2",
                name: "残るSNS",
                link: "https://example.com/keep",
            },
        ],
        selfPromotions: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        useResumeStore.getState().clearResume();
        vi.mocked(protectedFetch).mockReset();

        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");

        vi.spyOn(useResumeStore.getState(), "updateResume");
        vi.spyOn(useResumeStore.getState(), "removeEntry");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setActiveEntryId");
    });

    it("成功時はエラーストアをクリアし、snsPlatform削除・dirty解除・通知が実行されること", async () => {
        const snsPlatformId = "sns-platform-1";

        // useDeleteSnsPlatformはuseResumeStore()を参照するため、render前に状態を入れておく
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("snsPlatform");
        useResumeStore.getState().setActiveEntryId(snsPlatformId);
        useResumeStore.getState().addDirtyEntryId(snsPlatformId);

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteSnsPlatform("resume-1"), { wrapper });

        act(() => {
            result.current.mutate(snsPlatformId);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/sns-platforms/${snsPlatformId}`,
            method: "DELETE",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().resume?.snsPlatforms).toEqual([
            localResume.snsPlatforms.find((s) => s.id === "sns-platform-2")!,
        ]);
        expect(useResumeStore.getState().removeEntry).toHaveBeenCalledWith("snsPlatforms", snsPlatformId);
        expect(useResumeStore.getState().setActiveEntryId).toHaveBeenCalledWith(null);
        expect(useResumeStore.getState().isDirty).toBe(false); // ほかに未保存のエントリーが無い
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith("SNSを削除しました。", "success");
    });

    it("選択中でないエントリーを削除した場合、選択中のエントリーは選ばれたままであること", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("snsPlatform");
        useResumeStore.getState().setActiveEntryId("sns-platform-2");

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteSnsPlatform("resume-1"), { wrapper });

        act(() => {
            result.current.mutate("sns-platform-1");
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useResumeStore.getState().activeEntryId).toBe("sns-platform-2");
        expect(useResumeStore.getState().activeEntryIdsBySection.snsPlatform).toBe("sns-platform-2");
    });

    it("SNSプラットフォーム不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const snsPlatformId = "sns-platform-1";
        useResumeStore.getState().setResume({ ...localResume, snsPlatforms: [localResume.snsPlatforms[0]] });
        useResumeStore.getState().setActiveSection("snsPlatform");
        useResumeStore.getState().setActiveEntryId(snsPlatformId);

        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: "対象のSNSプラットフォームが存在しません。", errors: {} }, new Headers()),
        );
        vi.mocked(protectedFetch).mockResolvedValueOnce(
            createApiResponse({
                id: localResume.id,
                resumeName: localResume.resumeName,
                occupation: null,
                date: localResume.date,
                createdAt: localResume.createdAt,
                updatedAt: localResume.updatedAt,
            }),
        );

        const { result } = renderHook(() => useDeleteSnsPlatform("resume-1"), { wrapper });

        act(() => result.current.mutate(snsPlatformId));

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.snsPlatforms).toEqual([]));
        expect(readRequest(protectedFetch, 1)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });
});
