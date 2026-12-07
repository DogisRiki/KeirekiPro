import { act, fireEvent, screen, waitFor } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 書き出しのフックは、タスク5.7で作った関数に替えるまで axios で要求を送る
vi.mock("@/lib", () => ({
    protectedApiClient: {
        get: vi.fn(),
        post: vi.fn(),
    },
}));

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { CreateResumeContainer, ResumeListContainer } from "@/features/resume";
import { protectedApiClient } from "@/lib";
import type { GetResumeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiRequestInit, ApiResponse } from "@/lib/apiClient";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import {
    createApiResponse,
    createAxiosResponse,
    readRequest,
    readRequests,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";

import { cloneResume, resumeSummaries } from "./resumeTestData";

const resumeNotFound = { message: "対象の職務経歴書データが存在しません。", errors: {} };

describe("resume list", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        URL.createObjectURL = vi.fn(() => "data:application/pdf;base64,JVBERi0=");
        URL.revokeObjectURL = vi.fn();
        vi.mocked(protectedApiClient.get).mockReset();
        vi.mocked(protectedApiClient.post).mockReset();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation((_url: string, options: ApiRequestInit) =>
            Promise.resolve(
                options.method === "POST"
                    ? createApiResponse(cloneResume({ id: "created-resume" }), 201)
                    : createApiResponse({ resumes: resumeSummaries }),
            ),
        );
        vi.mocked(protectedApiClient.post).mockResolvedValue(
            createAxiosResponse(new Blob(["pdf"], { type: "application/pdf" }), {
                headers: {},
            }),
        );
    });

    it("ResumeListContainerは一覧取得後にカードを表示しクリックで編集画面へ遷移すること", async () => {
        const { user } = renderWithProviders(
            <Routes>
                <Route path="/resume/list" element={<ResumeListContainer />} />
                <Route path="/resume/:id" element={<div>edit destination</div>} />
            </Routes>,
            { route: "/resume/list" },
        );

        expect(await screen.findByText("Alpha Resume")).toBeInTheDocument();
        expect(screen.getByText("Beta Resume")).toBeInTheDocument();

        await user.click(screen.getByText("Alpha Resume"));

        expect(await screen.findByText("edit destination")).toBeInTheDocument();
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
    });

    it("並び替えメニューを選ばずに閉じたときは閉じる前の並び順のままであること", async () => {
        const { user } = renderWithProviders(<ResumeListContainer />, { route: "/resume/list" });
        const resumeNames = () => screen.getAllByText(/^(Alpha|Beta) Resume$/).map((element) => element.textContent);

        await screen.findByText("Alpha Resume");
        expect(resumeNames()).toEqual(["Beta Resume", "Alpha Resume"]);

        await user.click(screen.getByRole("button", { name: "作成日順" }));
        await user.click(screen.getByRole("menuitem", { name: "名前順" }));
        expect(resumeNames()).toEqual(["Alpha Resume", "Beta Resume"]);

        await user.click(screen.getByRole("button", { name: "名前順" }));
        expect(screen.getByRole("menu")).toBeInTheDocument();
        await user.keyboard("{Escape}");

        await waitFor(() => expect(screen.queryByRole("menu")).not.toBeInTheDocument());
        expect(screen.getByRole("button", { name: "名前順" })).toBeInTheDocument();
        expect(resumeNames()).toEqual(["Alpha Resume", "Beta Resume"]);
    });

    it("検索は入力が500ミリ秒止まってから送る", async () => {
        renderWithProviders(<ResumeListContainer />, { route: "/resume/list" });
        await screen.findByText("Alpha Resume");

        vi.useFakeTimers();
        try {
            const searchBox = screen.getByRole("textbox");
            const advance = (ms: number) => {
                act(() => {
                    vi.advanceTimersByTime(ms);
                });
            };

            fireEvent.change(searchBox, { target: { value: "alpha" } });
            advance(499);
            expect(screen.getByText("Beta Resume")).toBeInTheDocument();

            advance(1);
            expect(screen.queryByText("Beta Resume")).not.toBeInTheDocument();
            expect(screen.getByText("Alpha Resume")).toBeInTheDocument();

            // 待つ間に入力すると待ち直し、最後の入力で絞り込む
            fireEvent.change(searchBox, { target: { value: "" } });
            advance(300);
            fireEvent.change(searchBox, { target: { value: "beta" } });
            advance(499);
            expect(screen.getByText("Alpha Resume")).toBeInTheDocument();
            expect(screen.queryByText("Beta Resume")).not.toBeInTheDocument();

            advance(1);
            expect(screen.queryByText("Alpha Resume")).not.toBeInTheDocument();
            expect(screen.getByText("Beta Resume")).toBeInTheDocument();
        } finally {
            vi.useRealTimers();
        }
    });

    it("ResumeListContainerはempty時にNoData表示に切り替わること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ resumes: [] }));

        renderWithProviders(<ResumeListContainer />);

        expect(await screen.findByText("表示するデータがありません。")).toBeInTheDocument();
    });

    it("ResumeListContainerは一覧の初回取得中にNoDataを表示しないこと", async () => {
        let resolveListRequest!: (response: ApiResponse<GetResumeListResponse>) => void;
        vi.mocked(protectedFetch).mockImplementationOnce(
            () =>
                new Promise((resolve) => {
                    resolveListRequest = resolve;
                }),
        );

        renderWithProviders(<ResumeListContainer />);

        expect(screen.getByRole("progressbar")).toBeVisible();
        expect(screen.getByPlaceholderText("職務経歴書名で検索...")).toBeInTheDocument();
        expect(screen.queryByText("表示するデータがありません。")).not.toBeInTheDocument();

        act(() => {
            resolveListRequest(createApiResponse({ resumes: [] }));
        });

        expect(await screen.findByText("表示するデータがありません。")).toBeInTheDocument();
    });

    it("CreateResumeContainerはAPI結果のIDで編集画面へ遷移しsuccess通知を設定すること", async () => {
        const { user } = renderWithProviders(
            <Routes>
                <Route path="/resume/new" element={<CreateResumeContainer />} />
                <Route path="/resume/:id" element={<div>created resume destination</div>} />
            </Routes>,
            { route: "/resume/new" },
        );

        await screen.findByRole("combobox");
        await user.type(screen.getByRole("textbox", { name: /職務経歴書名/ }), "New Resume");
        await user.click(screen.getByRole("combobox"));
        await user.click(screen.getByRole("option", { name: "Alpha Resume" }));
        await user.click(screen.getByRole("button", { name: "作成" }));

        expect(await screen.findByText("created resume destination")).toBeInTheDocument();
        expect(readRequests(protectedFetch, "POST")).toEqual([
            {
                url: "/api/resumes",
                method: "POST",
                body: { resumeName: "New Resume", resumeId: "resume-1" },
                accept: DEFAULT_ACCEPT,
            },
        ]);
        expect(useNotificationStore.getState()).toMatchObject({
            message: "職務経歴書を作成しました。",
            type: "success",
            isShow: true,
        });
    });

    it("コピー元が存在しない場合はコピー元を未選択に戻すこと", async () => {
        vi.mocked(protectedFetch).mockImplementation((_url: string, options: ApiRequestInit) =>
            options.method === "POST"
                ? Promise.reject(new ApiError(404, resumeNotFound, new Headers()))
                : Promise.resolve(createApiResponse({ resumes: resumeSummaries })),
        );

        const { user } = renderWithProviders(<CreateResumeContainer />);

        await screen.findByRole("combobox");
        await user.type(screen.getByRole("textbox", { name: /職務経歴書名/ }), "Copied Resume");
        await user.click(screen.getByRole("combobox"));
        await user.click(screen.getByRole("option", { name: "Alpha Resume" }));
        await user.click(screen.getByRole("button", { name: "作成" }));

        await waitFor(() => expect(screen.getByRole("combobox")).toHaveTextContent("未選択"));
        expect(readRequests(protectedFetch, "POST")).toEqual([
            {
                url: "/api/resumes",
                method: "POST",
                body: { resumeName: "Copied Resume", resumeId: "resume-1" },
                accept: DEFAULT_ACCEPT,
            },
        ]);
    });

    it("ResumeCardMenuからPDFエクスポートを選んでも編集画面へ遷移せずPDFプレビューモーダルを操作できること", async () => {
        const { user } = renderWithProviders(
            <Routes>
                <Route path="/resume/list" element={<ResumeListContainer />} />
                <Route path="/resume/:id" element={<div>edit destination</div>} />
            </Routes>,
            { route: "/resume/list" },
        );

        await screen.findByText("Alpha Resume");
        await user.click(screen.getAllByRole("button", { name: "職務経歴書メニューを開く" })[0]);
        await user.hover(screen.getByRole("menuitem", { name: "エクスポート" }));
        await user.click(await screen.findByRole("menuitem", { name: "PDFでエクスポート" }));

        const dialog = await screen.findByRole("dialog", { name: "PDFプレビュー" });
        await user.click(screen.getByLabelText("カラーコード"));

        expect(dialog).toBeInTheDocument();
        expect(screen.queryByText("edit destination")).not.toBeInTheDocument();
        expect(protectedApiClient.post).toHaveBeenCalledWith(
            expect.stringMatching(/^\/resumes\/resume-[12]\/export$/),
            expect.objectContaining({
                format: "pdf",
                disposition: "inline",
            }),
            expect.objectContaining({
                headers: { Accept: "application/pdf, application/json" },
            }),
        );
    });

    it("一覧画面でMarkdownエクスポート対象が存在しない場合は一覧を再取得すること", async () => {
        let listRequestCount = 0;
        vi.mocked(protectedFetch).mockImplementation((url: string) => {
            if (url === "/api/resumes") {
                listRequestCount += 1;
                return Promise.resolve(
                    createApiResponse({ resumes: listRequestCount === 1 ? resumeSummaries : [resumeSummaries[1]] }),
                );
            }
            return Promise.resolve(createApiResponse(undefined));
        });
        vi.mocked(protectedApiClient.get).mockImplementation((url: string) => {
            if (url === "/resumes/resume-1/export") {
                return Promise.reject({
                    isAxiosError: true,
                    response: {
                        status: 404,
                        data: resumeNotFound,
                    },
                });
            }
            return Promise.resolve(createAxiosResponse(undefined));
        });

        const { user } = renderWithProviders(<ResumeListContainer />, { route: "/resume/list" });

        await screen.findByText("Alpha Resume");
        await user.click(screen.getAllByRole("button", { name: "職務経歴書メニューを開く" })[1]);
        await user.hover(screen.getByRole("menuitem", { name: "エクスポート" }));
        await user.click(await screen.findByRole("menuitem", { name: "Markdownでエクスポート" }));

        await waitFor(() => expect(screen.queryByText("Alpha Resume")).not.toBeInTheDocument());
        expect(screen.getByText("Beta Resume")).toBeInTheDocument();
        expect(listRequestCount).toBe(2);
    });

    it("一覧画面でPDFプレビュー対象が存在しない場合は一覧を再取得すること", async () => {
        let listRequestCount = 0;
        let rejectPreviewRequest!: (error: unknown) => void;
        vi.mocked(protectedFetch).mockImplementation((url: string) => {
            if (url === "/api/resumes") {
                listRequestCount += 1;
                return Promise.resolve(
                    createApiResponse({ resumes: listRequestCount === 1 ? resumeSummaries : [resumeSummaries[1]] }),
                );
            }
            return Promise.resolve(createApiResponse(undefined));
        });
        vi.mocked(protectedApiClient.post).mockImplementationOnce(
            () =>
                new Promise((_, reject) => {
                    rejectPreviewRequest = reject;
                }),
        );

        const { user } = renderWithProviders(<ResumeListContainer />, { route: "/resume/list" });

        await screen.findByText("Alpha Resume");
        await user.click(screen.getAllByRole("button", { name: "職務経歴書メニューを開く" })[1]);
        await user.hover(screen.getByRole("menuitem", { name: "エクスポート" }));
        await user.click(await screen.findByRole("menuitem", { name: "PDFでエクスポート" }));

        expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument();

        act(() => {
            rejectPreviewRequest({
                isAxiosError: true,
                response: {
                    status: 404,
                    data: resumeNotFound,
                },
            });
        });

        await waitFor(() => expect(screen.queryByText("Alpha Resume")).not.toBeInTheDocument());
        expect(screen.getByText("Beta Resume")).toBeInTheDocument();
        expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument();
        expect(protectedApiClient.post).toHaveBeenCalledTimes(1);
        expect(listRequestCount).toBeGreaterThanOrEqual(2);
    });
});
