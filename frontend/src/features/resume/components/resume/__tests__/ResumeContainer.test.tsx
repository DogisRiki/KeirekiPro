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
import type { ListSectionName, Resume, SectionName } from "@/features/resume";
import {
    AUTO_SAVE_INTERVAL_MS,
    BASIC_INFO_ENTRY_ID,
    DEFAULT_RESUME_PDF_SETTINGS,
    RESUME_NOT_FOUND_MESSAGE,
    ResumeContainer,
    useResumeStore,
} from "@/features/resume";
import type { ApiRequestInit } from "@/lib/apiClient";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore, usePageNameStore, useUserAuthStore } from "@/stores";
import { createApiResponse, createTestQueryClient, readRequests, resetStoresAndMocks, setNarrow } from "@/test";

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

const sectionCases: {
    section: ListSectionName;
    key: ResumeArrayKeys;
    label: string;
    id: string;
    entryLabel: string;
}[] = [
    { section: "career", key: "careers", label: "職歴", id: "career-1", entryLabel: "Company A" },
    { section: "project", key: "projects", label: "プロジェクト", id: "project-1", entryLabel: "Project A" },
    {
        section: "certification",
        key: "certifications",
        label: "保有資格",
        id: "certification-1",
        entryLabel: "基本情報技術者",
    },
    { section: "portfolio", key: "portfolios", label: "ポートフォリオ", id: "portfolio-1", entryLabel: "Portfolio A" },
    { section: "snsPlatform", key: "snsPlatforms", label: "SNS", id: "sns-1", entryLabel: "GitHub" },
    { section: "selfPromotion", key: "selfPromotions", label: "自己PR", id: "self-1", entryLabel: "強み" },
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
        if (url === "/api/resumes/resume-1/pdf-settings") {
            return Promise.resolve(createApiResponse(DEFAULT_RESUME_PDF_SETTINGS));
        }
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

/** 未保存のエントリーから別のタブへ移って、5秒待たずに自動保存させる */
const openTab = (name: string) => fireEvent.click(screen.getByRole("tab", { name }));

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

    describe("書類のプレビュー", () => {
        const setWindowWidth = (width: number) => {
            vi.spyOn(window, "matchMedia").mockImplementation((query) => {
                const min = Number(/min-width:\s*([\d.]+)px/.exec(query)?.[1] ?? 0);
                const max = Number(/max-width:\s*([\d.]+)px/.exec(query)?.[1] ?? Infinity);
                return {
                    matches: min <= width && width <= max,
                    media: query,
                    addEventListener: vi.fn(),
                    removeEventListener: vi.fn(),
                } as Partial<MediaQueryList> as MediaQueryList;
            });
        };

        /** 書類は Shadow DOM の中にあるので、screen では探せない */
        const documentText = () =>
            [...screen.getByRole("region", { name: "書類" }).querySelectorAll("*")].find((e) => e.shadowRoot)
                ?.shadowRoot?.textContent;

        beforeEach(() => {
            // happy-dom には、フォントの読み込みの状態が無い
            Object.defineProperty(document, "fonts", { configurable: true, value: new EventTarget() });
        });

        it("幅1400の画面では横に表示し、入力した内容を、PDF を作るリクエストを送らずに反映すること", async () => {
            setWindowWidth(1400);
            await renderLoaded();
            await waitFor(() => expect(documentText()).toContain("Yamada Taro"));
            expect(screen.queryByRole("button", { name: "プレビュー" })).not.toBeInTheDocument();

            fireEvent.change(screen.getByRole("textbox", { name: /^姓/ }), { target: { value: "Suzuki" } });

            await waitFor(() => expect(documentText()).toContain("Suzuki Taro"));
            expect(
                vi
                    .mocked(protectedFetch)
                    .mock.calls.map(([url]) => url)
                    .filter((url) => url.endsWith("/export")),
            ).toEqual([]);
        });

        it("プレビューで変更した PDF の設定は、保存が終わる前にエクスポートしても、PDF に使うこと", async () => {
            setWindowWidth(1400);
            await renderLoaded();
            await waitFor(() => expect(screen.getByRole("button", { name: "PDFの設定" })).toBeEnabled());

            fireEvent.click(screen.getByRole("button", { name: "PDFの設定" }));
            fireEvent.click(screen.getByRole("checkbox", { name: "会社ごとに改ページする" }));
            fireEvent.click(screen.getByRole("button", { name: "エクスポート" }));
            fireEvent.click(screen.getByRole("menuitem", { name: "PDFでエクスポート" }));

            await waitFor(() =>
                expect(readRequests(protectedFetch, "POST")).toMatchObject([
                    {
                        url: "/api/resumes/resume-1/export",
                        body: { pdfSettings: { ...DEFAULT_RESUME_PDF_SETTINGS, companyPageBreak: false } },
                    },
                ]),
            );
        });

        it("幅1399の画面では、「プレビュー」を押すと書類を全体に表示し、「×」で編集画面に戻ること", async () => {
            setWindowWidth(1399);
            await renderLoaded();
            expect(screen.queryByRole("region", { name: "書類" })).not.toBeInTheDocument();

            fireEvent.click(screen.getByRole("button", { name: "プレビュー" }));
            expect(screen.getByRole("dialog", { name: "プレビュー" })).toBeInTheDocument();
            await waitFor(() => expect(documentText()).toContain("Yamada Taro"));

            fireEvent.click(screen.getByRole("button", { name: "プレビューを閉じる" }));
            await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
            expect(screen.getByRole("textbox", { name: /^姓/ })).toBeInTheDocument();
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

            openTab("職歴");
            await waitFor(() => expect(readRequests(protectedFetch, "PUT")).toHaveLength(1));

            request.fail();
            expect(await notFoundShown()).toBeInTheDocument();
        });

        it.each(sectionCases)(
            "$label の新規作成で見つからなかったときは、見つからない画面に切り替えること",
            async ({ section, key }) => {
                const request = deferredFailure();
                respondTo("POST", () => request.promise);
                await renderLoaded();
                addTempEntry(section, key, "temp_new");

                openTab("基本");
                await waitFor(() => expect(readRequests(protectedFetch, "POST")).toHaveLength(1));

                request.fail();
                expect(await notFoundShown()).toBeInTheDocument();
            },
        );

        it.each(sectionCases)(
            "$label の更新で見つからなかったときは、見つからない画面に切り替えること",
            async ({ section, id }) => {
                const request = deferredFailure();
                respondTo("PUT", () => request.promise);
                await renderLoaded();
                selectEntry(section, id, { dirty: true });

                openTab("基本");
                await waitFor(() => expect(readRequests(protectedFetch, "PUT")).toHaveLength(1));
                expect(readRequests(protectedFetch, "POST")).toEqual([]);

                request.fail();
                expect(await notFoundShown()).toBeInTheDocument();
            },
        );

        it.each(sectionCases)(
            "$label の削除で見つからなかったときは、見つからない画面に切り替えること",
            async ({ section, id, entryLabel }) => {
                const request = deferredFailure();
                respondTo("DELETE", () => request.promise);
                await renderLoaded();
                selectEntry(section, id);

                fireEvent.click(screen.getByRole("button", { name: `${entryLabel}を削除` }));
                fireEvent.click(
                    within(screen.getByRole("dialog", { name: "削除確認" })).getByRole("button", { name: "はい" }),
                );
                await waitFor(() => expect(readRequests(protectedFetch, "DELETE")).toHaveLength(1));

                request.fail();
                expect(await notFoundShown()).toBeInTheDocument();
            },
        );
    });

    describe("自動保存", () => {
        const saveStatus = () => screen.getByRole("status");

        const putUrls = () => readRequests(protectedFetch, "PUT").map(({ url }) => url);

        const edit = (label: RegExp, value: string) =>
            fireEvent.change(screen.getByRole("textbox", { name: label }), { target: { value } });

        const renderWithFakeTimers = async () => {
            const utils = await renderLoaded();
            vi.useFakeTimers();
            return utils;
        };

        const advance = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms));

        afterEach(() => {
            vi.useRealTimers();
        });

        it("最後の入力の5秒後に保存し、成功の通知は出さないこと", async () => {
            respondTo("PUT", () => Promise.resolve(createApiResponse({ ...fullResume(), lastName: "Suzuki" })));
            await renderWithFakeTimers();

            edit(/^姓/, "Suzuki");
            await advance(AUTO_SAVE_INTERVAL_MS - 1);
            expect(putUrls()).toEqual([]);
            expect(saveStatus()).toHaveTextContent("保存中...");

            await advance(1);
            expect(readRequests(protectedFetch, "PUT")).toMatchObject([
                { url: "/api/resumes/resume-1/basic", body: { lastName: "Suzuki" } },
            ]);
            expect(saveStatus()).toHaveTextContent("保存済み");
            expect(useNotificationStore.getState().message).toBeNull();
        });

        it("5秒以内に別のタブへ移っても、移動前の入力を保存すること", async () => {
            respondTo("PUT", () => Promise.resolve(createApiResponse(fullResume())));
            await renderWithFakeTimers();
            edit(/^姓/, "Suzuki");
            await advance(1000);

            fireEvent.click(screen.getByRole("tab", { name: "職歴" }));
            await advance(0);

            expect(readRequests(protectedFetch, "PUT")).toMatchObject([
                { url: "/api/resumes/resume-1/basic", body: { lastName: "Suzuki" } },
            ]);
        });

        it("5秒以内に一覧の別のエントリーへ移っても、移動前の入力を保存すること", async () => {
            const [career] = fullResume().careers;
            const careers = [career, { ...career, id: "career-2", companyName: "Company B" }];
            const response = () => Promise.resolve(createApiResponse({ ...fullResume(), careers }));
            respondTo("GET", (url) => (url === "/api/resumes/resume-1" ? response() : defaultResponse(url, "GET")));
            respondTo("PUT", response);
            await renderWithFakeTimers();
            selectEntry("career", "career-1");
            edit(/^会社名/, "変更後");

            fireEvent.click(screen.getByText("Company B"));
            await advance(0);

            expect(readRequests(protectedFetch, "PUT")).toMatchObject([
                { url: "/api/resumes/resume-1/careers/career-1", body: { companyName: "変更後" } },
            ]);
        });

        it("新しい項目の入力中は、必須項目がそろうまで送らず、必須エラーも表示しないこと", async () => {
            await renderWithFakeTimers();
            fireEvent.click(screen.getByRole("tab", { name: "自己PR" }));
            fireEvent.click(screen.getByRole("button", { name: "新規追加" }));

            edit(/^タイトル/, "強み");
            await advance(AUTO_SAVE_INTERVAL_MS * 4);

            expect(readRequests(protectedFetch, "POST")).toEqual([]);
            expect(screen.getByRole("textbox", { name: /^内容/ })).toHaveAttribute("aria-invalid", "false");
            expect(saveStatus()).toHaveTextContent("自己PRは必須項目が未入力のため未保存");

            edit(/^内容/, "内容");
            await advance(AUTO_SAVE_INTERVAL_MS);

            expect(readRequests(protectedFetch, "POST")).toMatchObject([
                { url: "/api/resumes/resume-1/self-promotions", body: { title: "強み", content: "内容" } },
            ]);
        });

        it("つながらなかったときは、画面と入力を残して失敗を示し、「再試行」で送り直せること", async () => {
            respondTo("PUT", () => Promise.reject(new ApiError(503, undefined, new Headers())));
            await renderWithFakeTimers();
            edit(/^姓/, "Suzuki");
            await advance(AUTO_SAVE_INTERVAL_MS);

            expect(saveStatus()).toHaveTextContent("基本情報を保存できませんでした");
            expect(screen.getByRole("textbox", { name: /^姓/ })).toHaveValue("Suzuki");

            respondTo("PUT", () => Promise.resolve(createApiResponse({ ...fullResume(), lastName: "Suzuki" })));
            fireEvent.click(screen.getByRole("button", { name: "再試行" }));
            await advance(0);

            expect(putUrls()).toHaveLength(2);
            expect(saveStatus()).toHaveTextContent("保存済み");
        });

        it("入力の直後に「エクスポート」を押すと、待たずに保存してから形式を選べること", async () => {
            let finishSave!: () => void;
            respondTo(
                "PUT",
                () =>
                    new Promise((resolve) => {
                        finishSave = () => resolve(createApiResponse({ ...fullResume(), lastName: "Suzuki" }));
                    }),
            );
            await renderWithFakeTimers();
            edit(/^姓/, "Suzuki");

            fireEvent.click(screen.getByRole("button", { name: "エクスポート" }));
            await advance(0);

            expect(readRequests(protectedFetch, "PUT")).toMatchObject([
                { url: "/api/resumes/resume-1/basic", body: { lastName: "Suzuki" } },
            ]);
            const markdown = screen.getByRole("menuitem", { name: "Markdownでエクスポート" });
            expect(markdown).toHaveAttribute("aria-disabled", "true");

            finishSave();
            await advance(0);
            expect(markdown).not.toHaveAttribute("aria-disabled");
        });

        it("新しいエントリーを作成している間は、削除できないこと", async () => {
            respondTo("POST", () => new Promise(() => {}));
            await renderWithFakeTimers();
            addTempEntry("career", "careers", "temp_new");
            await advance(AUTO_SAVE_INTERVAL_MS);
            expect(saveStatus()).toHaveTextContent("保存中...");

            fireEvent.click(screen.getAllByRole("button", { name: "Company Aを削除" })[0]);

            expect(store().resume?.careers.map(({ id }) => id)).toEqual(["temp_new", "career-1"]);
        });
    });

    describe("エクスポートに必要な項目", () => {
        const respondWithout = (patch: Partial<Resume>) =>
            respondTo("GET", (url) =>
                url === "/api/resumes/resume-1"
                    ? Promise.resolve(createApiResponse({ ...fullResume(), ...patch }))
                    : defaultResponse(url, "GET"),
            );

        it("どのタブを開いていても表示すること", async () => {
            await renderLoaded();

            for (const { label } of sectionCases) {
                fireEvent.click(screen.getByRole("tab", { name: label }));
                expect(screen.getByRole("region", { name: "エクスポートに必要な項目" })).toBeVisible();
            }
        });

        it.each([
            { label: "姓", patch: { lastName: "" } },
            { label: "名", patch: { firstName: "" } },
        ])("別のタブで「$label を入力」を押すと、基本のタブの入力欄にカーソルを移すこと", async ({ label, patch }) => {
            respondWithout(patch);
            await renderLoaded();
            fireEvent.click(screen.getByRole("tab", { name: "職歴" }));

            fireEvent.click(screen.getByRole("button", { name: `${label}を入力` }));

            expect(screen.getByRole("textbox", { name: new RegExp(`^${label}`) })).toHaveFocus();
        });

        it("「日付を入力」を押すと、基本のタブの日付の入力欄にカーソルを移すこと", async () => {
            respondWithout({ date: "" });
            await renderLoaded();
            fireEvent.click(screen.getByRole("tab", { name: "職歴" }));

            fireEvent.click(screen.getByRole("button", { name: "日付を入力" }));

            await waitFor(() =>
                expect(screen.getByRole("group", { name: /^日付/ })).toContainElement(
                    document.activeElement as HTMLElement,
                ),
            );
        });

        it.each([
            { narrow: true, times: 1 },
            { narrow: false, times: 0 },
        ])(
            "「自己PRを入力」を押すと入力画面を表示し、縦に並ぶ幅($narrow)のときだけ、入力画面までスクロールすること",
            async ({ narrow, times }) => {
                setNarrow(narrow);
                const scrollIntoView = vi.spyOn(Element.prototype, "scrollIntoView").mockImplementation(() => {});
                respondWithout({ selfPromotions: [] });
                renderContainer();
                const button = await screen.findByRole("button", { name: "自己PRを入力" });
                scrollIntoView.mockClear();

                fireEvent.click(button);

                expect(screen.getByRole("textbox", { name: /^タイトル/ })).toBeVisible();
                expect(scrollIntoView).toHaveBeenCalledTimes(times);
            },
        );
    });

    describe("一覧の操作で入力画面までスクロールする", () => {
        let shownNames: string[];

        const setup = async (narrow: boolean, overrides: Partial<Resume> = {}) => {
            setNarrow(narrow);
            shownNames = [];
            vi.spyOn(Element.prototype, "scrollTo").mockImplementation(() => {});
            vi.spyOn(Element.prototype, "scrollIntoView").mockImplementation(function (this: Element) {
                shownNames.push(
                    this.querySelector<HTMLInputElement>("input[type=text], input:not([type])")?.value ?? "",
                );
            });
            respondTo("GET", (url) =>
                url === "/api/resumes/resume-1"
                    ? Promise.resolve(createApiResponse({ ...fullResume(), ...overrides }))
                    : defaultResponse(url, "GET"),
            );
            renderContainer();
            await waitFor(() => expect(store().resume).not.toBeNull());
            shownNames = [];
        };

        const operations = [
            { name: "一覧の項目を選択する", section: "career", button: /^Company A(?!を)/, shown: "Company A" },
            { name: "新規追加を押す", section: "career", button: "新規追加", shown: "新しい職歴" },
            { name: "プロジェクトを複製する", section: "project", button: "Project Aを複製", shown: "Company A" },
        ] as const;

        it.each(operations)(
            "縦に並ぶ幅で $name と、入力画面を描画してからスクロールすること",
            async ({ section, button, shown }) => {
                await setup(true);
                act(() => store().setActiveSection(section));

                fireEvent.click(screen.getByRole("button", { name: button }));

                expect(shownNames).toEqual([shown]);
            },
        );

        it.each(operations)("横に並ぶ幅で $name ときは、スクロールしないこと", async ({ section, button }) => {
            await setup(false);
            act(() => store().setActiveSection(section));

            fireEvent.click(screen.getByRole("button", { name: button }));

            expect(store().activeEntryId).not.toBeNull();
            expect(shownNames).toEqual([]);
        });

        it("選択中の項目を再度押したときも、スクロールすること", async () => {
            await setup(true);
            selectEntry("career", "career-1");

            fireEvent.click(screen.getByRole("button", { name: /^Company A(?!を)/ }));

            expect(shownNames).toEqual(["Company A"]);
        });

        it("0件のときの追加のボタンを押したときも、スクロールすること", async () => {
            await setup(true, { careers: [] });
            act(() => store().setActiveSection("career"));
            expect(screen.getByText("「職歴を追加」を押すと、ここに入力項目が表示されます。")).toBeInTheDocument();

            fireEvent.click(screen.getByRole("button", { name: "職歴を追加" }));

            expect(shownNames).toEqual(["新しい職歴"]);
        });
    });

    it("入力画面に、「保存」と「削除」のボタンを表示しないこと", async () => {
        await renderLoaded();
        const buttonNames = () => screen.getAllByRole("button").map((button) => button.textContent);
        act(() => store().addDirtyEntryId(BASIC_INFO_ENTRY_ID));
        expect(buttonNames()).not.toContainEqual(expect.stringMatching(/^(保存|削除)$/));

        for (const { section, id } of sectionCases) {
            selectEntry(section, id);
            expect(buttonNames()).not.toContainEqual(expect.stringMatching(/^(保存|削除)$/));
        }
    });
});
