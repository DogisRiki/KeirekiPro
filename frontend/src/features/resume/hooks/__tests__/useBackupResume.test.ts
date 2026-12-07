import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// ファイルを保存させる処理のモック
const mockSaveFile = vi.hoisted(() => vi.fn());
vi.mock("@/lib/saveFile", () => ({
    saveFile: mockSaveFile,
}));

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { QueryClientProvider } from "@tanstack/react-query";
import { act, renderHook, waitFor } from "@testing-library/react";
import { createElement, type ReactNode } from "react";

import { RESUME_NOT_FOUND_MESSAGE, useBackupResume } from "@/features/resume";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, createTestQueryClient, readRequest, resetStoresAndMocks } from "@/test";

/** ヘッダ Content-Disposition を付けたバックアップの答え */
const backupResponse = (contentDisposition?: string) => ({
    ...createApiResponse(new Blob(['{"test":"ok"}'], { type: "application/json" })),
    headers: new Headers(contentDisposition === undefined ? {} : { "Content-Disposition": contentDisposition }),
});

describe("useBackupResume", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        mockSaveFile.mockReset();
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
    });

    it("Accept を今と同じ値で送り、本文を Blob で受け取ること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(backupResponse());

        const { result } = renderHook(() => useBackupResume(), { wrapper });

        act(() => {
            result.current.mutate("resume-1");
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1/backup",
            method: "GET",
            body: undefined,
            accept: "application/json",
        });
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ responseType: "blob" });
    });

    it("ヘッダの名前で保存させること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(
            backupResponse("attachment; filename*=UTF-8''%E8%81%B7%E5%8B%99%E7%B5%8C%E6%AD%B4%E6%9B%B8_backup.json"),
        );

        const { result } = renderHook(() => useBackupResume(), { wrapper });

        act(() => {
            result.current.mutate("resume-1");
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalled();
        expect(mockSaveFile).toHaveBeenCalledWith(expect.any(Blob), "職務経歴書_backup.json");
    });

    it("ヘッダが無ければ既定の名前で保存させること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(backupResponse());

        const { result } = renderHook(() => useBackupResume(), { wrapper });

        act(() => {
            result.current.mutate("resume-1");
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(mockSaveFile).toHaveBeenCalledWith(expect.any(Blob), "resume_backup.json");
    });

    it("バックアップが失敗した場合、isErrorがtrueになること", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(0, undefined, new Headers()));

        const { result } = renderHook(() => useBackupResume(), { wrapper });

        act(() => {
            result.current.mutate("resume-1");
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        expect(mockSaveFile).not.toHaveBeenCalled();
    });

    it("職務経歴書不存在404の場合、一覧を取り直すこと", async () => {
        const queryClient = createTestQueryClient();
        const refetchQueries = vi.spyOn(queryClient, "refetchQueries").mockResolvedValue();
        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: RESUME_NOT_FOUND_MESSAGE, errors: {} }, new Headers()),
        );

        const { result } = renderHook(() => useBackupResume(), {
            wrapper: ({ children }: { children: ReactNode }) =>
                createElement(QueryClientProvider, { client: queryClient }, children),
        });

        act(() => {
            result.current.mutate("resume-1");
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        expect(refetchQueries).toHaveBeenCalledWith({ queryKey: ["getResumeList"], type: "active" });
        expect(mockSaveFile).not.toHaveBeenCalled();
    });
});
