import type * as ReactRouter from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

const mockedNavigate = vi.hoisted(() => vi.fn());
vi.mock("react-router", async () => {
    const actual = await vi.importActual<typeof ReactRouter>("react-router");
    return {
        ...actual,
        useNavigate: () => mockedNavigate,
    };
});

import { act, renderHook, waitFor } from "@testing-library/react";

import { paths } from "@/config/paths";
import type { Resume } from "@/features/resume";
import { useCreateResume } from "@/features/resume";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useCreateResume", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockedNavigate.mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("成功時はエラーストアをクリアし、成功通知とリダイレクトが実行されること", async () => {
        const mockResume: Resume = {
            id: "new-resume-1",
            resumeName: "新規職務経歴書",
            occupation: null,
            date: "2024-01-01",
            lastName: null,
            firstName: null,
            summary: "要約",
            workingConditions: {
                availableDays: "",
                availableFrom: "",
                workStyle: "",
                nearestStation: "",
                desiredRate: "",
            },
            createdAt: "2024-01-01T00:00:00.000Z",
            updatedAt: "2024-01-01T00:00:00.000Z",
            careers: [],
            projects: [],
            certifications: [],
            portfolios: [],
            snsPlatforms: [],
            selfPromotions: [],
        };
        const mockResponse = createApiResponse(mockResume, 201);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useCreateResume(), { wrapper });

        act(() => {
            result.current.mutate({ resumeName: "新規職務経歴書" });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes",
            method: "POST",
            body: { resumeName: "新規職務経歴書" },
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "職務経歴書を作成しました。",
            "success",
        );
        expect(mockedNavigate).toHaveBeenCalledWith(paths.resume.edit.replace(":id", "new-resume-1"), {
            replace: true,
        });
    });

    it("replacesHistory が false のときは、作成を始めた画面を履歴に残して移ること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ id: "new-resume-1" }, 201));

        const { result } = renderHook(() => useCreateResume({ replacesHistory: false }), { wrapper });
        act(() => {
            result.current.mutate({ resumeName: "複製", resumeId: "resume-1" });
        });

        await waitFor(() =>
            expect(mockedNavigate).toHaveBeenCalledWith(paths.resume.edit.replace(":id", "new-resume-1"), {
                replace: false,
            }),
        );
    });
});
