import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

const mockSaveFile = vi.hoisted(() => vi.fn());
vi.mock("@/lib/saveFile", () => ({
    saveFile: mockSaveFile,
}));

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import { DEFAULT_RESUME_PDF_SETTINGS, RESUME_NOT_FOUND_MESSAGE, useExportResume } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, createQueryWrapper, readRequest, readRequests } from "@/test";

const pdfSettings: PdfSettings = { ...DEFAULT_RESUME_PDF_SETTINGS, layout: "compact" };

const variables = {
    pdf: { resumeId: "resume-1", format: "pdf", pdfSettings },
    markdown: { resumeId: "resume-1", format: "markdown" },
} as const;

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

    it("Markdown は GET で、本文を Blob で受け取ること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(exportResponse("test", "text/markdown"));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate(variables.markdown);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1/export",
            method: "GET",
            body: undefined,
            accept: "text/markdown, application/json",
        });
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ responseType: "blob" });
    });

    it("PDF は、渡した設定で、保存するファイルとして作らせること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(exportResponse("test", "application/pdf"));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate(variables.pdf);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(protectedFetch).toHaveBeenCalledTimes(1);
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1/export",
            method: "POST",
            body: { format: "pdf", disposition: "attachment", pdfSettings },
            accept: "application/pdf, application/json",
        });
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ responseType: "blob" });
    });

    it("PDF の設定を渡さないときは、保存した設定を読み込んで使うこと", async () => {
        vi.mocked(protectedFetch)
            .mockResolvedValueOnce(createApiResponse(pdfSettings))
            .mockResolvedValueOnce(exportResponse("test", "application/pdf"));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate({ resumeId: "resume-1", format: "pdf" });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequests(protectedFetch, "GET").map(({ url }) => url)).toEqual([
            "/api/resumes/resume-1/pdf-settings",
        ]);
        expect(readRequests(protectedFetch, "POST")).toMatchObject([{ body: { pdfSettings } }]);
    });

    it.each([
        { format: "pdf", contentDisposition: 'attachment; filename="職務経歴書.pdf"', fileName: "職務経歴書.pdf" },
        { format: "markdown", contentDisposition: 'attachment; filename="職務経歴書.md"', fileName: "職務経歴書.md" },
    ] as const)("$format はヘッダの名前で保存させること", async ({ format, contentDisposition, fileName }) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(exportResponse("test", "application/pdf", contentDisposition));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate(variables[format]);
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
            result.current.mutate(variables[format]);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(mockSaveFile).toHaveBeenCalledWith(expect.any(Blob), fileName);
    });

    it("エクスポートが失敗した場合、isErrorがtrueになること", async () => {
        vi.mocked(protectedFetch).mockRejectedValueOnce(new ApiError(0, undefined, new Headers()));

        const { result } = renderHook(() => useExportResume(), { wrapper });

        act(() => {
            result.current.mutate(variables.pdf);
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
