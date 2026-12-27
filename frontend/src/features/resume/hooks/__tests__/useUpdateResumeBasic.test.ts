import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { BASIC_INFO_ENTRY_ID, useResumeStore, useUpdateResumeBasic } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useUpdateResumeBasic", () => {
    const wrapper = createQueryWrapper();

    const mockResume: Resume = {
        id: "resume-1",
        resumeName: "更新後職務経歴書",
        occupation: null,
        date: "2024-01-15",
        lastName: "鈴木",
        firstName: "次郎",
        summary: "要約",
        workingConditions: { availableDays: "", availableFrom: "", workStyle: "", nearestStation: "", desiredRate: "" },
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-02T00:00:00.000Z",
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
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        vi.spyOn(useResumeStore.getState(), "updateResumeFromServer");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setEntryErrors");
        vi.spyOn(useResumeStore.getState(), "clearEntryErrors");
    });

    it("成功時はエントリエラーをクリアし、ストアを更新し、通知は表示しないこと", async () => {
        useResumeStore.getState().setResume({ ...mockResume, resumeName: "更新前職務経歴書" });
        const mockResponse = createApiResponse(mockResume, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useUpdateResumeBasic("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                resumeName: "更新後職務経歴書",
                date: "2024-01-15",
                lastName: "鈴木",
                firstName: "次郎",
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1/basic",
            method: "PUT",
            body: {
                resumeName: "更新後職務経歴書",
                date: "2024-01-15",
                lastName: "鈴木",
                firstName: "次郎",
            },
            accept: DEFAULT_ACCEPT,
        });

        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, BASIC_INFO_ENTRY_ID);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, BASIC_INFO_ENTRY_ID);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            resumeName: mockResume.resumeName,
            date: mockResume.date,
            lastName: mockResume.lastName,
            firstName: mockResume.firstName,
            updatedAt: mockResume.updatedAt,
        });
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(BASIC_INFO_ENTRY_ID);
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        const mockErrorResponse: ErrorResponse = {
            message: "入力内容に誤りがあります",
            errors: {
                resumeName: ["入力してください。"],
            },
        };
        const mockError = new ApiError(400, mockErrorResponse, new Headers());

        vi.mocked(protectedFetch).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useUpdateResumeBasic("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                resumeName: "",
                date: "2024-01-15",
                lastName: "鈴木",
                firstName: "次郎",
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(1);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledWith(BASIC_INFO_ENTRY_ID);

        expect(useResumeStore.getState().setEntryErrors).toHaveBeenCalledWith(
            BASIC_INFO_ENTRY_ID,
            mockErrorResponse.errors,
        );

        expect(useResumeStore.getState().updateResumeFromServer).not.toHaveBeenCalled();
        expect(useResumeStore.getState().removeDirtyEntryId).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    describe("ほかのエントリーの未保存", () => {
        const sentPayload = {
            resumeName: "更新後職務経歴書",
            date: "2024-01-15",
            lastName: "鈴木",
            firstName: "次郎",
        };

        it("基本情報を保存しても、ほかのエントリーが未保存なら未保存の変更が残ること", async () => {
            useResumeStore.getState().setResume(mockResume);
            useResumeStore.getState().updateResume(sentPayload);
            useResumeStore.getState().addDirtyEntryId("career-1");
            vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(mockResume, 200));

            const { result } = renderHook(() => useUpdateResumeBasic("resume-1"), { wrapper });
            act(() => {
                result.current.mutate(sentPayload);
            });
            await waitFor(() => expect(result.current.isSuccess).toBe(true));

            const state = useResumeStore.getState();
            expect(state.dirtyEntryIds.has(BASIC_INFO_ENTRY_ID)).toBe(false);
            expect(state.isDirty).toBe(true);

            act(() => useResumeStore.getState().removeDirtyEntryId("career-1"));
            expect(useResumeStore.getState().isDirty).toBe(false);
        });
    });

    it("保存中に打った文字は、保存が終わったあとも欄に残り、未保存の変更として扱われること", async () => {
        useResumeStore.getState().setResume(mockResume);
        useResumeStore.getState().addDirtyEntryId(BASIC_INFO_ENTRY_ID);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedFetch).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useUpdateResumeBasic("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                resumeName: mockResume.resumeName,
                date: mockResume.date,
                lastName: mockResume.lastName ?? "",
                firstName: mockResume.firstName ?? "",
            });
        });
        await waitFor(() => expect(protectedFetch).toHaveBeenCalled());

        act(() => {
            useResumeStore.getState().updateResume({ lastName: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({ status: 200, data: { ...mockResume, updatedAt: "2024-02-10T00:00:00.000Z" } });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, isDirty } = useResumeStore.getState();
        expect(resume?.lastName).toBe("保存中に打った文字");
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(dirtyEntryIds.has(BASIC_INFO_ENTRY_ID)).toBe(true);
        expect(isDirty).toBe(true);
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });
});
