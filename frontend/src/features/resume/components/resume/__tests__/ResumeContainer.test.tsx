import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { ThemeProvider } from "@mui/material";
import { LocalizationProvider } from "@mui/x-date-pickers";
import { AdapterDayjs } from "@mui/x-date-pickers/AdapterDayjs";
import { QueryClientProvider } from "@tanstack/react-query";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter } from "react-router";
import { RouterProvider } from "react-router/dom";

import { lightTheme } from "@/config/theme";
import type { Resume, SectionName } from "@/features/resume";
import { BASIC_INFO_ENTRY_ID, RESUME_NOT_FOUND_MESSAGE, ResumeContainer, useResumeStore } from "@/features/resume";
import type { ApiRequestInit } from "@/lib/apiClient";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { usePageNameStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createTestQueryClient, readRequests, resetStoresAndMocks } from "@/test";

import { cloneResume, emptyTechStack } from "../../__tests__/resumeTestData";

/** 一覧型セクションの、職務経歴書上のキー(ストアの型は公開されていないため、updateSection の引数から取る) */
type ResumeArrayKeys = Parameters<ReturnType<typeof useResumeStore.getState>["updateSection"]>[0];

const fullResume = (): Resume =>
    cloneResume({
        certifications: [{ id: "certification-1", name: "基本情報技術者", date: "2020-04-01" }],
        portfolios: [
            { id: "portfolio-1", name: "Portfolio A", overview: "概要", techStack: null, link: "https://a.example" },
        ],
        snsPlatforms: [{ id: "sns-1", name: "GitHub", link: "https://github.com/example" }],
        selfPromotions: [{ id: "self-1", title: "強み", content: "内容" }],
    });

const sectionCases: { section: Exclude<SectionName, "basicInfo">; key: ResumeArrayKeys; label: string; id: string }[] =
    [
        { section: "career", key: "careers", label: "職歴", id: "career-1" },
        { section: "project", key: "projects", label: "プロジェクト", id: "project-1" },
        { section: "certification", key: "certifications", label: "保有資格", id: "certification-1" },
        { section: "portfolio", key: "portfolios", label: "ポートフォリオ", id: "portfolio-1" },
        { section: "snsPlatform", key: "snsPlatforms", label: "SNS", id: "sns-1" },
        { section: "selfPromotion", key: "selfPromotions", label: "自己PR", id: "self-1" },
    ];

const resumeNotFoundError = () => new ApiError(404, { message: RESUME_NOT_FOUND_MESSAGE, errors: {} }, new Headers());

const serverError = () => new ApiError(500, { message: "サーバーエラー", errors: {} }, new Headers());

/** 方法ごとに差し替えた答え(差し替えていない方法は、beforeEach の既定の答えを返す) */
let responders: Partial<Record<string, (url: string) => Promise<unknown>>> = {};

const respondTo = (method: string, responder: (url: string) => Promise<unknown>) => {
    responders[method] = responder;
};

const defaultResponse = (url: string, method: string | undefined) => {
    if (method === "GET") {
        if (url === "/api/resumes/resume-1") return Promise.resolve(createApiResponse(fullResume()));
        if (url === "/api/tech-stacks") return Promise.resolve(createApiResponse(emptyTechStack));
        if (url === "/api/certifications") return Promise.resolve(createApiResponse({ names: [] }));
        if (url === "/api/sns-platforms") return Promise.resolve(createApiResponse({ names: [] }));
    }
    return Promise.resolve(createApiResponse(undefined, 204));
};

const deferredFailure = () => {
    let fail!: () => void;
    const promise = new Promise<never>((_, reject) => {
        fail = () => reject(resumeNotFoundError());
    });
    return { promise, fail };
};

const renderContainer = () => {
    const queryClient = createTestQueryClient();
    const router = createMemoryRouter(
        [
            { path: "/resume/:id", element: <ResumeContainer /> },
            { path: "/other", element: <div>other destination</div> },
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
    return { ...utils, router };
};

const renderLoaded = async () => {
    const utils = renderContainer();
    await screen.findByRole("tab", { name: "基本" });
    return utils;
};

const store = () => useResumeStore.getState();

const selectEntry = (section: SectionName, entryId: string | null, { dirty = false } = {}) => {
    act(() => {
        store().setActiveSection(section);
        store().setActiveEntryId(entryId);
        if (dirty && entryId) {
            store().addDirtyEntryId(entryId);
        }
    });
};

const addTempEntry = (section: SectionName, key: ResumeArrayKeys, tempId: string) => {
    act(() => {
        const list = store().resume?.[key] ?? [];
        store().updateSection(key, [{ ...list[0], id: tempId }, ...list] as Resume[ResumeArrayKeys]);
    });
    selectEntry(section, tempId, { dirty: true });
};

const notFoundShown = () => screen.findByText(/404/);

describe("ResumeContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
        responders = {};
        vi.mocked(protectedFetch).mockImplementation((url: string, options: ApiRequestInit) => {
            const responder = options.method === undefined ? undefined : responders[options.method];
            return responder ? responder(url) : defaultResponse(url, options.method);
        });
    });

    describe("読み込み", () => {
        it("読み込み中は、ローディングだけを表示すること", () => {
            respondTo("GET", () => new Promise(() => {}));

            renderContainer();

            expect(screen.getByRole("progressbar")).toBeInTheDocument();
            expect(screen.queryByRole("tab", { name: "基本" })).not.toBeInTheDocument();
        });

        it("職務経歴書が見つからないときは、見つからない画面を表示すること", async () => {
            respondTo("GET", () => Promise.reject(resumeNotFoundError()));

            renderContainer();

            expect(await notFoundShown()).toBeInTheDocument();
            expect(screen.queryByRole("progressbar")).not.toBeInTheDocument();
        });

        it("それ以外の理由で読み込めなかったときは、見つからない画面にせず、ローディングのままにすること", async () => {
            respondTo("GET", () => Promise.reject(serverError()));

            renderContainer();

            await waitFor(() =>
                expect(readRequests(protectedFetch, "GET").map((request) => request.url)).toContain(
                    "/api/resumes/resume-1",
                ),
            );
            await act(() => new Promise((resolve) => setTimeout(resolve, 50)));
            expect(screen.getByRole("progressbar")).toBeInTheDocument();
            expect(screen.queryByText(/404/)).not.toBeInTheDocument();
            expect(screen.queryByRole("tab", { name: "基本" })).not.toBeInTheDocument();
        });
    });

    describe("ヘッダーの下に出す名前", () => {
        const pageName = () => usePageNameStore.getState().pageName;

        it("入力中の名前を渡し、画面を離れると消すこと", async () => {
            respondTo("GET", (url) => defaultResponse(url, "GET"));
            const { router } = await renderLoaded();
            expect(pageName()).toBe(fullResume().resumeName);

            act(() => store().updateResume({ resumeName: "株式会社A 応募用" }));
            expect(pageName()).toBe("株式会社A 応募用");

            await act(() => router.navigate("/other"));
            expect(pageName()).toBeNull();
        });

        it("前に開いた職務経歴書が残っていても、読み込み中と見つからないときは渡さないこと", async () => {
            const request = deferredFailure();
            respondTo("GET", () => request.promise);
            act(() => store().setResume(fullResume()));

            renderContainer();
            expect(pageName()).toBeNull();

            request.fail();
            expect(await notFoundShown()).toBeInTheDocument();
            expect(pageName()).toBeNull();
        });
    });

    describe("保存していない変更", () => {
        it("保存していない変更があるときだけ、ほかの画面へ移る前に尋ねること", async () => {
            useUserAuthStore.setState({ isAuthenticated: true });
            const { router } = await renderLoaded();
            act(() => store().addDirtyEntryId(BASIC_INFO_ENTRY_ID));

            await act(() => router.navigate("/other"));
            expect(screen.getByRole("dialog", { name: "このページを離れますか？" })).toBeInTheDocument();
            expect(screen.queryByText("other destination")).not.toBeInTheDocument();

            fireEvent.click(screen.getByRole("button", { name: "いいえ" }));
            act(() => store().removeDirtyEntryId(BASIC_INFO_ENTRY_ID));
            await act(() => router.navigate("/other"));
            expect(await screen.findByText("other destination")).toBeInTheDocument();
        });
    });

    describe("職務経歴書が見つからないエラー", () => {
        it("基本情報の保存で見つからなかったときは、見つからない画面に切り替えること", async () => {
            const request = deferredFailure();
            respondTo("PUT", () => request.promise);
            await renderLoaded();
            act(() => store().addDirtyEntryId(BASIC_INFO_ENTRY_ID));

            const saveButton = screen.getByRole("button", { name: "基本情報を保存" });
            fireEvent.click(saveButton);
            await waitFor(() => expect(saveButton).toBeDisabled());

            request.fail();
            expect(await notFoundShown()).toBeInTheDocument();
        });

        it.each(sectionCases)(
            "$label の新規作成で見つからなかったときは、見つからない画面に切り替えること",
            async ({ section, key, label }) => {
                const request = deferredFailure();
                respondTo("POST", () => request.promise);
                await renderLoaded();
                addTempEntry(section, key, "temp_new");

                const saveButton = screen.getByRole("button", { name: `${label}情報を保存` });
                expect(saveButton).toBeEnabled();
                fireEvent.click(saveButton);
                await waitFor(() => expect(saveButton).toBeDisabled());
                expect(readRequests(protectedFetch, "POST")).toHaveLength(1);

                request.fail();
                expect(await notFoundShown()).toBeInTheDocument();
            },
        );

        it.each(sectionCases)(
            "$label の更新で見つからなかったときは、見つからない画面に切り替えること",
            async ({ section, label, id }) => {
                const request = deferredFailure();
                respondTo("PUT", () => request.promise);
                await renderLoaded();
                selectEntry(section, id, { dirty: true });

                const saveButton = screen.getByRole("button", { name: `${label}情報を保存` });
                fireEvent.click(saveButton);
                await waitFor(() => expect(saveButton).toBeDisabled());
                expect(readRequests(protectedFetch, "PUT")).toHaveLength(1);
                expect(readRequests(protectedFetch, "POST")).toEqual([]);

                request.fail();
                expect(await notFoundShown()).toBeInTheDocument();
            },
        );

        it.each(sectionCases)(
            "$label の削除で見つからなかったときは、見つからない画面に切り替えること",
            async ({ section, label, id }) => {
                const request = deferredFailure();
                respondTo("DELETE", () => request.promise);
                await renderLoaded();
                selectEntry(section, id);

                fireEvent.click(screen.getByRole("button", { name: `${label}情報を削除` }));
                fireEvent.click(
                    within(screen.getByRole("dialog", { name: "削除確認" })).getByRole("button", { name: "はい" }),
                );
                await waitFor(() => expect(readRequests(protectedFetch, "DELETE")).toHaveLength(1));

                request.fail();
                expect(await notFoundShown()).toBeInTheDocument();
            },
        );

        it("一覧からの削除で見つからなかったときも、見つからない画面に切り替えること", async () => {
            respondTo("DELETE", () => Promise.reject(resumeNotFoundError()));
            await renderLoaded();
            selectEntry("project", null);

            fireEvent.click(screen.getByRole("button", { name: "Project Aを削除" }));
            const dialog = screen.queryByRole("dialog", { name: "削除確認" });
            if (dialog) {
                fireEvent.click(within(dialog).getByRole("button", { name: "はい" }));
            }

            expect(await notFoundShown()).toBeInTheDocument();
        });
    });

    describe("削除", () => {
        it("確認ダイアログで「はい」を選んだときだけ、削除のAPIを呼ぶこと", async () => {
            await renderLoaded();
            selectEntry("project", "project-1");

            fireEvent.click(screen.getByRole("button", { name: "プロジェクト情報を削除" }));
            fireEvent.click(
                within(screen.getByRole("dialog", { name: "削除確認" })).getByRole("button", { name: "はい" }),
            );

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
            await waitFor(() => expect(screen.queryByRole("dialog", { name: "削除確認" })).not.toBeInTheDocument());
        });

        it("確認ダイアログで「いいえ」を選んだときは、削除せずにダイアログを閉じること", async () => {
            await renderLoaded();
            selectEntry("project", "project-1");

            fireEvent.click(screen.getByRole("button", { name: "プロジェクト情報を削除" }));
            fireEvent.click(
                within(screen.getByRole("dialog", { name: "削除確認" })).getByRole("button", { name: "いいえ" }),
            );

            await waitFor(() => expect(screen.queryByRole("dialog", { name: "削除確認" })).not.toBeInTheDocument());
            expect(readRequests(protectedFetch, "DELETE")).toEqual([]);
            expect(store().resume?.projects.map((p) => p.id)).toEqual(["project-1"]);
            expect(store().activeEntryId).toBe("project-1");
        });

        it("保存前のエントリーは、確認せずにストアからだけ削除し、選択を外すこと", async () => {
            await renderLoaded();
            addTempEntry("project", "projects", "temp_new");

            fireEvent.click(screen.getByRole("button", { name: "プロジェクト情報を削除" }));

            expect(screen.queryByRole("dialog", { name: "削除確認" })).not.toBeInTheDocument();
            expect(store().resume?.projects.map((p) => p.id)).toEqual(["project-1"]);
            expect(store().activeEntryId).toBeNull();
            expect(readRequests(protectedFetch, "DELETE")).toEqual([]);
        });
    });

    describe("基本情報の保存", () => {
        it("入力どおりの値を送り、日付は年月日の形にそろえること", async () => {
            respondTo("PUT", () => Promise.resolve(createApiResponse(fullResume())));
            await renderLoaded();
            act(() => store().updateResume({ resumeName: "新しい名前", date: "2024-05-06T00:00:00" }));

            fireEvent.click(screen.getByRole("button", { name: "基本情報を保存" }));

            await waitFor(() =>
                expect(readRequests(protectedFetch, "PUT")).toEqual([
                    {
                        url: "/api/resumes/resume-1/basic",
                        method: "PUT",
                        body: {
                            resumeName: "新しい名前",
                            date: "2024-05-06",
                            lastName: "Yamada",
                            firstName: "Taro",
                        },
                        accept: DEFAULT_ACCEPT,
                    },
                ]),
            );
        });

        it("姓名が未入力で日付が不正なときは、それぞれ空文字で送ること", async () => {
            respondTo("PUT", () => Promise.resolve(createApiResponse(fullResume())));
            await renderLoaded();
            act(() =>
                store().updateResume({
                    date: "invalid-date",
                    lastName: null as unknown as string,
                    firstName: null as unknown as string,
                }),
            );

            fireEvent.click(screen.getByRole("button", { name: "基本情報を保存" }));

            await waitFor(() =>
                expect(readRequests(protectedFetch, "PUT")).toEqual([
                    {
                        url: "/api/resumes/resume-1/basic",
                        method: "PUT",
                        body: {
                            resumeName: "Alpha Resume",
                            date: "",
                            lastName: "",
                            firstName: "",
                        },
                        accept: DEFAULT_ACCEPT,
                    },
                ]),
            );
        });
    });

    describe("保存・削除ボタン", () => {
        it("基本情報では保存ボタンだけを表示し、編集するまで押せないこと", async () => {
            await renderLoaded();

            const saveButton = screen.getByRole("button", { name: "基本情報を保存" });
            expect(saveButton).toBeDisabled();
            expect(screen.queryByRole("button", { name: "基本情報を削除" })).not.toBeInTheDocument();

            act(() => store().addDirtyEntryId("career-1"));
            expect(saveButton).toBeDisabled();

            act(() => store().addDirtyEntryId(BASIC_INFO_ENTRY_ID));
            expect(saveButton).toBeEnabled();
        });

        it("一覧型のセクションでエントリーを選んでいないときは、保存・削除ボタンを表示しないこと", async () => {
            await renderLoaded();
            selectEntry("project", null);

            expect(screen.queryByRole("button", { name: "プロジェクト情報を保存" })).not.toBeInTheDocument();
            expect(screen.queryByRole("button", { name: "プロジェクト情報を削除" })).not.toBeInTheDocument();
        });

        it("一覧型のセクションでは、選んでいるエントリーが編集済みのときだけ保存ボタンを押せること", async () => {
            await renderLoaded();
            selectEntry("career", "career-1");

            const saveButton = screen.getByRole("button", { name: "職歴情報を保存" });
            expect(screen.getByRole("button", { name: "職歴情報を削除" })).toBeInTheDocument();
            expect(saveButton).toBeDisabled();

            act(() => {
                store().addDirtyEntryId(BASIC_INFO_ENTRY_ID);
                store().addDirtyEntryId("project-1");
            });
            expect(saveButton).toBeDisabled();

            act(() => store().addDirtyEntryId("career-1"));
            expect(saveButton).toBeEnabled();
        });
    });
});
