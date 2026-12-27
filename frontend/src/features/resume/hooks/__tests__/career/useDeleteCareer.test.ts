import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { useDeleteCareer, useResumeStore } from "@/features/resume";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useDeleteCareer", () => {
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
        careers: [
            {
                id: "career-1",
                companyName: "削除対象",
                startDate: "2020-04",
                endDate: null,
                active: true,
                contractType: "employee",
            },
            {
                id: "career-2",
                companyName: "残る職歴",
                startDate: "2021-01",
                endDate: null,
                active: true,
                contractType: "employee",
            },
        ],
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

        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");

        vi.spyOn(useResumeStore.getState(), "updateResume");
        vi.spyOn(useResumeStore.getState(), "removeEntry");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setActiveEntryId");
    });

    it("成功時はエラーストアをクリアし、career削除・dirty解除・通知が実行されること", async () => {
        const careerId = "career-1";

        // useDeleteCareerはuseResumeStore()を参照するため、render前に状態を入れておく
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId(careerId);
        useResumeStore.getState().addDirtyEntryId(careerId);

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate(careerId);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/careers/${careerId}`,
            method: "DELETE",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().resume?.careers).toEqual([
            localResume.careers.find((c) => c.id === "career-2")!,
        ]);
        expect(useResumeStore.getState().removeEntry).toHaveBeenCalledWith("careers", careerId);
        expect(useResumeStore.getState().setActiveEntryId).toHaveBeenCalledWith(null);
        expect(useResumeStore.getState().isDirty).toBe(false); // ほかに未保存のエントリーが無い
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith("職歴を削除しました。", "success");
    });

    it("ほかのエントリーが未保存のまま1件を削除したときは、未保存の変更が残ること", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId("career-1");
        useResumeStore.getState().addDirtyEntryId("career-2");
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { result } = renderHook(() => useDeleteCareer("resume-1"), { wrapper });
        act(() => {
            result.current.mutate("career-1");
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const state = useResumeStore.getState();
        expect(state.dirtyEntryIds.has("career-1")).toBe(false);
        expect(state.dirtyEntryIds.has("career-2")).toBe(true);
        expect(state.isDirty).toBe(true);
    });

    it("選択中でないエントリーを削除した場合、選択中のエントリーは選ばれたままであること", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId("career-2");

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate("career-1");
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useResumeStore.getState().activeEntryId).toBe("career-2");
        expect(useResumeStore.getState().activeEntryIdsBySection.career).toBe("career-2");
    });

    it("職歴不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const careerId = "career-1";
        useResumeStore.getState().setResume({ ...localResume, careers: [localResume.careers[0]] });
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId(careerId);

        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: "対象の職歴が存在しません。", errors: {} }, new Headers()),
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

        const { result } = renderHook(() => useDeleteCareer("resume-1"), { wrapper });

        act(() => result.current.mutate(careerId));

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.careers).toEqual([]));
        expect(readRequest(protectedFetch, 1)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });
});
