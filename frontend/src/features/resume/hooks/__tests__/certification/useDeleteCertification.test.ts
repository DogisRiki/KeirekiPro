import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { useDeleteCertification, useResumeStore } from "@/features/resume";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useDeleteCertification", () => {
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
        certifications: [
            {
                id: "cert-1",
                name: "削除対象",
                date: "2020-06-01",
            },
            {
                id: "cert-2",
                name: "残る資格",
                date: "2021-01-01",
            },
        ],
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

    it("成功時はエラーストアをクリアし、certification削除・dirty解除・通知が実行されること", async () => {
        const certificationId = "cert-1";

        // useDeleteCertificationはuseResumeStore()を参照するため、render前に状態を入れておく
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("certification");
        useResumeStore.getState().setActiveEntryId(certificationId);
        useResumeStore.getState().addDirtyEntryId(certificationId);

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteCertification("resume-1"), { wrapper });

        act(() => {
            result.current.mutate(certificationId);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/certifications/${certificationId}`,
            method: "DELETE",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().resume?.certifications).toEqual([
            localResume.certifications.find((c) => c.id === "cert-2")!,
        ]);
        expect(useResumeStore.getState().removeEntry).toHaveBeenCalledWith("certifications", certificationId);
        expect(useResumeStore.getState().setActiveEntryId).toHaveBeenCalledWith(null);
        expect(useResumeStore.getState().isDirty).toBe(false); // ほかに未保存のエントリーが無い
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith("資格を削除しました。", "success");
    });

    it("選択中でないエントリーを削除した場合、選択中のエントリーは選ばれたままであること", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("certification");
        useResumeStore.getState().setActiveEntryId("cert-2");

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteCertification("resume-1"), { wrapper });

        act(() => {
            result.current.mutate("cert-1");
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useResumeStore.getState().activeEntryId).toBe("cert-2");
        expect(useResumeStore.getState().activeEntryIdsBySection.certification).toBe("cert-2");
    });

    it("資格不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const certificationId = "cert-1";
        const staleResume: Resume = {
            ...localResume,
            certifications: [localResume.certifications[0]],
        };
        const responseWithoutSections = {
            id: staleResume.id,
            resumeName: staleResume.resumeName,
            occupation: null,
            date: staleResume.date,
            lastName: staleResume.lastName,
            firstName: staleResume.firstName,
            summary: "要約",
            workingConditions: {
                availableDays: "",
                availableFrom: "",
                workStyle: "",
                nearestStation: "",
                desiredRate: "",
            },
            createdAt: staleResume.createdAt,
            updatedAt: staleResume.updatedAt,
        };

        useResumeStore.getState().setResume(staleResume);
        useResumeStore.getState().setActiveSection("certification");
        useResumeStore.getState().setActiveEntryId(certificationId);

        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: "対象の資格が存在しません。", errors: {} }, new Headers()),
        );
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(responseWithoutSections));

        const { result } = renderHook(() => useDeleteCertification("resume-1"), { wrapper });

        act(() => {
            result.current.mutate(certificationId);
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.certifications).toEqual([]));

        expect(readRequest(protectedFetch, 1)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });
});
