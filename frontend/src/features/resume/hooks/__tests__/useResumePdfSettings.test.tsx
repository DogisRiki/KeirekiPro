import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import { toastMessage } from "@/config/messages";
import { DEFAULT_RESUME_PDF_SETTINGS, useExportResume, useResumePdfSettings } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiRequestInit } from "@/lib/apiClient";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequests, resetStoresAndMocks } from "@/test";

const savedSettings: PdfSettings = { ...DEFAULT_RESUME_PDF_SETTINGS, layout: "simple" };

const withTitleSize = (title: number): PdfSettings => ({
    ...savedSettings,
    fontSizes: { ...savedSettings.fontSizes, title },
});

let put: () => Promise<unknown>;

const savedTitleSizes = () =>
    readRequests(protectedFetch, "PUT").map(({ body }) => (body as PdfSettings).fontSizes.title);

const advance = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms));

const renderLoaded = async () => {
    const utils = renderHook(({ resumeId }) => useResumePdfSettings(resumeId), {
        wrapper: createQueryWrapper(),
        initialProps: { resumeId: "resume-1" },
    });
    await waitFor(() => expect(utils.result.current.isEditable).toBe(true));
    vi.useFakeTimers();
    return utils;
};

describe("useResumePdfSettings", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
        put = () => Promise.resolve(createApiResponse(undefined, 204));
        vi.mocked(protectedFetch).mockImplementation((_: string, options: ApiRequestInit) =>
            options.method === "PUT" ? put() : Promise.resolve(createApiResponse(savedSettings)),
        );
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    it("読み込みが終わるまでは null で、終わると保存した設定になること", async () => {
        const { result } = renderHook(() => useResumePdfSettings("resume-1"), { wrapper: createQueryWrapper() });
        expect(result.current).toMatchObject({ settings: null, isEditable: false });

        await waitFor(() => expect(result.current).toMatchObject({ settings: savedSettings, isEditable: true }));
    });

    it("読み込めなかったときは、初期値を返し、変更を保存しないこと", async () => {
        vi.mocked(protectedFetch).mockRejectedValue(new ApiError(500, undefined, new Headers()));
        const { result } = renderHook(() => useResumePdfSettings("resume-1"), { wrapper: createQueryWrapper() });
        await waitFor(() => expect(result.current.settings).toEqual(DEFAULT_RESUME_PDF_SETTINGS));
        expect(result.current.isEditable).toBe(false);
        vi.useFakeTimers();

        act(() => result.current.updateSettings(withTitleSize(20)));
        await advance(1000);

        expect(result.current.settings).toEqual(DEFAULT_RESUME_PDF_SETTINGS);
        expect(readRequests(protectedFetch, "PUT")).toEqual([]);
    });

    it("変更はすぐに反映し、最後の変更から500ミリ秒後に、最後の設定だけを保存すること", async () => {
        const { result } = await renderLoaded();

        act(() => result.current.updateSettings(withTitleSize(20)));
        await advance(499);
        act(() => result.current.updateSettings(withTitleSize(22.3)));
        expect(result.current.settings).toEqual(withTitleSize(22.3));
        await advance(499);
        expect(savedTitleSizes()).toEqual([]);

        await advance(1);
        expect(readRequests(protectedFetch, "PUT")).toMatchObject([
            { url: "/api/resumes/resume-1/pdf-settings", body: withTitleSize(22.5) },
        ]);
    });

    it("読み込みと保存に失敗しても、編集画面をエラーの画面に切り替えない指定で送ること", async () => {
        const { result } = await renderLoaded();
        act(() => result.current.updateSettings(withTitleSize(20)));
        await advance(500);

        expect(
            vi.mocked(protectedFetch).mock.calls.map(([, options]) => [options?.method, options?.skipErrorPage]),
        ).toEqual([
            ["GET", true],
            ["PUT", true],
        ]);
    });

    it("同じ設定に変更したときは、保存しないこと", async () => {
        const { result } = await renderLoaded();

        act(() => result.current.updateSettings(structuredClone(savedSettings)));
        await advance(1000);

        expect(savedTitleSizes()).toEqual([]);
    });

    it("前の保存が終わるまで、次の保存を送らないこと", async () => {
        let finishFirst!: () => void;
        put = () =>
            new Promise((resolve) => {
                finishFirst = () => resolve(createApiResponse(undefined, 204));
            });
        const { result } = await renderLoaded();
        act(() => result.current.updateSettings(withTitleSize(20)));
        await advance(500);
        put = () => Promise.resolve(createApiResponse(undefined, 204));

        act(() => result.current.updateSettings(withTitleSize(22)));
        await advance(500);
        expect(savedTitleSizes()).toEqual([20]);

        finishFirst();
        await advance(0);
        expect(savedTitleSizes()).toEqual([20, 22]);
    });

    it("保存できなかったときは通知し、次の変更は保存すること", async () => {
        put = () => Promise.reject(new ApiError(500, undefined, new Headers()));
        const { result } = await renderLoaded();
        act(() => result.current.updateSettings(withTitleSize(20)));
        await advance(500);
        expect(useNotificationStore.getState()).toMatchObject({
            message: toastMessage.pdfSettingsSaveFailed,
            type: "error",
        });

        put = () => Promise.resolve(createApiResponse(undefined, 204));
        act(() => result.current.updateSettings(withTitleSize(22)));
        await advance(500);
        expect(savedTitleSizes()).toEqual([20, 22]);
    });

    it("画面を離れたときは、待っている変更を、変更した職務経歴書にすぐに保存すること", async () => {
        const { result, unmount } = await renderLoaded();
        act(() => result.current.updateSettings(withTitleSize(20)));

        unmount();
        await advance(0);

        expect(readRequests(protectedFetch, "PUT")).toMatchObject([
            { url: "/api/resumes/resume-1/pdf-settings", body: withTitleSize(20) },
        ]);
    });

    it("保存が終わる前に画面を開き直したときは、保存が終わってから設定を読み込むこと", async () => {
        let finishSave!: () => void;
        put = () =>
            new Promise((resolve) => {
                finishSave = () => resolve(createApiResponse(undefined, 204));
            });
        const { result, unmount } = await renderLoaded();
        act(() => result.current.updateSettings(withTitleSize(20)));
        unmount();
        await advance(0);
        vi.mocked(protectedFetch).mockClear();

        renderHook(() => useResumePdfSettings("resume-1"), { wrapper: createQueryWrapper() });
        await advance(0);
        expect(protectedFetch).not.toHaveBeenCalled();

        finishSave();
        await advance(0);
        expect(readRequests(protectedFetch, "GET")).toHaveLength(1);
    });

    it("画面を離れたあとに一覧からエクスポートするときは、設定の保存が終わってから、保存した設定を読み込むこと", async () => {
        let finishSave!: () => void;
        put = () =>
            new Promise((resolve) => {
                finishSave = () => resolve(createApiResponse(undefined, 204));
            });
        const { result, unmount } = await renderLoaded();
        act(() => result.current.updateSettings(withTitleSize(20)));
        unmount();
        await advance(0);
        vi.mocked(protectedFetch).mockClear();
        const list = renderHook(() => useExportResume(), { wrapper: createQueryWrapper() });

        act(() => list.result.current.mutate({ resumeId: "resume-1", format: "pdf" }));
        await advance(0);
        expect(protectedFetch).not.toHaveBeenCalled();

        finishSave();
        await advance(0);
        expect(readRequests(protectedFetch, "GET")).toMatchObject([{ url: "/api/resumes/resume-1/pdf-settings" }]);
    });
});
