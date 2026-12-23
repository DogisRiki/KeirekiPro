import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 利用者の情報の取得と保存の要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { paths } from "@/config/paths";
import { SettingUserContainer } from "@/features/user";
import { ApiError, type ApiResponse, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { createApiResponse, readRequest, renderWithDataRouter, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const baseUser: User = {
    id: "user-1",
    email: "user@example.com",
    username: "current-user",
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

const isUserInfoRequest = (url: string, method: string | undefined) => url === "/api/users/me" && method === "GET";

// 設定の画面は、開くと利用者の情報を取り直す。その答えはサーバーの今の利用者で返し、保存の要求には積んだ答えを順に返す
let serverUser: User = baseUser;
const queuedResponses: (ApiResponse<unknown> | ApiError | Promise<ApiResponse<unknown>>)[] = [];

const sentBodies = () =>
    vi
        .mocked(protectedFetch)
        .mock.calls.map((_, index) => readRequest(protectedFetch, index))
        .filter((request) => !isUserInfoRequest(request.url, request.method))
        .map((request) => [...(request.body as FormData).entries()]);

const signIn = (overrides: Partial<User> = {}) => {
    serverUser = { ...baseUser, ...overrides };
    useUserAuthStore.getState().setLogin(serverUser);
};

const renderSettings = (route: string = paths.user) =>
    renderWithDataRouter(
        [
            { path: paths.user, element: <SettingUserContainer /> },
            { path: "/other", element: <div>other destination</div> },
        ],
        { route },
    );

type Router = ReturnType<typeof renderSettings>["router"];

/** 画面を移る。-1 はブラウザの「戻る」 */
const moveTo = (router: Router, to: string | -1) =>
    act(async () => {
        await (to === -1 ? router.navigate(to) : router.navigate(to));
    });

const createDeferred = () => {
    let resolve: (response: ApiResponse<unknown>) => void = () => {};
    let reject: (error: ApiError) => void = () => {};
    const promise = new Promise<ApiResponse<unknown>>((onResolve, onReject) => {
        resolve = onResolve;
        reject = onReject;
    });
    return { promise, resolve, reject };
};

const usernameField = () => screen.getByRole("textbox", { name: /ユーザー名/ });
const tab = (name: string) => screen.getByRole("tab", { name });
const chooseImage = (name = "me.png") =>
    fireEvent.change(screen.getByDisplayValue(""), {
        target: { files: [new File(["image"], name, { type: "image/png" })] },
    });
const leaveDialog = () => screen.queryByRole("dialog", { name: "このページを離れますか？" });

/** 種類ごとの、その種類でだけ見える設定 */
const SETTINGS_BY_TAB = {
    プロフィール: () => screen.queryByRole("textbox", { name: /ユーザー名/ }),
    ログイン方法: () => screen.queryByRole("switch", { name: "二段階認証" }),
    お知らせと退会: () => screen.queryByRole("switch", { name: "お知らせメール" }),
};

const expectOnlyTabOpen = (name: string) => {
    expect(tab(name)).toHaveAttribute("aria-selected", "true");
    expect(screen.getByRole("tabpanel", { name })).toBeInTheDocument();
    const visible = Object.entries(SETTINGS_BY_TAB)
        .filter(([, query]) => query() !== null)
        .map(([key]) => key);
    expect(visible).toEqual([name]);
    // 「保存」で反映する設定は「プロフィール」にだけある
    expect(screen.queryAllByRole("button", { name: "保存" })).toHaveLength(name === "プロフィール" ? 1 : 0);
};

describe("SettingUserContainer", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        signIn();
        queuedResponses.length = 0;
        vi.spyOn(URL, "createObjectURL").mockReturnValue("blob:preview");
        vi.spyOn(URL, "revokeObjectURL").mockImplementation(() => {});
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(async (url, options) => {
            if (isUserInfoRequest(url, options.method)) return createApiResponse(serverUser);
            const response = queuedResponses.shift();
            if (response instanceof ApiError) throw response;
            return response;
        });
    });

    describe("種類の切り替え", () => {
        it("選んだ種類の設定だけを出すこと", async () => {
            const { user } = renderSettings();

            expectOnlyTabOpen("プロフィール");
            await user.click(tab("ログイン方法"));
            expectOnlyTabOpen("ログイン方法");
            await user.click(tab("お知らせと退会"));
            expectOnlyTabOpen("お知らせと退会");
            expect(screen.getByText("重要なお知らせは必ず届きます")).toBeInTheDocument();
            expect(screen.getByRole("button", { name: "退会" })).toBeInTheDocument();
            await user.click(tab("プロフィール"));
            expectOnlyTabOpen("プロフィール");
        });

        it.each([
            ["/user", "プロフィール"],
            ["/user?tab=login", "ログイン方法"],
            ["/user?tab=notice", "お知らせと退会"],
            ["/user?tab=unknown", "プロフィール"],
        ])("%s を開くと「%s」を出すこと", (route, name) => {
            renderSettings(route);

            expectOnlyTabOpen(name);
        });

        it("ほかの画面からブラウザの「戻る」で戻ると直前に開いていた種類を出し、もう一度戻ると設定の前の画面に戻ること", async () => {
            const { user, router } = renderSettings("/other");
            await moveTo(router, paths.user);
            await user.click(tab("ログイン方法"));
            await user.click(tab("お知らせと退会"));
            await moveTo(router, "/other");

            await moveTo(router, -1);
            expectOnlyTabOpen("お知らせと退会");

            await moveTo(router, -1);
            expect(screen.getByText("other destination")).toBeInTheDocument();
        });
    });

    describe("スイッチの設定", () => {
        const cases = [
            {
                name: "二段階認証",
                route: "/user?tab=login",
                key: "twoFactorAuthEnabled",
                before: false,
                message: "二段階認証を有効にしました。",
            },
            {
                name: "お知らせメール",
                route: "/user?tab=notice",
                key: "adminMailOptIn",
                before: true,
                message: "お知らせメールの受信を無効にしました。",
            },
        ] as const;

        const expectChecked = (name: string, checked: boolean) => {
            const toggle = screen.getByRole("switch", { name });
            if (checked) expect(toggle).toBeChecked();
            else expect(toggle).not.toBeChecked();
        };

        it.each(cases)(
            "$name は、押すとその設定だけをすぐに送り、成功を知らせること",
            async ({ name, route, key, before, message }) => {
                queuedResponses.push(createApiResponse({ ...baseUser, [key]: !before }));
                const { user } = renderSettings(route);
                expectChecked(name, before);

                await user.click(screen.getByRole("switch", { name }));

                await waitFor(() =>
                    expect(useNotificationStore.getState()).toMatchObject({ message, type: "success", isShow: true }),
                );
                expect(sentBodies()).toEqual([[[key, String(!before)]]]);
                expectChecked(name, !before);
                expect(useUserAuthStore.getState().user?.[key]).toBe(!before);
            },
        );

        it.each(cases.flatMap((item) => [400, 500].map((status) => ({ ...item, status }))))(
            "$name は、サーバーが $status を返すと元の向きに戻し、成功を知らせないこと",
            async ({ name, route, before, status }) => {
                const deferred = createDeferred();
                queuedResponses.push(deferred.promise);
                const { user } = renderSettings(route);

                await user.click(screen.getByRole("switch", { name }));
                await waitFor(() => expectChecked(name, !before));
                await act(async () => deferred.reject(new ApiError(status, null, new Headers())));

                await waitFor(() => expectChecked(name, before));
                expect(useNotificationStore.getState().isShow).toBe(false);
            },
        );

        it("答えを待つ間に続けて押すと、最後に押した向きを出し、前の答えが届いてから次の要求を送ること", async () => {
            const deferred = createDeferred();
            queuedResponses.push(deferred.promise, createApiResponse(baseUser));
            const { user } = renderSettings("/user?tab=login");
            const toggle = screen.getByRole("switch", { name: "二段階認証" });

            await user.click(toggle);
            await waitFor(() => expect(sentBodies()).toHaveLength(1));
            expect(toggle).toBeChecked();
            await user.click(toggle);

            await waitFor(() => expect(toggle).not.toBeChecked());
            expect(sentBodies()).toHaveLength(1);
            await act(async () => deferred.resolve(createApiResponse({ ...baseUser, twoFactorAuthEnabled: true })));
            await waitFor(() => expect(useNotificationStore.getState().message).toBe("二段階認証を無効にしました。"));
            expect(toggle).not.toBeChecked();
            expect(sentBodies()).toEqual([[["twoFactorAuthEnabled", "true"]], [["twoFactorAuthEnabled", "false"]]]);
        });

        it("「保存」の答えを待つ間に押した2つのスイッチも反映し、保存した内容を残すこと", async () => {
            const deferred = createDeferred();
            const saved = { ...baseUser, username: "current-user-edited", profileImage: "https://e.com/a.png" };
            queuedResponses.push(
                deferred.promise,
                createApiResponse({ ...saved, twoFactorAuthEnabled: true }),
                createApiResponse({ ...saved, twoFactorAuthEnabled: true, adminMailOptIn: false }),
            );
            const { user, router } = renderSettings();
            await user.type(usernameField(), "-edited");
            chooseImage();
            await user.click(screen.getByRole("button", { name: "保存" }));

            await user.click(tab("ログイン方法"));
            await user.click(screen.getByRole("switch", { name: "二段階認証" }));
            await waitFor(() => expectChecked("二段階認証", true));
            await user.click(tab("お知らせと退会"));
            await user.click(screen.getByRole("switch", { name: "お知らせメール" }));
            await waitFor(() => expectChecked("お知らせメール", false));
            await act(async () => deferred.resolve(createApiResponse(saved)));

            await waitFor(() => expect(sentBodies()).toHaveLength(3));
            expect(sentBodies().slice(1)).toEqual([[["twoFactorAuthEnabled", "true"]], [["adminMailOptIn", "false"]]]);
            await waitFor(() =>
                expect(useUserAuthStore.getState().user).toMatchObject({
                    username: "current-user-edited",
                    twoFactorAuthEnabled: true,
                    adminMailOptIn: false,
                }),
            );
            // 保存に成功した画像は、保存していない変更として残らない
            await moveTo(router, "/other");
            expect(await screen.findByText("other destination")).toBeInTheDocument();
        });

        it.each([
            [
                "通知で知らせる失敗",
                () => useNotificationStore.getState().setNotification("失敗", "error"),
                "失敗\nお知らせメールの受信を無効にしました。",
                "error",
                null,
            ],
            [
                "画面に出す失敗",
                () => useErrorMessageStore.getState().setErrors({ message: "失敗", errors: {} }),
                "お知らせメールの受信を無効にしました。",
                "success",
                "失敗",
            ],
        ])(
            "前の設定の%sを残したまま、あとから反映した設定の成功も知らせること",
            async (_, notifyFailure, message, type, errorMessage) => {
                const deferred = createDeferred();
                queuedResponses.push(deferred.promise, createApiResponse({ ...baseUser, adminMailOptIn: false }));
                const { user } = renderSettings("/user?tab=login");
                await user.click(screen.getByRole("switch", { name: "二段階認証" }));
                await user.click(tab("お知らせと退会"));
                await user.click(screen.getByRole("switch", { name: "お知らせメール" }));

                await act(async () => {
                    notifyFailure();
                    deferred.reject(new ApiError(500, null, new Headers()));
                });

                await waitFor(() => expect(useUserAuthStore.getState().user?.adminMailOptIn).toBe(false));
                expect(useNotificationStore.getState()).toMatchObject({ message, type, isShow: true });
                expect(useErrorMessageStore.getState().message).toBe(errorMessage);
                await user.click(tab("ログイン方法"));
                expectChecked("二段階認証", false);

                // 前の知らせが残っていても、次に押したときは、その操作の結果だけを知らせる
                queuedResponses.push(
                    createApiResponse({ ...baseUser, twoFactorAuthEnabled: true, adminMailOptIn: false }),
                );
                await user.click(screen.getByRole("switch", { name: "二段階認証" }));
                await waitFor(() =>
                    expect(useNotificationStore.getState().message).toBe("二段階認証を有効にしました。"),
                );
            },
        );

        it("前の設定が反映され、あとの設定が失敗したときは、どちらの結果も知らせること", async () => {
            const [first, second] = [createDeferred(), createDeferred()];
            queuedResponses.push(first.promise, second.promise);
            const { user } = renderSettings("/user?tab=login");
            await user.click(screen.getByRole("switch", { name: "二段階認証" }));
            await user.click(tab("お知らせと退会"));
            await user.click(screen.getByRole("switch", { name: "お知らせメール" }));

            await act(async () => first.resolve(createApiResponse({ ...baseUser, twoFactorAuthEnabled: true })));
            await waitFor(() => expect(sentBodies()).toHaveLength(2));
            await act(async () => {
                useNotificationStore.getState().setNotification("失敗", "error");
                second.reject(new ApiError(500, null, new Headers()));
            });

            await waitFor(() =>
                expect(useNotificationStore.getState()).toMatchObject({
                    message: "失敗\n二段階認証を有効にしました。",
                    type: "error",
                    isShow: true,
                }),
            );
            expectChecked("お知らせメール", true);
        });

        it("更新の前に読み始めた利用者の情報があとから届いても、更新したスイッチを元に戻さないこと", async () => {
            const staleResponse = createDeferred();
            vi.mocked(protectedFetch).mockImplementation(async (url, options) =>
                isUserInfoRequest(url, options.method)
                    ? staleResponse.promise
                    : createApiResponse({ ...baseUser, twoFactorAuthEnabled: true }),
            );
            const { user } = renderSettings("/user?tab=login");
            const toggle = screen.getByRole("switch", { name: "二段階認証" });

            await user.click(toggle);
            await waitFor(() => expect(useNotificationStore.getState().isShow).toBe(true));
            await act(async () => {
                staleResponse.resolve(createApiResponse(baseUser));
                // TanStack Query は、届いた答えを setTimeout のあとに画面へ伝える
                await new Promise((resolve) => setTimeout(resolve, 10));
            });

            expect(toggle).toBeChecked();
        });

        it("保存していないユーザー名があっても、スイッチの設定だけを送り、ユーザー名の変更を残すこと", async () => {
            queuedResponses.push(createApiResponse({ ...baseUser, adminMailOptIn: false }));
            const { user } = renderSettings();
            await user.type(usernameField(), "-edited");

            await user.click(tab("お知らせと退会"));
            await user.click(screen.getByRole("switch", { name: "お知らせメール" }));
            await waitFor(() => expect(sentBodies()).toEqual([[["adminMailOptIn", "false"]]]));
            await waitFor(() => expect(useNotificationStore.getState().isShow).toBe(true));
            await user.click(tab("プロフィール"));

            expect(usernameField()).toHaveValue("current-user-edited");
        });

        it("サーバーから届いた受信の設定を出し、変えられなかった理由をスイッチの行に出すこと", async () => {
            serverUser = { ...baseUser, adminMailOptIn: false };
            renderSettings("/user?tab=notice");

            await waitFor(() => expectChecked("お知らせメール", false));
            act(() => {
                useErrorMessageStore.setState({
                    message: null,
                    errors: { adminMailOptIn: ["受信の設定が正しくありません。"] },
                });
            });

            const error = screen.getByText(/受信の設定が正しくありません。/);
            const optIn = screen.getByRole("switch", { name: "お知らせメール" });
            expect(optIn.compareDocumentPosition(error) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
            expect(
                screen.getByRole("button", { name: "退会" }).compareDocumentPosition(error) &
                    Node.DOCUMENT_POSITION_PRECEDING,
            ).toBeTruthy();
        });
    });

    describe("保存していない変更", () => {
        it("種類を切り替えても、ユーザー名と画像を残し、離れてよいかを尋ねないこと", async () => {
            const { user } = renderSettings();
            await user.type(usernameField(), "-edited");
            chooseImage();

            await user.click(tab("ログイン方法"));
            expect(leaveDialog()).not.toBeInTheDocument();
            await user.click(tab("プロフィール"));

            expect(usernameField()).toHaveValue("current-user-edited");
            expect(screen.getByRole("img", { name: "プロフィール画像" })).toHaveAttribute("src", "blob:preview");
            expect(URL.revokeObjectURL).not.toHaveBeenCalled();
        });

        it("ほかの画面へ移る前に尋ね、「いいえ」なら変更を残して留まり、「はい」なら移ること", async () => {
            const { user, router } = renderSettings();
            await user.type(usernameField(), "-edited");

            await moveTo(router, "/other");
            await user.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "いいえ" }));
            await waitFor(() => expect(leaveDialog()).not.toBeInTheDocument());
            expect(usernameField()).toHaveValue("current-user-edited");

            await moveTo(router, "/other");
            await user.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "はい" }));
            expect(await screen.findByText("other destination")).toBeInTheDocument();
        });

        it("画像だけを選んだときも、「ログイン方法」に切り替えたあとでも、移る前に尋ねること", async () => {
            const { user, router } = renderSettings();
            chooseImage();
            await user.click(tab("ログイン方法"));

            await moveTo(router, "/other");

            expect(leaveDialog()).toBeInTheDocument();
        });

        it("変更が無いときと、元のユーザー名に戻したときは、尋ねずに移ること", async () => {
            const { user, router } = renderSettings();
            await user.type(usernameField(), "a");
            await user.type(usernameField(), "{Backspace}");
            expect(usernameField()).toHaveValue("current-user");

            await moveTo(router, "/other");

            expect(await screen.findByText("other destination")).toBeInTheDocument();
        });

        it("保存に成功したら、変えた項目だけを送り、尋ねずに移ること", async () => {
            queuedResponses.push(
                createApiResponse({
                    ...baseUser,
                    username: "current-user-edited",
                    profileImage: "https://e.com/a.png",
                }),
            );
            const { user, router } = renderSettings();
            await user.type(usernameField(), "-edited");
            chooseImage();

            await user.click(screen.getByRole("button", { name: "保存" }));

            await waitFor(() =>
                expect(screen.getByRole("img", { name: "プロフィール画像" })).toHaveAttribute(
                    "src",
                    "https://e.com/a.png",
                ),
            );
            expect(sentBodies()).toEqual([
                [
                    ["username", "current-user-edited"],
                    ["profileImage", expect.any(File)],
                ],
            ]);
            await moveTo(router, "/other");
            expect(await screen.findByText("other destination")).toBeInTheDocument();
        });

        it("保存に失敗したら、変更を残し、移る前に尋ねること", async () => {
            queuedResponses.push(new ApiError(500, null, new Headers()));
            const { user, router } = renderSettings();
            await user.type(usernameField(), "-edited");

            await user.click(screen.getByRole("button", { name: "保存" }));
            await waitFor(() => expect(sentBodies()).toHaveLength(1));
            await waitFor(() => expect(screen.getByRole("button", { name: "保存" })).toBeEnabled());
            expect(usernameField()).toHaveValue("current-user-edited");

            await moveTo(router, "/other");
            expect(leaveDialog()).toBeInTheDocument();
        });

        it("保存の答えを待つ間に続けて変えたユーザー名は、保存していない変更として残すこと", async () => {
            const deferred = createDeferred();
            queuedResponses.push(deferred.promise);
            const { user } = renderSettings();
            await user.type(usernameField(), "-1");
            await user.click(screen.getByRole("button", { name: "保存" }));
            expect(screen.getByRole("button", { name: "保存" })).toBeDisabled();

            await user.type(usernameField(), "2");
            await act(async () => deferred.resolve(createApiResponse({ ...baseUser, username: "current-user-1" })));

            await waitFor(() => expect(screen.getByRole("button", { name: "保存" })).toBeEnabled());
            expect(usernameField()).toHaveValue("current-user-12");
        });
    });

    describe("設定を変えられない理由", () => {
        it("メールアドレスの確認が済んでいないと、二段階認証を押せず、そばの文から「プロフィール」へ移れること", async () => {
            signIn({ emailVerified: false });
            const { user } = renderSettings("/user?tab=login");

            expect(screen.getByRole("switch", { name: "二段階認証" })).toBeDisabled();
            expect(screen.getByText("メールアドレスの確認").parentElement).toHaveTextContent(
                "メールアドレスの確認が必要",
            );
            await user.click(screen.getByRole("button", { name: "メールアドレスの確認" }));

            expectOnlyTabOpen("プロフィール");
            expect(screen.getByRole("tabpanel")).toHaveFocus();
        });

        it.each<[string, Partial<User>, string]>([
            ["未設定", {}, "メールアドレスの設定"],
            ["確認待ち", { pendingEmail: "new@example.com" }, "メールアドレスの確認"],
        ])(
            "メールアドレスが%sで連携を解除できないと、理由の文から「プロフィール」へ移れること",
            async (_, overrides, label) => {
                signIn({
                    email: null,
                    emailVerified: false,
                    hasPassword: false,
                    authProviders: ["google"],
                    ...overrides,
                });
                const { user } = renderSettings("/user?tab=login");

                expect(screen.queryByRole("button", { name: "Googleの連携を解除する" })).not.toBeInTheDocument();
                const link = screen.getByRole("button", { name: label });
                expect(link.parentElement).toHaveTextContent(`解除には${label}が必要`);
                await user.click(link);

                expectOnlyTabOpen("プロフィール");
            },
        );
    });
});
