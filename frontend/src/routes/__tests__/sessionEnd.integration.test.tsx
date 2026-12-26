import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { createMemoryRouter } from "react-router";
import { RouterProvider } from "react-router/dom";
import { vi } from "vitest";

import { paths } from "@/config/paths";
import { useResumeStore } from "@/features/resume";
import { AppProvider } from "@/providers/AppProvider";
import { routes } from "@/routes/AppRouter";
import { useUserAuthStore } from "@/stores";
import { resetStoresAndMocks } from "@/test";
import type { User } from "@/types";
// 画面のファイルは、初めて出すときに読み込まれる。PC が重いと、読み込みがテストの待ち時間を超えて失敗するので、
// テストを始める前に読み込んでおく
import "@/pages/Login";
import "@/pages/Resume";
import "@/pages/ResumeList";

const API_URL = "http://localhost:8080/api";

const userA: User = {
    id: "user-a",
    email: "a@example.com",
    username: "利用者A",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};
const userB: User = { ...userA, id: "user-b", email: "b@example.com", username: "利用者B" };

/**
 * テストの全体を流して重いときは、ログインの画面が出るまでに既定の待ち時間の1秒を超えることがあるので、長く待つ
 */
const LOGIN_SCREEN_TIMEOUT = 5000;
/** テストの1件の待ち時間。ログインの画面を待つ時間に、ほかの操作の時間を足す */
const TEST_TIMEOUT = 15000;

const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const resumeListOf = (resumeName: string) => ({
    resumes: [
        {
            id: "resume-1",
            resumeName,
            createdAt: "2024-01-01T00:00:00.000Z",
            updatedAt: "2024-01-02T00:00:00.000Z",
            missingExportItemCount: 0,
        },
    ],
});

const resumeOf = (resumeName: string) => ({
    id: "resume-1",
    resumeName,
    date: "2024-01-01",
    lastName: "山田",
    firstName: "太郎",
    summary: "要約",
    createdAt: "2024-01-01T00:00:00.000Z",
    updatedAt: "2024-01-02T00:00:00.000Z",
    careers: [],
    projects: [],
    certifications: [],
    portfolios: [],
    snsPlatforms: [],
    selfPromotions: [],
});

describe("ログアウトしたあとの画面", { timeout: TEST_TIMEOUT }, () => {
    /** Cookie の代わりに、backend から見たログイン中の利用者を覚える */
    let session: User | null;
    /** 職務経歴書の一覧の答え。待たせるときは差し替える */
    let resumeList: () => Response | Promise<Response>;
    let resume: () => Response | Promise<Response>;
    let calls: string[];

    const renderApp = (path: string) => {
        const router = createMemoryRouter(routes, { initialEntries: [path] });
        render(
            <AppProvider>
                <RouterProvider router={router} />
            </AppProvider>,
        );
        return { router, user: userEvent.setup() };
    };

    const logout = async (user: ReturnType<typeof userEvent.setup>) => {
        await user.click(await screen.findByText(userA.username));
        await user.click(await screen.findByRole("menuitem", { name: /ログアウト/ }));
    };

    const openPasswordLogin = async (user: ReturnType<typeof userEvent.setup>) => {
        await user.click(
            await screen.findByRole("button", { name: "パスワードでログイン" }, { timeout: LOGIN_SCREEN_TIMEOUT }),
        );
        return screen.getByLabelText(/メールアドレス/);
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        session = userA;
        calls = [];
        resumeList = () => json(resumeListOf(`${session?.username}の経歴書`));
        vi.stubEnv("VITE_API_URL", API_URL);
        vi.stubGlobal(
            "fetch",
            vi.fn(async (url: string, init: RequestInit) => {
                const path = url.replace(API_URL, "");
                calls.push(`${init.method} ${path}`);
                if (path === "/auth/logout") {
                    session = null;
                    return new Response(null, { status: 204 });
                }
                if (path === "/auth/login") {
                    session = userB;
                    return json(null);
                }
                // ログインの画面が出す「全員」宛てのお知らせは、ログインしていなくても取れる
                if (path === "/public/notices") return json([]);
                if (!session) return json({}, 401);
                if (path === "/users/me") return json(session);
                if (path === "/notices/unread-count") return json({ count: 0 });
                return path === "/resumes/resume-1" ? resume() : resumeList();
            }),
        );
        useUserAuthStore.getState().setLogin(userA);
    });

    afterEach(() => {
        vi.unstubAllGlobals();
        vi.unstubAllEnvs();
    });

    it("前の利用者のデータを残さず、続けてログインした利用者のデータだけを出す", async () => {
        const { user, router } = renderApp(paths.resume.list);
        expect(await screen.findByText("利用者Aの経歴書")).toBeInTheDocument();
        useResumeStore.setState({ isDirty: true, activeEntryId: "career-1" });

        await logout(user);

        const email = await openPasswordLogin(user);
        expect(router.state.location.pathname).toBe(paths.login);
        expect(screen.queryByText(/利用者A/)).not.toBeInTheDocument();
        expect(useResumeStore.getState().isDirty).toBe(false);
        expect(useResumeStore.getState().activeEntryId).toBeNull();
        expect(window.localStorage.getItem("auth-storage")).not.toContain(userA.id);
        // 消したデータを、ログアウトしたあとに取り直さない。ログインの画面は「全員」宛てのお知らせだけを取る
        expect(calls.slice(calls.indexOf("POST /auth/logout") + 1)).toEqual(["GET /users/me", "GET /public/notices"]);

        // 次の利用者の一覧が届くまで、前の利用者の一覧を出さない
        let deliver!: () => void;
        resumeList = () =>
            new Promise((resolve) => {
                deliver = () => resolve(json(resumeListOf("利用者Bの経歴書")));
            });
        await user.type(email, userB.email ?? "");
        await user.type(screen.getByLabelText("パスワード", { selector: "input" }), "password");
        await user.click(screen.getByRole("button", { name: "ログイン" }));
        await waitFor(() => expect(deliver).toBeDefined());
        expect(await screen.findByText(userB.username)).toBeInTheDocument();
        expect(screen.queryByText(/利用者A/)).not.toBeInTheDocument();

        act(() => deliver());
        expect(await screen.findByText("利用者Bの経歴書")).toBeInTheDocument();
    });

    it("ログアウトの前に送った要求の答えが、次の利用者のログインのあとに届いても、画面に出さない", async () => {
        let deliverLate!: (response: Response) => void;
        resume = () =>
            new Promise((resolve) => {
                deliverLate = resolve;
            });
        const { user } = renderApp("/resume/resume-1");
        await waitFor(() => expect(deliverLate).toBeDefined());

        await logout(user);
        const email = await openPasswordLogin(user);
        resumeList = () => json(resumeListOf("利用者Bの経歴書"));
        await user.type(email, userB.email ?? "");
        await user.type(screen.getByLabelText("パスワード", { selector: "input" }), "password");
        await user.click(screen.getByRole("button", { name: "ログイン" }));
        expect(await screen.findByText("利用者Bの経歴書")).toBeInTheDocument();

        await act(async () => {
            deliverLate(json(resumeOf("利用者Aの経歴書")));
            await new Promise((done) => setTimeout(done, 20));
        });

        expect(useResumeStore.getState().resume).toBeNull();
        expect(screen.queryByText(/利用者A/)).not.toBeInTheDocument();
        expect(screen.getByText("利用者Bの経歴書")).toBeInTheDocument();
    });
});
