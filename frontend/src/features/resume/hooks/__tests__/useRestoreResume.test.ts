import { vi } from "vitest";

import type * as Paths from "@/config/paths";
import type * as ApiClient from "@/lib/apiClient";

const mockNavigate = vi.hoisted(() => vi.fn());
vi.mock("react-router", () => ({
    useNavigate: () => mockNavigate,
}));

// 移る先の経歴書の編集の画面のパスだけを差し替え、ほかの画面のパスは元のまま使う
vi.mock("@/config/paths", async (importOriginal) => {
    const original = await importOriginal<typeof Paths>();
    return {
        ...original,
        paths: {
            ...original.paths,
            resume: {
                ...original.paths.resume,
                edit: "/resumes/:id/edit",
            },
        },
    };
});

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import { useRestoreResume } from "@/features/resume";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useRestoreResume", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockNavigate.mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");
    });

    it("リストアが成功した場合、clearErrors・通知・遷移が正しく行われること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ id: "resume-1" }, 201));

        const backup = {
            version: "1.0",
            exportedAt: "2024-01-01T00:00:00Z",
            resume: { resumeName: "テスト職務経歴書" },
        };
        const file = new File([JSON.stringify(backup)], "resume_backup.json", { type: "application/json" });

        const { result } = renderHook(() => useRestoreResume(), { wrapper });

        act(() => {
            result.current.mutate(file);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/restore",
            method: "POST",
            body: backup,
            accept: DEFAULT_ACCEPT,
        });

        // onMutateとonSuccessの両方で呼ばれる
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalled();

        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "職務経歴書をリストアしました。",
            "success",
        );

        expect(mockNavigate).toHaveBeenCalledWith("/resumes/resume-1/edit");
    });

    it("リストアが失敗した場合、isErrorがtrueになり、通知・遷移が行われないこと", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(0, undefined, new Headers()));

        const file = new File(['{"id":"resume-1"}'], "resume_backup.json", { type: "application/json" });

        const { result } = renderHook(() => useRestoreResume(), { wrapper });

        act(() => {
            result.current.mutate(file);
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
        expect(mockNavigate).not.toHaveBeenCalled();
    });
});
