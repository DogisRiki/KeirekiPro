import { vi } from "vitest";

vi.mock("@/lib", () => ({
    protectedApiClient: { get: vi.fn(), post: vi.fn(), put: vi.fn(), delete: vi.fn() },
}));

import { act, renderHook, waitFor } from "@testing-library/react";
import type { AxiosResponse } from "axios";

import type { Resume } from "@/features/resume";
import { useDeleteCareer, useResumeStore } from "@/features/resume";
import { protectedApiClient } from "@/lib";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createQueryWrapper, resetStoresAndMocks } from "@/test";

describe("useDeleteCareer", () => {
    const wrapper = createQueryWrapper();

    const localResume: Resume = {
        id: "resume-1",
        resumeName: "テスト職務経歴書",
        date: "2024-01-01",
        lastName: "山田",
        firstName: "太郎",
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-01T00:00:00.000Z",
        careers: [
            {
                id: "career-1",
                companyName: "削除対象",
                startDate: "2020-04",
                endDate: null,
                active: true,
            },
            {
                id: "career-2",
                companyName: "残る職歴",
                startDate: "2021-01",
                endDate: null,
                active: true,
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
        vi.mocked(protectedApiClient.delete).mockReset();
        vi.mocked(protectedApiClient.get).mockReset();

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

        const mockResponse = { status: 200, data: undefined } as AxiosResponse<void>;
        vi.mocked(protectedApiClient.delete).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate(careerId);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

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
        vi.mocked(protectedApiClient.delete).mockResolvedValueOnce({
            status: 200,
            data: undefined,
        } as AxiosResponse<void>);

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

        const mockResponse = { status: 200, data: undefined } as AxiosResponse<void>;
        vi.mocked(protectedApiClient.delete).mockResolvedValueOnce(mockResponse);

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

        vi.mocked(protectedApiClient.delete).mockRejectedValueOnce({
            isAxiosError: true,
            response: { status: 404, data: { message: "対象の職歴が存在しません。", errors: {} } },
        });
        vi.mocked(protectedApiClient.get).mockResolvedValueOnce({
            data: {
                id: localResume.id,
                resumeName: localResume.resumeName,
                date: localResume.date,
                createdAt: localResume.createdAt,
                updatedAt: localResume.updatedAt,
            },
        } as unknown as AxiosResponse<Resume>);

        const { result } = renderHook(() => useDeleteCareer("resume-1"), { wrapper });

        act(() => result.current.mutate(careerId));

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.careers).toEqual([]));
        expect(protectedApiClient.get).toHaveBeenCalledWith("/resumes/resume-1");
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });
});
