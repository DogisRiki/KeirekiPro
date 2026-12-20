import { act, render, screen, waitFor } from "@testing-library/react";
import type { ReactNode } from "react";
import { Suspense } from "react";
import type { RouteObject } from "react-router";
import { createMemoryRouter } from "react-router";
import { RouterProvider } from "react-router/dom";
import { vi } from "vitest";

/**
 * Google Analytics に送る中身を、送る部品を差し替えずに、window.dataLayer と足された script で確かめる。
 * useGoogleAnalytics.test.tsx は送る部品を差し替えているので、このファイルでは画面の枠と道筋も本物を使い、
 * 画面の中身と、ログインの判定だけを差し替える。
 */

vi.mock("@/routes/AppLoader", () => ({
    ProtectedLoader: async () => null,
    PublicLoader: async () => null,
}));

vi.mock("@/pages/LandingPage", async () => ({
    LandingPage: (await import("@/routes/__tests__/routeStubs")).createStubPage("LandingPage"),
}));
vi.mock("@/pages/Terms", async () => ({
    Terms: (await import("@/routes/__tests__/routeStubs")).createStubPage("Terms"),
}));
vi.mock("@/pages/Privacy", async () => ({
    Privacy: (await import("@/routes/__tests__/routeStubs")).createStubPage("Privacy"),
}));
vi.mock("@/pages/Login", async () => ({
    Login: (await import("@/routes/__tests__/routeStubs")).createStubPage("Login"),
}));
vi.mock("@/pages/ResetPassword", async () => ({
    ResetPassword: (await import("@/routes/__tests__/routeStubs")).createStubPage("ResetPassword"),
}));
vi.mock("@/pages/ResumeList", async () => ({
    ResumeList: (await import("@/routes/__tests__/routeStubs")).createStubPage("ResumeList"),
}));
vi.mock("@/pages/Contact", async () => ({
    Contact: (await import("@/routes/__tests__/routeStubs")).createStubPage("Contact"),
}));

const MEASUREMENT_ID = "G-TEST123";
const origin = window.location.origin;

/** 足された script と、足された先の要素 */
const addedScripts: { script: HTMLScriptElement; target: Node }[] = [];
const collectScripts = (records: MutationRecord[]) => {
    records.forEach((record) => {
        Array.from(record.addedNodes).forEach((node) => {
            if (node instanceof HTMLScriptElement) {
                addedScripts.push({ script: node, target: record.target });
            }
        });
    });
};
const observer = new MutationObserver(collectScripts);

/** window.dataLayer に積まれた呼び出しを、引数の配列の並びで読む */
const dataLayer = () =>
    (window as unknown as { dataLayer?: ArrayLike<unknown>[] }).dataLayer?.map((entry) => Array.from(entry));

const clearDataLayer = () => {
    const layer = (window as unknown as { dataLayer?: unknown[] }).dataLayer;
    if (layer) layer.length = 0;
};

/** 測定の ID を決めてから、アプリの入口と道筋を読み込み直す(読み込んだときに初期化が動く) */
const loadApp = async (measurementId: string) => {
    vi.stubEnv("VITE_GA_MEASUREMENT_ID", measurementId);
    vi.resetModules();
    const { AppProvider } = await import("@/providers/AppProvider");
    const { routes } = await import("@/routes/AppRouter");
    // ログインの判定を差し替えているので、ログインの状態はここで決める
    const { useUserAuthStore } = await import("@/stores");
    useUserAuthStore.setState({ isAuthenticated: true });
    // まだ知らされていない追加も読む
    collectScripts(observer.takeRecords());
    return { AppProvider, routes };
};

type LoadedApp = Awaited<ReturnType<typeof loadApp>>;

const openApp = ({ AppProvider, routes }: LoadedApp, path: string) => {
    const router = createMemoryRouter(routes as RouteObject[], { initialEntries: [path] });
    const Wrapper = ({ children }: { children: ReactNode }) => <AppProvider>{children}</AppProvider>;
    render(
        <Suspense fallback={<div>loading</div>}>
            <RouterProvider router={router} />
        </Suspense>,
        { wrapper: Wrapper },
    );
    return router;
};

const moveTo = async (router: ReturnType<typeof createMemoryRouter>, path: string, page: string) => {
    await act(async () => {
        await router.navigate(path);
    });
    expect(await screen.findByText(`page:${page}`)).toBeInTheDocument();
};

/** 画面の移動1回で送る呼び出し */
const pageView = (path: string) => [
    ["set", { page_location: `${origin}${path}` }],
    ["event", "page_view", { page_path: path, page_location: `${origin}${path}` }],
];

beforeAll(() => {
    observer.observe(document, { childList: true, subtree: true });
});

afterAll(() => {
    observer.disconnect();
});

beforeEach(() => {
    // ログインした画面の上部の帯は、読んでいないお知らせの数を取る。その要求にだけ、数は0と答える
    vi.stubGlobal(
        "fetch",
        vi.fn(async (url: string) => {
            if (url.endsWith("/notices/unread-count")) {
                return new Response(JSON.stringify({ count: 0 }), {
                    status: 200,
                    headers: { "Content-Type": "application/json" },
                });
            }
            throw new Error(`答えを決めていない要求: ${url}`);
        }),
    );
});

afterEach(() => {
    vi.unstubAllGlobals();
});

describe("Google Analytics の送信(送る部品を差し替えない)", () => {
    describe("測定の ID が無いとき", () => {
        it("測定の ID が無ければ何も読み込まない", async () => {
            const app = await loadApp("");

            const router = openApp(app, "/login");
            expect(await screen.findByText("page:Login")).toBeInTheDocument();
            await moveTo(router, "/resume/list", "ResumeList");

            expect(addedScripts).toEqual([]);
            expect(dataLayer()).toBeUndefined();
        });
    });

    describe("測定の ID があるとき", () => {
        let app: LoadedApp;

        beforeAll(async () => {
            // 最初に開いた画面が再設定の画面で、問い合わせの文字列と # のあとが付いている場合にする
            window.history.replaceState({}, "", "/password/reset/secret-token?from=mail#top");
            app = await loadApp(MEASUREMENT_ID);
            window.history.replaceState({}, "", "/");
        });

        it("初めの呼び出しの順と引数", () => {
            expect(addedScripts).toHaveLength(1);
            const [{ script, target }] = addedScripts;
            expect(script.src).toBe(`https://www.googletagmanager.com/gtag/js?id=${MEASUREMENT_ID}`);
            expect(script.async).toBe(true);
            expect(target).toBe(document.body);

            expect(dataLayer()).toEqual([
                ["js", expect.any(Date)],
                ["config", MEASUREMENT_ID, { send_page_view: false, page_location: `${origin}/password/reset/:token` }],
            ]);
        });

        describe("画面の移動", () => {
            beforeEach(() => {
                clearDataLayer();
            });

            it("最初の画面と利用規約と個人情報の扱いの画面では送らない", async () => {
                const router = openApp(app, "/");
                expect(await screen.findByText("page:LandingPage")).toBeInTheDocument();
                await moveTo(router, "/terms", "Terms");
                await moveTo(router, "/privacy", "Privacy");

                // 送る画面に移ると、その画面の分だけが積まれる
                await moveTo(router, "/login", "Login");
                await waitFor(() => expect(dataLayer()).toEqual(pageView("/login")));
            });

            it("画面の移動で set と page_view を送る", async () => {
                const router = openApp(app, "/login");
                expect(await screen.findByText("page:Login")).toBeInTheDocument();
                await waitFor(() => expect(dataLayer()).toEqual(pageView("/login")));

                await moveTo(router, "/resume/list", "ResumeList");
                await moveTo(router, "/contact", "Contact");

                await waitFor(() =>
                    expect(dataLayer()).toEqual([
                        ...pageView("/login"),
                        ...pageView("/resume/list"),
                        ...pageView("/contact"),
                    ]),
                );
                // 画面を移らなければ、もう送らない
                expect(screen.getByText("page:Contact")).toBeInTheDocument();
                expect(dataLayer()).toHaveLength(6);
            });

            it("問い合わせの文字列と # のあとを送らない", async () => {
                const router = openApp(app, "/login?redirect=%2Fbackup#form");
                expect(await screen.findByText("page:Login")).toBeInTheDocument();

                await moveTo(router, "/resume/list?page=2#top", "ResumeList");

                await waitFor(() => expect(dataLayer()).toEqual([...pageView("/login"), ...pageView("/resume/list")]));
            });

            it("再設定の画面では /password/reset/:token を送る", async () => {
                const router = openApp(app, "/login");
                expect(await screen.findByText("page:Login")).toBeInTheDocument();

                await moveTo(router, "/password/reset/secret-token?from=mail#top", "ResetPassword");

                await waitFor(() =>
                    expect(dataLayer()).toEqual([...pageView("/login"), ...pageView("/password/reset/:token")]),
                );
                expect(JSON.stringify(dataLayer())).not.toContain("secret-token");
            });
        });
    });
});
