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

import { act, renderHook, waitFor } from "@testing-library/react";

import { RESUME_NOT_FOUND_MESSAGE, useExportResume } from "@/features/resume";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, createQueryWrapper, readRequest } from "@/test";

/** ヘッダ Content-Disposition を付けた書き出しの答え */
const exportResponse = (content: string, type: string, contentDisposition?: string) => ({
    ...createApiResponse(new Blob([content], { type })),
    headers: new Headers(contentDisposition === undefined ? {} : { "Content-Disposition": contentDisposition }),
});

describe("useExportResume", () => {
    const wrapper = createQueryWrapper();

    beforeEach(() => {
        vi.mocked(protectedFetch).mockReset();
        mockSaveFile.mockReset();
    });

    it.each([
        { format: "pdf", accept: "application/pdf, application/json" },
        { format: "markdown", accept: "text/markdown, application/json" },
    ] as const)("$format の Accept を今と同じ値で送り、本文を Blob で受け取ること", async ({ format, accept }) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(exportResponse("test", "application/octet-stream"));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate({ resumeId: "resume-1", format });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1/export",
            method: "GET",
            body: undefined,
            accept,
        });
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ responseType: "blob" });
    });

    it.each([
        { format: "pdf", contentDisposition: 'attachment; filename="職務経歴書.pdf"', fileName: "職務経歴書.pdf" },
        { format: "markdown", contentDisposition: 'attachment; filename="職務経歴書.md"', fileName: "職務経歴書.md" },
    ] as const)("$format はヘッダの名前で保存させること", async ({ format, contentDisposition, fileName }) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(exportResponse("test", "application/pdf", contentDisposition));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate({ resumeId: "resume-1", format });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(mockSaveFile).toHaveBeenCalledWith(expect.any(Blob), fileName);
    });

    it.each([
        { format: "pdf", fileName: "resume.pdf" },
        { format: "markdown", fileName: "resume.md" },
    ] as const)("$format はヘッダが無ければ既定の名前で保存させること", async ({ format, fileName }) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(exportResponse("test", "application/pdf"));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate({ resumeId: "resume-1", format });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(mockSaveFile).toHaveBeenCalledWith(expect.any(Blob), fileName);
    });

    it("エクスポートが失敗した場合、isErrorがtrueになること", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(0, undefined, new Headers()));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate({ resumeId: "resume-1", format: "pdf" });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        expect(mockSaveFile).not.toHaveBeenCalled();
    });

    it("職務経歴書不存在404の場合、呼び出し元の不存在ハンドラーを実行すること", async () => {
        const onResumeNotFound = vi.fn();
        const errorBody = { message: RESUME_NOT_FOUND_MESSAGE, errors: {} };
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(404, errorBody, new Headers()));

        const { result } = renderHook(() => useExportResume({ onResumeNotFound }), { wrapper });

        act(() => {
            result.current.mutate({ resumeId: "resume-1", format: "markdown" });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        expect(onResumeNotFound).toHaveBeenCalledExactlyOnceWith(errorBody);
        expect(mockSaveFile).not.toHaveBeenCalled();
    });
});
