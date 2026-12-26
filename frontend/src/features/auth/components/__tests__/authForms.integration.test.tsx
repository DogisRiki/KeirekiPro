import { screen, waitFor, within } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

vi.mock("@/hooks", () => ({
    getUserInfo: vi.fn(),
}));

import { paths } from "@/config/paths";
import {
    LoginContainer,
    LoginForm,
    LoginMethods,
    RequestPasswordResetContainer,
    ResetPasswordContainer,
    TwoFactorContainer,
    UserRegisterContainer,
} from "@/features/auth";
import { getUserInfo } from "@/hooks";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import {
    createApiResponse,
    getBrandIcons,
    getIconSize,
    installPasskeyMock,
    readRequest,
    removePasskeyMock,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";
import type { User } from "@/types";

const user: User = {
    id: "user-1",
    email: "test-user@example.com",
    username: "test-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: [],
    roles: [],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

const loginMethodsProps = {
    passkeySupported: true,
    onPasskeyLogin: vi.fn(),
    onOidcLogin: vi.fn(),
    onUsePassword: vi.fn(),
};

describe("auth forms", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.mocked(getUserInfo).mockReset();
    });

    afterEach(removePasskeyMock);

    it("LoginContainerはログイン成功後に認証ストアを更新し職務経歴書一覧へ遷移すること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse("", 200));
        vi.mocked(getUserInfo).mockResolvedValueOnce(user);

        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path={paths.login} element={<LoginContainer />} />
                <Route path={paths.resume.list} element={<div>resume list destination</div>} />
            </Routes>,
            { route: paths.login },
        );

        await uiUser.click(screen.getByRole("button", { name: "パスワードでログイン" }));
        await uiUser.type(screen.getByLabelText("メールアドレス"), "test-user@example.com");
        await uiUser.type(screen.getByLabelText("パスワード"), "pass1234");
        await uiUser.click(screen.getByRole("button", { name: "ログイン" }));

        expect(await screen.findByText("resume list destination")).toBeInTheDocument();
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/login",
            method: "POST",
            body: {
                email: "test-user@example.com",
                password: "pass1234",
            },
            accept: DEFAULT_ACCEPT,
        });
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
        expect(useUserAuthStore.getState().user).toEqual(user);
    });

    it("LoginFormはloading中に送信できずfield errorが表示されること", () => {
        useErrorMessageStore.setState({
            message: "ログインに失敗しました。",
            errors: {
                email: ["メールアドレスを入力してください。"],
                password: ["パスワードを入力してください。"],
            },
        });

        renderWithProviders(
            <LoginForm
                email=""
                password=""
                onEmailChange={vi.fn()}
                onPasswordChange={vi.fn()}
                onSubmit={vi.fn()}
                onUseOtherMethods={vi.fn()}
                loading
            />,
        );

        expect(screen.getByRole("button", { name: "ログイン" })).toBeDisabled();
        expect(screen.getByText(/メールアドレスを入力してください。/)).toBeInTheDocument();
        expect(screen.getByText(/パスワードを入力してください。/)).toBeInTheDocument();
    });

    it.each(["Googleでログイン", "GitHubでログイン"])(
        "LoginMethodsの%sのボタンの記号は読み上げられないこと",
        (name) => {
            renderWithProviders(<LoginMethods {...loginMethodsProps} />);

            const button = screen.getByRole("button", { name });
            const [icon] = getBrandIcons(button);
            expect(icon).not.toHaveAccessibleName();
            expect(within(button).queryAllByRole("img")).toHaveLength(0);
        },
    );

    it.each(["Googleでログイン", "GitHubでログイン"])(
        "LoginMethodsの%sのボタンの記号の大きさは文字と同じであること",
        (name) => {
            renderWithProviders(<LoginMethods {...loginMethodsProps} />);

            const [icon] = getBrandIcons(screen.getByRole("button", { name }));
            expect(getIconSize(icon)).toEqual({ width: "1em", height: "1em" });
        },
    );

    it("UserRegisterContainerは規約同意後に登録しログイン画面へ遷移してsuccess通知を設定すること", async () => {
        installPasskeyMock();
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 202));

        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path={paths.register} element={<UserRegisterContainer />} />
                <Route path={paths.login} element={<div>login destination</div>} />
            </Routes>,
            { route: paths.register },
        );

        const submitButton = screen.getByRole("button", { name: "登録" });
        expect(submitButton).toBeDisabled();
        expect(screen.getAllByRole("textbox")).toHaveLength(1);
        expect(screen.queryByLabelText(/パスワード/)).not.toBeInTheDocument();

        await uiUser.type(screen.getByRole("textbox", { name: /メールアドレス/ }), "new-user@example.com");
        await uiUser.click(screen.getByRole("checkbox", { name: /利用規約/ }));
        await uiUser.click(screen.getByRole("checkbox", { name: /プライバシーポリシー/ }));
        await uiUser.click(submitButton);

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/register",
            method: "POST",
            body: {
                email: "new-user@example.com",
                adminMailOptIn: true,
            },
            accept: DEFAULT_ACCEPT,
        });
        expect(useNotificationStore.getState()).toMatchObject({
            type: "success",
            isShow: true,
        });
    });

    it("RequestPasswordResetContainerは送信後にsuccess通知を設定すること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { user: uiUser } = renderWithProviders(<RequestPasswordResetContainer />);

        await uiUser.type(screen.getByRole("textbox", { name: /メールアドレス/ }), "reset@example.com");
        await uiUser.click(screen.getByRole("button", { name: "送信" }));

        await waitFor(() =>
            expect(readRequest(publicFetch)).toEqual({
                url: "/api/auth/password/reset/request",
                method: "POST",
                body: {
                    email: "reset@example.com",
                },
                accept: DEFAULT_ACCEPT,
            }),
        );
        expect(useNotificationStore.getState()).toMatchObject({
            message: "パスワードリセット用メールを送信しました。",
            type: "success",
            isShow: true,
        });
    });

    it("ResetPasswordContainerはtoken検証後にパスワード変更しログイン画面へ遷移すること", async () => {
        vi.mocked(publicFetch)
            .mockResolvedValueOnce(createApiResponse(undefined, 204))
            .mockResolvedValueOnce(createApiResponse({ passkeyRegistrationToken: null }));

        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path={paths.password.reset} element={<ResetPasswordContainer />} />
                <Route path={paths.login} element={<div>login destination</div>} />
            </Routes>,
            { route: "/password/reset/reset-token" },
        );

        await screen.findByPlaceholderText("新しいパスワード");
        await uiUser.type(screen.getByPlaceholderText("新しいパスワード"), "new-pass123");
        await uiUser.type(screen.getByPlaceholderText("新しいパスワード(確認)"), "new-pass123");
        await uiUser.click(screen.getByRole("button", { name: "パスワードを変更" }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(readRequest(publicFetch, 0)).toEqual({
            url: "/api/auth/password/reset/verify",
            method: "POST",
            body: {
                token: "reset-token",
            },
            accept: DEFAULT_ACCEPT,
        });
        expect(readRequest(publicFetch, 1)).toEqual({
            url: "/api/auth/password/reset",
            method: "POST",
            body: {
                token: "reset-token",
                password: "new-pass123",
                confirmPassword: "new-pass123",
            },
            accept: DEFAULT_ACCEPT,
        });
    });

    it("TwoFactorContainerは6桁入力後に認証しログイン状態を反映して一覧へ遷移すること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 200));
        vi.mocked(getUserInfo).mockResolvedValueOnce(user);

        const { user: uiUser } = renderWithProviders(
            <Routes>
                <Route path={paths.twoFactor} element={<TwoFactorContainer />} />
                <Route path={paths.resume.list} element={<div>resume list destination</div>} />
            </Routes>,
            { route: paths.twoFactor },
        );

        const submitButton = screen.getByRole("button", { name: "認証" });
        expect(submitButton).toBeDisabled();

        await uiUser.type(screen.getByRole("textbox"), "123456");
        await uiUser.click(submitButton);

        expect(await screen.findByText("resume list destination")).toBeInTheDocument();
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/2fa/verify",
            method: "POST",
            body: { code: "123456" },
            accept: DEFAULT_ACCEPT,
        });
        expect(useUserAuthStore.getState().user).toEqual(user);
    });
});
