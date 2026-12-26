import { ThemeProvider } from "@mui/material";
import { LocalizationProvider } from "@mui/x-date-pickers";
import { AdapterDayjs } from "@mui/x-date-pickers/AdapterDayjs";
import { QueryClientProvider } from "@tanstack/react-query";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { createMemoryRouter } from "react-router";
import { RouterProvider } from "react-router/dom";
import { vi } from "vitest";

import type * as Debounce from "@/hooks/useDebounce";
import type * as ApiClient from "@/lib/apiClient";

const debounceMocks = vi.hoisted(() => ({
    cancel: vi.fn(),
}));

// 入力が止まるまで待つ処理のモック(待たずにすぐ動く)
vi.mock("@/hooks/useDebounce", async (importOriginal) => ({
    ...(await importOriginal<typeof Debounce>()),
    useDebouncedCallback: (callback: (...args: unknown[]) => void) =>
        Object.assign(
            vi.fn((...args: unknown[]) => callback(...args)),
            { cancel: debounceMocks.cancel },
        ),
}));

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

vi.mock("@/lib/saveFile", () => ({
    saveFile: vi.fn(),
}));

import { ErrorBanner } from "@/components/errors";
import { ProtectedLayout } from "@/components/layouts";
import { lightTheme } from "@/config/theme";
import type { Resume } from "@/features/resume";
import { DEFAULT_RESUME_PDF_SETTINGS, ResumeContainer, useGetResumeList, useResumeStore } from "@/features/resume";
import type { ApiRequestInit, ApiResponse } from "@/lib/apiClient";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { saveFile } from "@/lib/saveFile";
import { useUserAuthStore } from "@/stores";
import { createApiResponse, createTestQueryClient, readRequests, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

import { cloneResume, emptyTechStack, resumeSummaries } from "./resumeTestData";

/** 保存のときの名前をヘッダで返す */
const pdfResponse = (): ApiResponse<Blob> => ({
    ...createApiResponse(new Blob(["pdf"], { type: "application/pdf" })),
    headers: new Headers({ "Content-Disposition": 'attachment; filename="resume.pdf"' }),
});

/**
 * 既定の答え: 職務経歴書と一覧と技術スタックを返し、基本情報と職務要約の更新は送った値で職務経歴書を返す。
 * 書き出しは、PDF(POST)と Markdown(GET)のファイルを返す
 */
const defaultFetch = (url: string, options: ApiRequestInit) => {
    if (url === "/api/resumes/resume-1/export") {
        return Promise.resolve(options.method === "POST" ? pdfResponse() : createApiResponse(new Blob(["exported"])));
    }
    if (url === "/api/resumes/resume-1/pdf-settings") {
        return Promise.resolve(createApiResponse(options.method === "GET" ? DEFAULT_RESUME_PDF_SETTINGS : undefined));
    }
    if (options.method === "GET") {
        if (url === "/api/resumes/resume-1") {
            return Promise.resolve(createApiResponse(cloneResume()));
        }
        if (url === "/api/resumes") {
            return Promise.resolve(createApiResponse({ resumes: resumeSummaries }));
        }
        if (url === "/api/tech-stacks") {
            return Promise.resolve(createApiResponse(emptyTechStack));
        }
        if (url === "/api/notices/unread-count") {
            return Promise.resolve(createApiResponse({ count: 0 }));
        }
        return Promise.resolve(createApiResponse(undefined));
    }
    if (options.method === "DELETE") {
        return Promise.resolve(createApiResponse(undefined, 204));
    }
    if (options.method === "PUT" && /^\/api\/resumes\/resume-1\/(basic|summary)$/.test(url)) {
        const payload = JSON.parse(options.body as string) as Partial<Resume>;
        return Promise.resolve(createApiResponse(cloneResume(payload)));
    }
    return Promise.resolve(createApiResponse(cloneResume()));
};

const renderEditor = () => {
    const queryClient = createTestQueryClient();
    const user = userEvent.setup();
    const router = createMemoryRouter(
        [
            { path: "/resume/:id", element: <ResumeContainer /> },
            { path: "/resume/list", element: <div>resume list destination</div> },
        ],
        { initialEntries: ["/resume/resume-1"] },
    );

    const utils = render(
        <QueryClientProvider client={queryClient}>
            <ThemeProvider theme={lightTheme}>
                <LocalizationProvider dateAdapter={AdapterDayjs}>
                    <RouterProvider router={router} />
                </LocalizationProvider>
            </ThemeProvider>
        </QueryClientProvider>,
    );

    return { user, queryClient, router, ...utils };
};

const ResumeListDestination = () => {
    useGetResumeList();
    return <div>resume list destination</div>;
};

const renderEditorWithProtectedLayout = () => {
    // ヘッダーのメニューはロールを読むので、ユーザーの値にロールを持たせる
    useUserAuthStore.setState({ user: { id: "user-1", roles: ["USER"] } as User, isAuthenticated: true });
    const queryClient = createTestQueryClient();
    const user = userEvent.setup();
    const router = createMemoryRouter(
        [
            {
                element: <ProtectedLayout />,
                children: [
                    { path: "/resume/:id", element: <ResumeContainer /> },
                    { path: "/resume/list", element: <ResumeListDestination /> },
                ],
            },
        ],
        { initialEntries: ["/resume/resume-1"] },
    );

    const utils = render(
        <QueryClientProvider client={queryClient}>
            <ThemeProvider theme={lightTheme}>
                <LocalizationProvider dateAdapter={AdapterDayjs}>
                    <ErrorBanner />
                    <RouterProvider router={router} />
                </LocalizationProvider>
            </ThemeProvider>
        </QueryClientProvider>,
    );

    return { user, queryClient, router, ...utils };
};

describe("resume editor", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        debounceMocks.cancel.mockClear();
        vi.mocked(saveFile).mockReset();
        URL.createObjectURL = vi.fn(() => "data:application/pdf;base64,JVBERi0=");
        URL.revokeObjectURL = vi.fn();
        vi.mocked(protectedFetch).mockReset();

        vi.mocked(protectedFetch).mockImplementation(defaultFetch);
    });

    it("詳細取得中は詳細領域のローディングを表示すること", () => {
        vi.mocked(protectedFetch).mockImplementation((url: string) => {
            if (url === "/api/resumes/resume-1") {
                return new Promise(() => {});
            }
            return Promise.resolve(createApiResponse(undefined));
        });

        renderEditor();

        expect(screen.getByRole("progressbar")).toBeVisible();
        expect(screen.queryByRole("tab", { name: "基本" })).not.toBeInTheDocument();
    });

    it("section tab切り替えで表示セクションとstoreを更新すること", async () => {
        const { user } = renderEditor();

        await screen.findByRole("tab", { name: "基本" });
        await user.click(screen.getByRole("tab", { name: "プロジェクト" }));

        expect(await screen.findByText("プロジェクト情報")).toBeInTheDocument();
        expect(screen.getByText("Project A")).toBeInTheDocument();
        expect(useResumeStore.getState().activeSection).toBe("project");
    });

    it("project entryを複製しコピーをactive entryにすること", async () => {
        // このファイルの自動保存は待たずに動くので、複製した直後の状態を確認できるように、作成の応答を返さない
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) =>
            options.method === "POST" ? new Promise(() => {}) : defaultFetch(url, options),
        );
        const { user } = renderEditor();

        await user.click(await screen.findByRole("tab", { name: "プロジェクト" }));
        await user.click(screen.getByRole("button", { name: "Project Aを複製" }));

        expect(await screen.findByText("Project A（コピー）")).toBeInTheDocument();
        const state = useResumeStore.getState();
        expect(state.resume?.projects).toHaveLength(2);
        expect(state.resume?.projects[0].name).toBe("Project A（コピー）");
        expect(state.activeEntryId).toBe(state.resume?.projects[0].id);
    }, 10000);

    it("entry deleteは一時IDを確認なしで消し既存IDはconfirm後に削除APIへ接続すること", async () => {
        const { user } = renderEditor();

        await user.click(await screen.findByRole("tab", { name: "プロジェクト" }));
        await user.click(screen.getByRole("button", { name: "新規追加" }));
        expect(await screen.findByText("新しいプロジェクト")).toBeInTheDocument();

        fireEvent.click(screen.getByRole("button", { name: "新しいプロジェクトを削除" }));
        expect(screen.queryByText("新しいプロジェクト")).not.toBeInTheDocument();
        expect(screen.queryByRole("dialog", { name: "削除確認" })).not.toBeInTheDocument();

        await user.click(screen.getByText("Project A"));
        fireEvent.click(screen.getByRole("button", { name: "Project Aを削除" }));
        fireEvent.click(within(screen.getByRole("dialog", { name: "削除確認" })).getByRole("button", { name: "はい" }));

        await waitFor(() =>
            expect(readRequests(protectedFetch, "DELETE")).toEqual([
                {
                    url: "/api/resumes/resume-1/projects/project-1",
                    method: "DELETE",
                    body: undefined,
                    accept: DEFAULT_ACCEPT,
                },
            ]),
        );
    }, 10000);

    it("入力の変更を、操作しなくても基本情報APIへ反映すること", async () => {
        const { user } = renderEditor();

        await screen.findByRole("textbox", { name: /姓/ });
        await user.clear(screen.getByRole("textbox", { name: /姓/ }));
        await user.type(screen.getByRole("textbox", { name: /姓/ }), "Suzuki");

        await waitFor(() =>
            expect(readRequests(protectedFetch, "PUT")).toContainEqual({
                url: "/api/resumes/resume-1/basic",
                method: "PUT",
                body: expect.objectContaining({ lastName: "Suzuki" }),
                accept: DEFAULT_ACCEPT,
            }),
        );
    });

    it("エクスポートに必要な項目から職務要約を開き、入力した内容を職務要約APIへ反映すること", async () => {
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) =>
            url === "/api/resumes/resume-1" && options.method === "GET"
                ? Promise.resolve(createApiResponse(cloneResume({ summary: "" })))
                : defaultFetch(url, options),
        );
        const { user } = renderEditor();

        await user.click(await screen.findByRole("button", { name: "職務要約を入力" }));

        expect(screen.getByRole("tab", { name: "職務要約" })).toHaveAttribute("aria-selected", "true");
        expect(screen.getByRole("heading", { name: "職務要約" })).toBeInTheDocument();
        const input = screen.getByRole("textbox", { name: /職務要約/ });
        expect(input).toHaveFocus();
        await user.type(input, "設計を担当");

        await waitFor(() =>
            expect(readRequests(protectedFetch, "PUT")).toContainEqual({
                url: "/api/resumes/resume-1/summary",
                method: "PUT",
                body: { summary: "設計を担当" },
                accept: DEFAULT_ACCEPT,
            }),
        );
        expect(screen.queryByRole("button", { name: "職務要約を入力" })).not.toBeInTheDocument();
    });

    it("export menuはPDFプレビューを開き、Markdownは直接ダウンロードすること", async () => {
        const { user } = renderEditor();

        await screen.findByRole("button", { name: "エクスポート" });
        await user.click(screen.getByRole("button", { name: "エクスポート" }));
        await user.click(screen.getByRole("menuitem", { name: /PDFでエクスポート/ }));

        await waitFor(() =>
            expect(readRequests(protectedFetch, "POST")).toContainEqual({
                url: "/api/resumes/resume-1/export",
                method: "POST",
                body: expect.objectContaining({
                    format: "pdf",
                    disposition: "inline",
                }),
                accept: "application/pdf, application/json",
            }),
        );
        expect(await screen.findByRole("dialog", { name: "PDFプレビュー" })).toBeInTheDocument();
        expect(screen.getByTitle("PDFプレビュー")).toHaveAttribute("src", expect.stringContaining("navpanes=0"));
        expect(screen.getByTitle("PDFプレビュー")).toHaveAttribute("src", expect.stringContaining("zoom=100"));
        expect(saveFile).not.toHaveBeenCalled();

        await user.click(
            within(screen.getByRole("dialog", { name: "PDFプレビュー" })).getByRole("button", { name: "エクスポート" }),
        );
        await waitFor(() =>
            expect(readRequests(protectedFetch, "POST")).toContainEqual({
                url: "/api/resumes/resume-1/export",
                method: "POST",
                body: expect.objectContaining({
                    format: "pdf",
                    disposition: "attachment",
                }),
                accept: "application/pdf, application/json",
            }),
        );
        await waitFor(() => expect(saveFile).toHaveBeenCalled());
        const pdfBlob = vi.mocked(saveFile).mock.calls[vi.mocked(saveFile).mock.calls.length - 1]?.[0] as Blob;
        expect(pdfBlob.type).toBe("application/pdf");
        expect(screen.getByRole("dialog", { name: "PDFプレビュー" })).toBeInTheDocument();
        await user.click(
            within(screen.getByRole("dialog", { name: "PDFプレビュー" })).getByRole("button", { name: "とじる" }),
        );
        await waitFor(() => expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument());

        await user.click(screen.getByRole("button", { name: "エクスポート" }));
        await user.click(await screen.findByRole("menuitem", { name: /Markdownでエクスポート/ }));

        await waitFor(() =>
            expect(readRequests(protectedFetch, "GET")).toContainEqual({
                url: "/api/resumes/resume-1/export",
                method: "GET",
                body: undefined,
                accept: "text/markdown, application/json",
            }),
        );
        await waitFor(() => expect(saveFile).toHaveBeenCalledTimes(2));
        const markdownBlob = vi.mocked(saveFile).mock.calls[vi.mocked(saveFile).mock.calls.length - 1]?.[0] as Blob;
        expect(markdownBlob.type).toBe("text/markdown");
    });

    it("PDFプレビューは初回PDFの取得完了後にだけモーダルを表示すること", async () => {
        let resolvePreviewRequest!: (response: ApiResponse<Blob>) => void;
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) =>
            url === "/api/resumes/resume-1/export"
                ? new Promise((resolve) => {
                      resolvePreviewRequest = resolve;
                  })
                : defaultFetch(url, options),
        );

        const { user } = renderEditor();

        await screen.findByRole("button", { name: "エクスポート" });
        await user.click(screen.getByRole("button", { name: "エクスポート" }));
        await user.click(screen.getByRole("menuitem", { name: /PDFでエクスポート/ }));

        expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument();

        await waitFor(() => expect(resolvePreviewRequest).toBeDefined());
        act(() => {
            resolvePreviewRequest(createApiResponse(new Blob(["pdf"], { type: "application/pdf" })));
        });

        expect(await screen.findByRole("dialog", { name: "PDFプレビュー" })).toBeInTheDocument();
    });

    it("PDFプレビューで表ヘッダー色を変更後に設定値リセットしてもモーダルを維持すること", async () => {
        const { user } = renderEditor();

        await screen.findByRole("button", { name: "エクスポート" });
        await user.click(screen.getByRole("button", { name: "エクスポート" }));
        await user.click(screen.getByRole("menuitem", { name: /PDFでエクスポート/ }));

        const dialog = await screen.findByRole("dialog", { name: "PDFプレビュー" });
        const colorCodeInput = within(dialog).getByLabelText("カラーコード");
        await user.clear(colorCodeInput);
        await user.type(colorCodeInput, "ff0000");
        await user.click(within(dialog).getByRole("button", { name: "設定値リセット" }));

        await waitFor(() => expect(colorCodeInput).toHaveValue("d9d9d9"));
        expect(screen.getByRole("dialog", { name: "PDFプレビュー" })).toBeInTheDocument();
    });

    it("詳細画面でMarkdownエクスポート対象が存在しない場合は一覧画面へ遷移すること", async () => {
        const { user } = renderEditorWithProtectedLayout();

        await screen.findByRole("button", { name: "エクスポート" });
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) =>
            url === "/api/resumes/resume-1/export"
                ? Promise.reject(
                      new ApiError(
                          404,
                          { message: "対象の職務経歴書データが存在しません。", errors: {} },
                          new Headers(),
                      ),
                  )
                : defaultFetch(url, options),
        );

        await user.click(screen.getByRole("button", { name: "エクスポート" }));
        await user.click(await screen.findByRole("menuitem", { name: /Markdownでエクスポート/ }));

        expect(await screen.findByText("resume list destination")).toBeInTheDocument();
        expect(await screen.findByText("対象の職務経歴書データが存在しません。")).toBeInTheDocument();
    });

    it("詳細画面でPDFプレビュー対象が存在しない場合は一覧画面へ遷移すること", async () => {
        let rejectPreviewRequest!: (error: unknown) => void;
        const { user } = renderEditorWithProtectedLayout();

        await screen.findByRole("button", { name: "エクスポート" });
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) =>
            url === "/api/resumes/resume-1/export"
                ? new Promise((_, reject) => {
                      rejectPreviewRequest = reject;
                  })
                : defaultFetch(url, options),
        );

        await user.click(screen.getByRole("button", { name: "エクスポート" }));
        await user.click(await screen.findByRole("menuitem", { name: /PDFでエクスポート/ }));

        expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument();

        await waitFor(() => expect(rejectPreviewRequest).toBeDefined());
        act(() => {
            rejectPreviewRequest(
                new ApiError(404, { message: "対象の職務経歴書データが存在しません。", errors: {} }, new Headers()),
            );
        });

        expect(await screen.findByText("resume list destination")).toBeInTheDocument();
        expect(await screen.findByText("対象の職務経歴書データが存在しません。")).toBeInTheDocument();
        expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument();
    });

    it("保存APIのfield errorを該当フォームへ表示すること", async () => {
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) =>
            options.method === "PUT"
                ? Promise.reject(
                      new ApiError(
                          400,
                          {
                              errors: {
                                  resumeName: ["職務経歴書名は50文字以内で入力してください。"],
                              },
                          },
                          new Headers(),
                      ),
                  )
                : defaultFetch(url, options),
        );

        const { user } = renderEditor();

        const resumeName = await screen.findByRole("textbox", { name: /職務経歴書名/ });
        await user.type(resumeName, "変更");

        expect(await screen.findByText(/職務経歴書名は50文字以内で入力してください。/)).toBeInTheDocument();
    });
});
