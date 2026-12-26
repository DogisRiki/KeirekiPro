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

import { QueryClientProvider } from "@tanstack/react-query";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { ReactNode } from "react";

import { toastMessage } from "@/config/messages";
import { DEFAULT_RESUME_PDF_SETTINGS, RESUME_NOT_FOUND_MESSAGE, useResumePdfPreview } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, type ApiResponse, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createTestQueryClient, readRequest, resetStoresAndMocks } from "@/test";

type Deferred = {
    promise: Promise<ApiResponse<Blob>>;
    resolve: (value: ApiResponse<Blob>) => void;
    reject: (reason: unknown) => void;
};

const createDeferred = (): Deferred => {
    let resolve!: Deferred["resolve"];
    let reject!: Deferred["reject"];
    const promise = new Promise<ApiResponse<Blob>>((res, rej) => {
        resolve = res;
        reject = rej;
    });
    return { promise, resolve, reject };
};

const pdfResponse = (content: string, contentDisposition?: string) => ({
    ...createApiResponse(new Blob([content], { type: "application/pdf" })),
    headers: new Headers(contentDisposition === undefined ? {} : { "Content-Disposition": contentDisposition }),
});

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

const changedSettings: PdfSettings = {
    ...DEFAULT_RESUME_PDF_SETTINGS,
    fontSizes: { ...DEFAULT_RESUME_PDF_SETTINGS.fontSizes, title: 20 },
};

const resumeNotFoundError = () => new ApiError(404, { message: RESUME_NOT_FOUND_MESSAGE, errors: {} }, new Headers());

type Fetch = (...args: Parameters<typeof protectedFetch>) => Promise<unknown>;

/** 設定の読み込みと保存を除く、PDF を作る要求 */
const post = vi.fn<Fetch>();
/** 設定の読み込みと保存の要求 */
const settingsFetch = vi.fn<Fetch>();

const sentSettings = () =>
    post.mock.calls.map(
        ([, options]) => (JSON.parse(String(options.body)) as { pdfSettings: PdfSettings }).pdfSettings,
    );

const savedSettings = () =>
    settingsFetch.mock.calls
        .filter(([, options]) => options.method === "PUT")
        .map(([, options]) => JSON.parse(String(options.body)) as PdfSettings);

const respondToSettings = (loaded: PdfSettings, save: () => Promise<unknown> = () => Promise.resolve()) =>
    settingsFetch.mockImplementation((_, options) =>
        options.method === "PUT" ? save() : Promise.resolve(createApiResponse(loaded)),
    );

describe("useResumePdfPreview", () => {
    let urlCount = 0;
    const createObjectURL = vi.fn(() => {
        urlCount += 1;
        return `blob:preview-${urlCount}`;
    });
    const revokeObjectURL = vi.fn();

    const renderPreviewHook = (onResumeNotFound?: () => void) => {
        const queryClient = createTestQueryClient();
        const refetchQueries = vi.spyOn(queryClient, "refetchQueries").mockResolvedValue();
        const wrapper = ({ children }: { children: ReactNode }) => (
            <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
        );
        const view = renderHook(() => useResumePdfPreview({ onResumeNotFound }), { wrapper });
        return { ...view, refetchQueries };
    };

    const openAndWait = async (result: { current: ReturnType<typeof useResumePdfPreview> }) => {
        act(() => {
            void result.current.openPreview("resume-1");
        });
        await waitFor(() => expect(result.current.open).toBe(true));
    };

    beforeEach(() => {
        resetStoresAndMocks([() => post.mockReset(), () => settingsFetch.mockReset(), () => mockSaveFile.mockReset()]);
        vi.mocked(protectedFetch).mockImplementation(((...args: Parameters<Fetch>) =>
            args[0].endsWith("/pdf-settings") ? settingsFetch(...args) : post(...args)) as typeof protectedFetch);
        respondToSettings(DEFAULT_RESUME_PDF_SETTINGS);
        urlCount = 0;
        createObjectURL.mockClear();
        revokeObjectURL.mockClear();
        URL.createObjectURL = createObjectURL;
        URL.revokeObjectURL = revokeObjectURL;
    });

    it("プレビューを開くと、初期設定でインライン表示のPDFを生成して開くこと", async () => {
        post.mockResolvedValue(pdfResponse("pdf-1"));
        const { result } = renderPreviewHook();

        await openAndWait(result);

        expect(post).toHaveBeenCalledOnce();
        expect(readRequest(post)).toEqual({
            url: "/api/resumes/resume-1/export",
            method: "POST",
            body: { format: "pdf", disposition: "inline", pdfSettings: DEFAULT_RESUME_PDF_SETTINGS },
            accept: "application/pdf, application/json",
        });
        expect(post.mock.calls[0]?.[1]).toMatchObject({ responseType: "blob", signal: expect.any(AbortSignal) });
        expect(result.current.previewUrl).toBe("blob:preview-1");
    });

    it("開いた直後に、同じ設定で生成し直さないこと", async () => {
        post.mockResolvedValue(pdfResponse("pdf-1"));
        const { result } = renderPreviewHook();

        await openAndWait(result);
        await act(() => sleep(700));

        expect(post).toHaveBeenCalledOnce();
    });

    describe("プレビューを作っている間に、続けて設定を変えたとき", () => {
        const lastSettings: PdfSettings = {
            ...DEFAULT_RESUME_PDF_SETTINGS,
            fontSizes: { ...DEFAULT_RESUME_PDF_SETTINGS.fontSizes, title: 24 },
        };

        /** プレビューを開き、1つ目の作り直しが終わらないうちに、設定を2回変えて作り直しを求める */
        const changeTwiceWhileGenerating = async () => {
            post.mockResolvedValueOnce(pdfResponse("pdf-1"));
            const view = renderPreviewHook();
            await openAndWait(view.result);

            const older = createDeferred();
            const newer = createDeferred();
            post.mockReturnValueOnce(older.promise).mockReturnValueOnce(newer.promise);
            act(() => {
                view.result.current.refresh();
            });
            for (const settings of [changedSettings, lastSettings]) {
                act(() => {
                    view.result.current.updateSettings(settings);
                });
                act(() => {
                    view.result.current.refresh();
                });
            }
            await act(() => sleep(0));
            return { ...view, older, newer };
        };

        it("作り終えてから最後の設定だけを求め、最後の設定の結果だけを反映すること", async () => {
            const { result, older, newer } = await changeTwiceWhileGenerating();
            expect(post).toHaveBeenCalledTimes(2);

            await act(async () => {
                older.resolve(pdfResponse("older"));
                await older.promise;
            });
            await waitFor(() => expect(post).toHaveBeenCalledTimes(3));
            expect(sentSettings()[2]).toEqual(lastSettings);
            expect(result.current.previewUrl).toBe("blob:preview-1");

            await act(async () => {
                newer.resolve(pdfResponse("newer"));
                await newer.promise;
            });
            await waitFor(() => expect(result.current.previewUrl).toBe("blob:preview-2"));
            expect(createObjectURL).toHaveBeenCalledTimes(2);
            expect(post).toHaveBeenCalledTimes(3);
            expect(result.current.open).toBe(true);
        });

        it("先の生成が失敗しても、プレビューを閉じずに最後の設定の結果を反映すること", async () => {
            const { result, older, newer } = await changeTwiceWhileGenerating();

            await act(async () => {
                older.reject(new ApiError(400, { message: "PDFを作成できませんでした。", errors: {} }, new Headers()));
                await sleep(0);
            });
            await waitFor(() => expect(post).toHaveBeenCalledTimes(3));
            expect(result.current.open).toBe(true);

            await act(async () => {
                newer.resolve(pdfResponse("newer"));
                await newer.promise;
            });
            await waitFor(() => expect(result.current.previewUrl).toBe("blob:preview-2"));
            expect(sentSettings()[2]).toEqual(lastSettings);
        });

        it("閉じたときは、作っている要求を取り消し、最後の設定を求めないこと", async () => {
            const { result, older } = await changeTwiceWhileGenerating();

            act(() => {
                result.current.close();
            });
            expect(post.mock.calls[1]?.[1].signal?.aborted).toBe(true);
            await act(async () => {
                older.resolve(pdfResponse("older"));
                await sleep(0);
            });

            expect(post).toHaveBeenCalledTimes(2);
            expect(result.current.open).toBe(false);
            expect(result.current.previewUrl).toBeNull();
        });
    });

    it("キャンセルされたリクエストはエラーとして扱わず、プレビューを閉じないこと", async () => {
        post.mockResolvedValueOnce(pdfResponse("pdf-1"));
        const onResumeNotFound = vi.fn();
        const { result } = renderPreviewHook(onResumeNotFound);
        await openAndWait(result);

        post.mockRejectedValueOnce(new DOMException("The operation was aborted.", "AbortError"));
        await act(async () => {
            result.current.refresh();
            await sleep(0);
        });

        expect(result.current.open).toBe(true);
        expect(result.current.previewUrl).toBe("blob:preview-1");
        expect(onResumeNotFound).not.toHaveBeenCalled();
    });

    it("職務経歴書が見つからないときは、一覧を再取得して呼び出し元に知らせ、プレビューを閉じること", async () => {
        post.mockRejectedValueOnce(resumeNotFoundError());
        const onResumeNotFound = vi.fn();
        const { result, refetchQueries } = renderPreviewHook(onResumeNotFound);

        act(() => {
            void result.current.openPreview("resume-1");
        });

        await waitFor(() => expect(onResumeNotFound).toHaveBeenCalledOnce());
        expect(onResumeNotFound).toHaveBeenCalledWith({ message: RESUME_NOT_FOUND_MESSAGE, errors: {} });
        expect(refetchQueries).toHaveBeenCalledWith({ queryKey: ["getResumeList"], type: "active" });
        expect(result.current.open).toBe(false);
        expect(result.current.previewUrl).toBeNull();
    });

    it("それ以外のエラーでは、呼び出し元に知らせずにプレビューを閉じること", async () => {
        post.mockResolvedValueOnce(pdfResponse("pdf-1"));
        const onResumeNotFound = vi.fn();
        const { result, refetchQueries } = renderPreviewHook(onResumeNotFound);
        await openAndWait(result);

        post.mockRejectedValueOnce(new ApiError(500, { message: "サーバーエラー", errors: {} }, new Headers()));
        act(() => {
            result.current.refresh();
        });

        await waitFor(() => expect(result.current.open).toBe(false));
        expect(onResumeNotFound).not.toHaveBeenCalled();
        expect(refetchQueries).not.toHaveBeenCalled();
        expect(result.current.previewUrl).toBeNull();
    });

    it("設定を変えると、500ms待ってから新しい設定で生成し直すこと", async () => {
        post.mockResolvedValue(pdfResponse("pdf"));
        const { result } = renderPreviewHook();
        await openAndWait(result);

        act(() => {
            result.current.updateSettings(changedSettings);
        });
        await act(() => sleep(300));
        expect(post).toHaveBeenCalledOnce();

        await waitFor(() => expect(post).toHaveBeenCalledTimes(2));
        expect(sentSettings()[1]).toEqual(changedSettings);
    });

    it("同じ内容の設定を渡しても、生成し直さないこと", async () => {
        post.mockResolvedValue(pdfResponse("pdf"));
        const { result } = renderPreviewHook();
        await openAndWait(result);

        act(() => {
            result.current.updateSettings({ ...DEFAULT_RESUME_PDF_SETTINGS });
        });
        await act(() => sleep(700));

        expect(post).toHaveBeenCalledOnce();
    });

    it("設定を初期値に戻すと、待たずに初期設定で生成し直すこと", async () => {
        post.mockResolvedValue(pdfResponse("pdf"));
        const { result } = renderPreviewHook();
        await openAndWait(result);

        act(() => {
            result.current.updateSettings(changedSettings);
        });
        await act(() => sleep(100));
        act(() => {
            result.current.resetSettings();
        });

        await waitFor(() => expect(post).toHaveBeenCalledTimes(2), { timeout: 200 });
        expect(sentSettings()[1]).toEqual(DEFAULT_RESUME_PDF_SETTINGS);

        // 取り消した変更の分を、後から生成しないこと
        await act(() => sleep(700));
        expect(post).toHaveBeenCalledTimes(2);
    });

    it("待っている間に閉じたときは、生成し直さないこと", async () => {
        post.mockResolvedValue(pdfResponse("pdf"));
        const { result } = renderPreviewHook();
        await openAndWait(result);

        act(() => {
            result.current.updateSettings(changedSettings);
        });
        act(() => {
            result.current.close();
        });
        await act(() => sleep(700));

        expect(post).toHaveBeenCalledOnce();
    });

    describe("待つ時間(偽の時計)", () => {
        const otherSettings: PdfSettings = {
            ...DEFAULT_RESUME_PDF_SETTINGS,
            fontSizes: { ...DEFAULT_RESUME_PDF_SETTINGS.fontSizes, title: 24 },
        };

        /** 偽の時計を進め、進めた間に始まった処理を終わらせる */
        const advance = async (ms: number) => {
            await act(async () => {
                await vi.advanceTimersByTimeAsync(ms);
            });
        };

        const openWithFakeTimers = async () => {
            post.mockResolvedValue(pdfResponse("pdf"));
            const view = renderPreviewHook();
            await openAndWait(view.result);
            vi.useFakeTimers();
            return view;
        };

        afterEach(() => {
            vi.useRealTimers();
        });

        it("500ミリ秒止まってから作り直す", async () => {
            const { result } = await openWithFakeTimers();

            act(() => {
                result.current.updateSettings(changedSettings);
            });
            await advance(499);
            expect(post).toHaveBeenCalledOnce();

            await advance(1);
            expect(post).toHaveBeenCalledTimes(2);
            expect(sentSettings()[1]).toEqual(changedSettings);

            // 待つ間に設定を変えると待ち直し、最後の設定で1回だけ作り直す
            act(() => {
                result.current.updateSettings(otherSettings);
            });
            await advance(300);
            act(() => {
                result.current.updateSettings(changedSettings);
            });
            await advance(499);
            expect(post).toHaveBeenCalledTimes(2);

            await advance(1);
            expect(post).toHaveBeenCalledTimes(3);
            expect(sentSettings()[2]).toEqual(changedSettings);

            await advance(2000);
            expect(post).toHaveBeenCalledTimes(3);
        });

        it("作り直しと元に戻す操作と閉じる操作で待ちを取り消す", async () => {
            const { result } = await openWithFakeTimers();

            // 作り直し: 待たずに今の設定で作り直し、待っていた分は作り直さない
            act(() => {
                result.current.updateSettings(changedSettings);
            });
            await advance(100);
            act(() => {
                result.current.refresh();
            });
            await advance(0);
            expect(post).toHaveBeenCalledTimes(2);
            expect(sentSettings()[1]).toEqual(changedSettings);
            await advance(2000);
            expect(post).toHaveBeenCalledTimes(2);

            // 元に戻す操作: 待たずに初期設定で作り直し、待っていた分は作り直さない
            act(() => {
                result.current.updateSettings(otherSettings);
            });
            await advance(100);
            act(() => {
                result.current.resetSettings();
            });
            await advance(0);
            expect(post).toHaveBeenCalledTimes(3);
            expect(sentSettings()[2]).toEqual(DEFAULT_RESUME_PDF_SETTINGS);
            await advance(2000);
            expect(post).toHaveBeenCalledTimes(3);

            // 閉じる操作: 待っていた分は作り直さない
            act(() => {
                result.current.updateSettings(changedSettings);
            });
            await advance(100);
            act(() => {
                result.current.close();
            });
            await advance(2000);
            expect(post).toHaveBeenCalledTimes(3);
        });
    });

    it("新しいプレビューを出したときと閉じたときに、前のプレビューのURLを片付けること", async () => {
        post.mockResolvedValue(pdfResponse("pdf"));
        const { result } = renderPreviewHook();
        await openAndWait(result);
        expect(revokeObjectURL).not.toHaveBeenCalled();

        act(() => {
            result.current.refresh();
        });
        await waitFor(() => expect(result.current.previewUrl).toBe("blob:preview-2"));
        expect(revokeObjectURL).toHaveBeenCalledWith("blob:preview-1");

        act(() => {
            result.current.close();
        });
        expect(revokeObjectURL).toHaveBeenCalledWith("blob:preview-2");
        expect(result.current.previewUrl).toBeNull();
        expect(result.current.open).toBe(false);
    });

    it("アンマウントしたときに、表示中のプレビューのURLを片付けること", async () => {
        post.mockResolvedValue(pdfResponse("pdf"));
        const { result, unmount } = renderPreviewHook();
        await openAndWait(result);

        unmount();

        expect(revokeObjectURL).toHaveBeenCalledWith("blob:preview-1");
    });

    it("生成している間だけ、生成中の状態になること", async () => {
        const pending = createDeferred();
        post.mockReturnValueOnce(pending.promise);
        const { result } = renderPreviewHook();

        expect(result.current.isPending).toBe(false);
        act(() => {
            void result.current.openPreview("resume-1");
        });
        await waitFor(() => expect(result.current.isPending).toBe(true));

        await act(async () => {
            pending.resolve(pdfResponse("pdf"));
            await pending.promise;
        });
        await waitFor(() => expect(result.current.isPending).toBe(false));
    });

    describe("設定の読み込みと保存", () => {
        const loadedSettings: PdfSettings = {
            ...DEFAULT_RESUME_PDF_SETTINGS,
            layout: "compact",
            companyPageBreak: false,
            fontFamily: "NotoSerifJP",
        };
        const notification = () => useNotificationStore.getState().message;

        beforeEach(() => {
            post.mockResolvedValue(pdfResponse("pdf"));
        });

        it("保存されている設定でプレビューを作り、その設定を保存し直さないこと", async () => {
            respondToSettings(loadedSettings);
            const { result } = renderPreviewHook();

            await openAndWait(result);
            await act(() => sleep(700));

            expect(settingsFetch.mock.calls[0][0]).toBe("/api/resumes/resume-1/pdf-settings");
            expect(sentSettings()).toEqual([loadedSettings]);
            expect(result.current.settings).toEqual(loadedSettings);
            expect(savedSettings()).toEqual([]);
        });

        it("続けて変えた設定は、500ミリ秒止まってから最後の設定だけを1回保存すること", async () => {
            const { result } = renderPreviewHook();
            await openAndWait(result);

            act(() => result.current.updateSettings(changedSettings));
            act(() => result.current.updateSettings(loadedSettings));
            expect(savedSettings()).toEqual([]);

            await waitFor(() => expect(savedSettings()).toEqual([loadedSettings]));
            await act(() => sleep(700));
            expect(savedSettings()).toHaveLength(1);
        });

        it("待っている間に元の設定に戻したときは、保存しないこと", async () => {
            const { result } = renderPreviewHook();
            await openAndWait(result);

            act(() => result.current.updateSettings(changedSettings));
            act(() => result.current.updateSettings(DEFAULT_RESUME_PDF_SETTINGS));
            await act(() => sleep(700));

            expect(savedSettings()).toEqual([]);
        });

        it("設定を初期値に戻すと、初期値を保存すること", async () => {
            respondToSettings(loadedSettings);
            const { result } = renderPreviewHook();
            await openAndWait(result);

            act(() => result.current.resetSettings());

            await waitFor(() => expect(savedSettings()).toEqual([DEFAULT_RESUME_PDF_SETTINGS]));
        });

        it("待っている間に閉じたか画面を離れたときは、待たずに保存すること", async () => {
            const { result, unmount } = renderPreviewHook();
            await openAndWait(result);
            act(() => result.current.updateSettings(changedSettings));
            act(() => result.current.close());
            await act(() => sleep(0));
            expect(savedSettings()).toEqual([changedSettings]);

            await openAndWait(result);
            act(() => result.current.updateSettings(loadedSettings));
            unmount();
            await sleep(0);
            expect(savedSettings()).toEqual([changedSettings, loadedSettings]);
        });

        it("保存が終わる前に開き直したときは、保存が終わってから設定を読み込むこと", async () => {
            const saving = createDeferred();
            respondToSettings(DEFAULT_RESUME_PDF_SETTINGS, () => saving.promise);
            const { result } = renderPreviewHook();
            await openAndWait(result);
            act(() => result.current.updateSettings(changedSettings));

            act(() => {
                void result.current.openPreview("resume-1");
            });
            await act(() => sleep(0));
            expect(settingsFetch.mock.calls.map(([, { method }]) => method)).toEqual(["GET", "PUT"]);

            saving.resolve(pdfResponse(""));
            await waitFor(() =>
                expect(settingsFetch.mock.calls.map(([, { method }]) => method)).toEqual(["GET", "PUT", "GET"]),
            );
        });

        it("保存に失敗したときは、プレビューを閉じずに知らせ、別の設定に変えてすぐに戻しても保存し直すこと", async () => {
            respondToSettings(DEFAULT_RESUME_PDF_SETTINGS, () =>
                Promise.reject(new ApiError(0, undefined, new Headers())),
            );
            const { result } = renderPreviewHook();
            await openAndWait(result);

            act(() => result.current.updateSettings(changedSettings));
            await waitFor(() => expect(notification()).toBe(toastMessage.pdfSettingsSaveFailed));
            expect(result.current.open).toBe(true);
            expect(settingsFetch.mock.calls[1][1].skipErrorPage).toBe(true);

            respondToSettings(DEFAULT_RESUME_PDF_SETTINGS);
            act(() => result.current.updateSettings(DEFAULT_RESUME_PDF_SETTINGS));
            act(() => result.current.updateSettings(changedSettings));
            await waitFor(() => expect(savedSettings()).toEqual([changedSettings, changedSettings]));
        });

        it("職務経歴書が無くて保存できなかったときは、設定の保存の失敗としては知らせないこと", async () => {
            respondToSettings(DEFAULT_RESUME_PDF_SETTINGS, () => Promise.reject(resumeNotFoundError()));
            const { result } = renderPreviewHook();
            await openAndWait(result);

            act(() => result.current.updateSettings(changedSettings));
            await waitFor(() => expect(savedSettings()).toHaveLength(1));
            await act(() => sleep(0));

            expect(notification()).toBeNull();
        });

        it("設定を読み込めないときは、PDF を作らずに閉じ、職務経歴書が無いときだけ呼び出し元に知らせること", async () => {
            const onResumeNotFound = vi.fn();
            const { result } = renderPreviewHook(onResumeNotFound);

            settingsFetch.mockRejectedValueOnce(new ApiError(500, undefined, new Headers()));
            await act(() => result.current.openPreview("resume-1"));
            expect(onResumeNotFound).not.toHaveBeenCalled();

            settingsFetch.mockRejectedValueOnce(resumeNotFoundError());
            await act(() => result.current.openPreview("resume-1"));
            expect(onResumeNotFound).toHaveBeenCalledExactlyOnceWith({ message: RESUME_NOT_FOUND_MESSAGE, errors: {} });

            expect(post).not.toHaveBeenCalled();
            expect(result.current.open).toBe(false);
            expect(result.current.isPending).toBe(false);
        });

        it.each(["成功", "失敗"])(
            "設定の読み込み中に閉じたときは、読み込みが%sしてもプレビューを開かないこと",
            async (outcome) => {
                const loading = createDeferred();
                settingsFetch.mockReturnValueOnce(loading.promise);
                const onResumeNotFound = vi.fn();
                const { result } = renderPreviewHook(onResumeNotFound);
                act(() => {
                    void result.current.openPreview("resume-1");
                });
                await waitFor(() => expect(settingsFetch).toHaveBeenCalledOnce());

                act(() => result.current.close());
                expect(settingsFetch.mock.calls[0][1].signal?.aborted).toBe(true);
                if (outcome === "成功") loading.resolve(createApiResponse(loadedSettings) as never);
                else loading.reject(resumeNotFoundError());
                await act(() => sleep(0));

                expect(post).not.toHaveBeenCalled();
                expect(onResumeNotFound).not.toHaveBeenCalled();
                expect(result.current.open).toBe(false);
            },
        );
    });

    describe("PDF を保存させるとき", () => {
        it("今の設定で添付の PDF を求め、ヘッダの名前で保存させること", async () => {
            post.mockResolvedValueOnce(pdfResponse("pdf-1"));
            const { result } = renderPreviewHook();
            await openAndWait(result);

            post.mockResolvedValueOnce(pdfResponse("pdf-2", 'attachment; filename="職務経歴書.pdf"'));
            await act(async () => {
                await result.current.exportPdf();
            });

            expect(readRequest(post, 1)).toEqual({
                url: "/api/resumes/resume-1/export",
                method: "POST",
                body: { format: "pdf", disposition: "attachment", pdfSettings: DEFAULT_RESUME_PDF_SETTINGS },
                accept: "application/pdf, application/json",
            });
            expect(post.mock.calls[1]?.[1]).toMatchObject({ responseType: "blob" });
            expect(mockSaveFile).toHaveBeenCalledExactlyOnceWith(expect.any(Blob), "職務経歴書.pdf");
        });

        it("ヘッダが無ければ既定の名前で保存させること", async () => {
            post.mockResolvedValueOnce(pdfResponse("pdf-1"));
            const { result } = renderPreviewHook();
            await openAndWait(result);

            post.mockResolvedValueOnce(pdfResponse("pdf-2"));
            await act(async () => {
                await result.current.exportPdf();
            });

            expect(mockSaveFile).toHaveBeenCalledExactlyOnceWith(expect.any(Blob), "resume.pdf");
        });
    });
});
