import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { CreateResumeContainer, DEFAULT_RESUME_PDF_SETTINGS, ResumeListContainer } from "@/features/resume";
import type { GetResumeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiRequestInit, ApiResponse } from "@/lib/apiClient";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, readRequest, readRequests, renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume, resumeSummaries } from "./resumeTestData";

const mockHover = (canHover: boolean) => {
    vi.spyOn(window, "matchMedia").mockImplementation(
        (query: string) =>
            ({
                matches: canHover && query.includes("(hover: hover)"),
                media: query,
                addEventListener: vi.fn(),
                removeEventListener: vi.fn(),
            }) as Partial<MediaQueryList> as MediaQueryList,
    );
};

const renderListPage = () =>
    renderWithProviders(
        <Routes>
            <Route path="/resume/list" element={<ResumeListContainer />} />
            <Route path="/resume/new" element={<div>create destination</div>} />
            <Route path="/resume/:id" element={<div>edit destination</div>} />
        </Routes>,
        { route: "/resume/list" },
    );

const resumeNotFound = { message: "対象の職務経歴書データが存在しません。", errors: {} };

describe("resume list", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        mockHover(false);
        URL.createObjectURL = vi.fn(() => "data:application/pdf;base64,JVBERi0=");
        URL.revokeObjectURL = vi.fn();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) => {
            if (url.endsWith("/export")) {
                return Promise.resolve(createApiResponse(new Blob(["pdf"], { type: "application/pdf" })));
            }
            if (url.endsWith("/pdf-settings")) {
                return Promise.resolve(createApiResponse(DEFAULT_RESUME_PDF_SETTINGS));
            }
            return Promise.resolve(
                options.method === "POST"
                    ? createApiResponse(cloneResume({ id: "created-resume" }), 201)
                    : createApiResponse({ resumes: resumeSummaries }),
            );
        });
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

    it("更新日順を選ぶと、更新日の新しい順に並べること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(
            createApiResponse({
                resumes: [
                    { ...resumeSummaries[0], updatedAt: "2024-03-01T00:00:00.000Z" },
                    resumeSummaries[1],
                    { ...resumeSummaries[0], id: "resume-3", resumeName: "Gamma Resume" },
                ],
            }),
        );
        const { user } = renderListPage();
        const resumeNames = () =>
            screen.getAllByText(/^(Alpha|Beta|Gamma) Resume$/).map((element) => element.textContent);
        await screen.findByText("Alpha Resume");
        expect(resumeNames()).toEqual(["Beta Resume", "Alpha Resume", "Gamma Resume"]);

        await user.click(screen.getByRole("button", { name: "作成日順" }));
        expect(screen.getAllByRole("menuitem").map((item) => item.textContent)).toEqual([
            "名前順",
            "作成日順",
            "更新日順",
        ]);
        await user.click(screen.getByRole("menuitem", { name: "更新日順" }));

        expect(screen.getByRole("button", { name: "更新日順" })).toBeInTheDocument();
        expect(resumeNames()).toEqual(["Alpha Resume", "Beta Resume", "Gamma Resume"]);
    });

    it("カードに、エクスポートできる状態かどうかを表示すること", async () => {
        renderListPage();
        await screen.findByText("Alpha Resume");

        expect(screen.getAllByText(/^(エクスポート可能|あと\d+項目)$/).map((element) => element.textContent)).toEqual([
            "エクスポート可能",
            "あと2項目",
        ]);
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

    it("カードには更新日を時刻の無い年月日で表示すること", async () => {
        renderListPage();

        await screen.findByText("Alpha Resume");

        expect(screen.getAllByText(/^更新/).map((element) => element.textContent)).toEqual([
            "更新2024年2月2日",
            "更新2024年1月2日",
        ]);
    });

    it("一覧の先頭の「新規作成」を押すと作成画面へ遷移すること", async () => {
        const { user } = renderListPage();

        const firstCard = await screen.findByText("Beta Resume");
        const createButton = screen.getByRole("button", { name: "新規作成" });
        expect(createButton.compareDocumentPosition(firstCard)).toBe(Node.DOCUMENT_POSITION_FOLLOWING);
        await user.click(createButton);

        expect(await screen.findByText("create destination")).toBeInTheDocument();
    });

    it("職務経歴書が1件も無いときは文と「新規作成」のボタンを表示し、押すと作成画面へ遷移すること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ resumes: [] }));

        const { user } = renderListPage();

        expect(await screen.findByText("表示するデータがありません。")).toBeInTheDocument();
        await user.click(screen.getByRole("button", { name: "新規作成" }));

        expect(await screen.findByText("create destination")).toBeInTheDocument();
    });

    it("検索に当てはまる職務経歴書が無いときは「新規作成」を表示しないこと", async () => {
        const { user } = renderListPage();

        await screen.findByText("Alpha Resume");
        await user.type(screen.getByRole("textbox"), "一覧に無い名前");

        expect(await screen.findByText("表示するデータがありません。")).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "新規作成" })).not.toBeInTheDocument();
    });

    it("マウスを使える端末では、カードごとの操作の列をキーボードで選べること", async () => {
        mockHover(true);
        const { user } = renderListPage();
        await screen.findByText("Alpha Resume");
        const actions = within(screen.getByRole("group", { name: "「Alpha Resume」の操作" }));
        const press = async (name: string) => {
            const button = await actions.findByRole("button", { name });
            act(() => button.focus());
            await user.keyboard("{Enter}");
        };

        expect(screen.queryByRole("button", { name: "職務経歴書メニューを開く" })).not.toBeInTheDocument();
        expect(actions.getAllByRole("button").map((button) => button.textContent)).toEqual([
            "編集",
            "複製",
            "PDF",
            "Markdown",
            "削除",
        ]);

        await press("Markdownでエクスポート");
        await waitFor(() =>
            expect(readRequests(protectedFetch, "GET")).toContainEqual({
                url: "/api/resumes/resume-1/export",
                method: "GET",
                body: undefined,
                accept: "text/markdown, application/json",
            }),
        );

        await press("削除");
        await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "はい" }));
        await waitFor(() =>
            expect(readRequests(protectedFetch, "DELETE").map(({ url }) => url)).toEqual(["/api/resumes/resume-1"]),
        );
        expect(screen.queryByText("edit destination")).not.toBeInTheDocument();

        await press("編集");
        expect(await screen.findByText("edit destination")).toBeInTheDocument();
    });

    it("マウスを使えない端末では、「…」から5つの操作を1段のメニューで選べること", async () => {
        const { user } = renderListPage();
        await screen.findByText("Alpha Resume");
        const openMenu = async () =>
            user.click((await screen.findAllByRole("button", { name: "職務経歴書メニューを開く" }))[1]);

        expect(screen.queryByRole("group", { name: "「Alpha Resume」の操作" })).not.toBeInTheDocument();
        await openMenu();
        const entries = Array.from(screen.getByRole("menu").children);
        expect(entries.map((entry) => entry.textContent)).toEqual([
            "編集",
            "複製",
            "PDFでエクスポート",
            "Markdownでエクスポート",
            "",
            "削除",
        ]);
        expect(entries[4]).toBe(within(screen.getByRole("menu")).getByRole("separator"));

        await user.click(screen.getByRole("menuitem", { name: "削除" }));
        await user.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "はい" }));
        await waitFor(() =>
            expect(readRequests(protectedFetch, "DELETE").map(({ url }) => url)).toEqual(["/api/resumes/resume-1"]),
        );
        expect(screen.queryByText("edit destination")).not.toBeInTheDocument();

        await openMenu();
        await user.click(screen.getByRole("menuitem", { name: "編集" }));
        expect(await screen.findByText("edit destination")).toBeInTheDocument();
    });

    describe("複製", () => {
        const openDuplicateDialog = async () => {
            mockHover(true);
            const view = renderListPage();
            await screen.findByText("Alpha Resume");
            const actions = within(screen.getByRole("group", { name: "「Alpha Resume」の操作" }));
            act(() => actions.getByRole("button", { name: "複製" }).focus());
            await view.user.keyboard("{Enter}");
            return { ...view, dialog: await screen.findByRole("dialog", { name: "職務経歴書の複製" }) };
        };

        const nameInput = (dialog: HTMLElement) =>
            within(dialog).getByRole<HTMLInputElement>("textbox", { name: /職務経歴書名/ });

        it("元の名前に「（コピー）」を付けて全体を選択し、押すと複製して編集画面へ移ること", async () => {
            const { user, dialog } = await openDuplicateDialog();

            expect(dialog).toHaveTextContent(
                "「Alpha Resume」の内容を引き継いだ職務経歴書を作成します。日付は本日の日付になります。",
            );
            const input = nameInput(dialog);
            expect(input).toHaveValue("Alpha Resume（コピー）");
            expect(input).toHaveFocus();
            expect([input.selectionStart, input.selectionEnd]).toEqual([0, input.value.length]);

            await user.click(within(dialog).getByRole("button", { name: "複製" }));

            expect(await screen.findByText("edit destination")).toBeInTheDocument();
            expect(readRequests(protectedFetch, "POST")).toEqual([
                {
                    url: "/api/resumes",
                    method: "POST",
                    body: { resumeName: "Alpha Resume（コピー）", resumeId: "resume-1" },
                    accept: DEFAULT_ACCEPT,
                },
            ]);
            expect(useNotificationStore.getState()).toMatchObject({
                message: "職務経歴書を作成しました。",
                type: "success",
                isShow: true,
            });
        });

        it("キャンセルを押すと、複製せずに一覧へ戻ること", async () => {
            const { user, dialog } = await openDuplicateDialog();

            await user.click(within(dialog).getByRole("button", { name: "キャンセル" }));

            await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
            expect(screen.getByText("Alpha Resume")).toBeInTheDocument();
            expect(readRequests(protectedFetch, "POST")).toEqual([]);
        });

        it.each<{ name: string; data: ErrorResponse; expected: string }>([
            {
                name: "同じ名前があるとき",
                data: { message: "この職務経歴書名は既に登録されています。", errors: {} },
                expected: "この職務経歴書名は既に登録されています。",
            },
            {
                name: "名前の入力の誤りがあるとき",
                data: { message: "入力エラーがあります。", errors: { resumeName: ["名前の誤り"] } },
                expected: "名前の誤り",
            },
        ])("$name は、ダイアログを開いたまま、入力欄の下にだけ理由を表示すること", async ({ data, expected }) => {
            const { user, dialog } = await openDuplicateDialog();
            vi.mocked(protectedFetch).mockImplementation(() => {
                // 実際の protectedFetch は、画面の上に表示するエラーを保存してから失敗する
                useErrorMessageStore.getState().setErrors(data);
                return Promise.reject(new ApiError(400, data, new Headers()));
            });

            await user.click(within(dialog).getByRole("button", { name: "複製" }));

            await waitFor(() => expect(nameInput(dialog)).toHaveAccessibleDescription(expected));
            expect(nameInput(dialog)).toBeInvalid();
            expect(within(dialog).getByRole("button", { name: "複製" })).toBeEnabled();
            expect(useErrorMessageStore.getState().message).toBeNull();
        });

        it("元の職務経歴書が無いときは、ダイアログを閉じて一覧を取り直すこと", async () => {
            vi.mocked(protectedFetch).mockImplementation((_url: string, options: ApiRequestInit) =>
                options.method === "POST"
                    ? Promise.reject(new ApiError(404, resumeNotFound, new Headers()))
                    : Promise.resolve(createApiResponse({ resumes: resumeSummaries })),
            );
            const { user, dialog } = await openDuplicateDialog();
            expect(readRequests(protectedFetch, "GET")).toHaveLength(1);

            await user.click(within(dialog).getByRole("button", { name: "複製" }));

            await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
            await waitFor(() => expect(readRequests(protectedFetch, "GET")).toHaveLength(2));
        });

        it("複製が終わるまで、ボタンを押せず、ダイアログを閉じられないこと", async () => {
            const { user, dialog } = await openDuplicateDialog();
            vi.mocked(protectedFetch).mockImplementation(() => new Promise(() => {}));

            await user.keyboard("{Enter}{Enter}{Escape}");

            expect(within(dialog).getByRole("button", { name: "複製" })).toBeDisabled();
            expect(within(dialog).getByRole("button", { name: "キャンセル" })).toBeDisabled();
            expect(dialog).toBeVisible();
            expect(readRequests(protectedFetch, "POST")).toHaveLength(1);
        });
    });

    it("エクスポートが終わるまで、もう一度エクスポートを選べないこと", async () => {
        mockHover(true);
        vi.mocked(protectedFetch).mockImplementation((url: string) =>
            url === "/api/resumes"
                ? Promise.resolve(createApiResponse({ resumes: [resumeSummaries[0]] }))
                : new Promise(() => {}),
        );
        const { user } = renderListPage();
        await screen.findByText("Alpha Resume");

        act(() => screen.getByRole("button", { name: "Markdownでエクスポート" }).focus());
        await user.keyboard("{Enter}");

        await waitFor(() => expect(screen.getByRole("button", { name: "Markdownでエクスポート" })).toBeDisabled());
        expect(screen.getByRole("button", { name: "PDFでエクスポート" })).toBeDisabled();
        expect(screen.getByRole("button", { name: "削除" })).toBeEnabled();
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
        await user.click(screen.getByRole("menuitem", { name: "PDFでエクスポート" }));

        const dialog = await screen.findByRole("dialog", { name: "PDFプレビュー" });
        await user.click(screen.getByLabelText("カラーコード"));

        expect(dialog).toBeInTheDocument();
        expect(screen.queryByText("edit destination")).not.toBeInTheDocument();
        expect(readRequests(protectedFetch, "POST")).toContainEqual({
            url: expect.stringMatching(/^\/api\/resumes\/resume-[12]\/export$/),
            method: "POST",
            body: expect.objectContaining({
                format: "pdf",
                disposition: "inline",
            }),
            accept: "application/pdf, application/json",
        });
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
            if (url === "/api/resumes/resume-1/export") {
                return Promise.reject(new ApiError(404, resumeNotFound, new Headers()));
            }
            return Promise.resolve(createApiResponse(undefined));
        });

        const { user } = renderWithProviders(<ResumeListContainer />, { route: "/resume/list" });

        await screen.findByText("Alpha Resume");
        await user.click(screen.getAllByRole("button", { name: "職務経歴書メニューを開く" })[1]);
        await user.click(screen.getByRole("menuitem", { name: "Markdownでエクスポート" }));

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
            if (url === "/api/resumes/resume-1/pdf-settings") {
                return Promise.resolve(createApiResponse(DEFAULT_RESUME_PDF_SETTINGS));
            }
            if (url === "/api/resumes/resume-1/export") {
                return new Promise((_, reject) => {
                    rejectPreviewRequest = reject;
                });
            }
            return Promise.resolve(createApiResponse(undefined));
        });

        const { user } = renderWithProviders(<ResumeListContainer />, { route: "/resume/list" });

        await screen.findByText("Alpha Resume");
        await user.click(screen.getAllByRole("button", { name: "職務経歴書メニューを開く" })[1]);
        await user.click(screen.getByRole("menuitem", { name: "PDFでエクスポート" }));

        expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument();

        await waitFor(() => expect(rejectPreviewRequest).toBeDefined());
        act(() => {
            rejectPreviewRequest(new ApiError(404, resumeNotFound, new Headers()));
        });

        await waitFor(() => expect(screen.queryByText("Alpha Resume")).not.toBeInTheDocument());
        expect(screen.getByText("Beta Resume")).toBeInTheDocument();
        expect(screen.queryByRole("dialog", { name: "PDFプレビュー" })).not.toBeInTheDocument();
        expect(readRequests(protectedFetch, "POST")).toHaveLength(1);
        expect(listRequestCount).toBeGreaterThanOrEqual(2);
    });
});
