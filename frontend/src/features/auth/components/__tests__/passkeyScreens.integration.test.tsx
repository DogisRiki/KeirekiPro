import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
    protectedFetch: vi.fn(),
}));

import { screen, waitFor } from "@testing-library/react";
import { Route, Routes, useLocation } from "react-router";

import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import type { PasskeyRegistrationState } from "@/features/auth";
import {
    LoginContainer,
    PasskeyEnrollmentContainer,
    PasskeyInviteContainer,
    PasskeyRegistrationContainer,
    RequestPasskeyEnrollmentContainer,
} from "@/features/auth";
import { ApiError, protectedFetch, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import {
    authenticationCredentialJson,
    createApiResponse,
    createCancelError,
    installPasskeyMock,
    passkeyCreationOptions,
    passkeyRequestOptions,
    readRequest,
    registrationCredentialJson,
    removePasskeyMock,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";
import type { User } from "@/types";

const user: User = {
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

const registeredUser: User = {
    ...user,
    hasPassword: false,
    passkeys: [{ id: "passkey-1", name: "Windows Hello", createdAt: "2026-12-01T09:00:00Z", lastUsedAt: null }],
};

const Destination = ({ name }: { name: string }) => {
    const { search, state } = useLocation() as {
        search: string;
        state: { errorResponse?: { message: string } } | null;
    };
    return (
        <div>
            {name}
            {search} destination:{state?.errorResponse?.message}
        </div>
    );
};

const destinations = (
    <>
        <Route path={paths.login} element={<Destination name="login" />} />
        <Route path={paths.resume.list} element={<Destination name="list" />} />
        <Route path={paths.user} element={<Destination name="user" />} />
    </>
);

const createError = (status: number, message: string) => new ApiError(status, { message, errors: {} }, new Headers());

describe("パスキーの画面", () => {
    let passkey: ReturnType<typeof installPasskeyMock>;

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        vi.mocked(protectedFetch).mockReset();
        passkey = installPasskeyMock();
    });

    afterEach(removePasskeyMock);

    describe("LoginContainer", () => {
        it("パスキーの署名を送ってログインし、一覧へ移すこと", async () => {
            vi.mocked(publicFetch)
                .mockResolvedValueOnce(createApiResponse(passkeyRequestOptions))
                .mockResolvedValueOnce(createApiResponse(undefined, 200));
            vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(registeredUser));

            const { user: uiUser } = renderWithProviders(
                <Routes>
                    <Route path={paths.login} element={<LoginContainer />} />
                    <Route path={paths.resume.list} element={<Destination name="list" />} />
                </Routes>,
                { route: paths.login },
            );
            await uiUser.click(screen.getByRole("button", { name: "パスキーでログイン" }));

            expect(await screen.findByText("list destination:")).toBeInTheDocument();
            expect(readRequest(publicFetch)).toMatchObject({ url: "/api/auth/passkey/login/options", method: "POST" });
            expect(readRequest(publicFetch, 1)).toMatchObject({
                url: "/api/auth/passkey/login",
                method: "POST",
                body: authenticationCredentialJson,
            });
            expect(useUserAuthStore.getState()).toMatchObject({ user: registeredUser, isAuthenticated: true });
        });
    });

    describe("PasskeyInviteContainer", () => {
        const renderInvite = () =>
            renderWithProviders(
                <Routes>
                    <Route path={paths.passkey.invite} element={<PasskeyInviteContainer />} />
                    {destinations}
                </Routes>,
                { route: paths.passkey.invite },
            );

        it("登録すると一覧へ移すこと", async () => {
            useUserAuthStore.getState().setLogin(user);
            vi.mocked(protectedFetch)
                .mockResolvedValueOnce(createApiResponse(passkeyCreationOptions))
                .mockResolvedValueOnce(createApiResponse(undefined, 204))
                .mockResolvedValueOnce(createApiResponse(registeredUser));

            const { user: uiUser } = renderInvite();
            await uiUser.click(screen.getByRole("button", { name: "パスキーを登録" }));

            expect(await screen.findByText("list destination:")).toBeInTheDocument();
            expect(useNotificationStore.getState().message).toBe(passkeyMessage.registered);
        });

        it("「あとで登録する」なら、何も送らずに一覧へ移すこと", async () => {
            useUserAuthStore.getState().setLogin(user);

            const { user: uiUser } = renderInvite();
            await uiUser.click(screen.getByRole("button", { name: "あとで登録する" }));

            expect(await screen.findByText("list destination:")).toBeInTheDocument();
            expect(protectedFetch).not.toHaveBeenCalled();
        });

        it("取り消したときは画面に残し、もう一度登録できること", async () => {
            useUserAuthStore.getState().setLogin(user);
            passkey.create.mockRejectedValue(createCancelError());
            vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(passkeyCreationOptions));

            const { user: uiUser } = renderInvite();
            await uiUser.click(screen.getByRole("button", { name: "パスキーを登録" }));

            await waitFor(() =>
                expect(useErrorMessageStore.getState().message).toBe(passkeyMessage.registrationFailed),
            );
            expect(screen.getByRole("button", { name: "パスキーを登録" })).toBeEnabled();
        });

        it("本人確認が要るときは、理由を伝えてユーザー設定の「ログイン方法」へ移すこと", async () => {
            useUserAuthStore.getState().setLogin(user);
            vi.mocked(protectedFetch).mockRejectedValueOnce(createError(403, passkeyMessage.reauthenticationRequired));

            const { user: uiUser } = renderInvite();
            await uiUser.click(screen.getByRole("button", { name: "パスキーを登録" }));

            expect(
                await screen.findByText(`user?tab=login destination:${passkeyMessage.reauthenticationRequired}`),
            ).toBeInTheDocument();
        });

        it("パスキーが登録済みの利用者と、パスキーを使えない端末では、案内を出さずに一覧へ移すこと", () => {
            useUserAuthStore.getState().setLogin(registeredUser);
            const { unmount } = renderInvite();
            expect(screen.getByText("list destination:")).toBeInTheDocument();
            unmount();

            useUserAuthStore.getState().setLogin(user);
            removePasskeyMock();
            renderInvite();
            expect(screen.getByText("list destination:")).toBeInTheDocument();
        });
    });

    describe("PasskeyRegistrationContainer", () => {
        const renderRegistration = (state: PasskeyRegistrationState | null) =>
            renderWithProviders(
                <Routes>
                    <Route path={paths.passkey.register} element={<PasskeyRegistrationContainer />} />
                    {destinations}
                </Routes>,
                { route: { pathname: paths.passkey.register, state } },
            );

        it("トークンを受け取っていなければ、ログイン画面へ移すこと", () => {
            renderRegistration(null);

            expect(screen.getByText("login destination:")).toBeInTheDocument();
        });

        it("管理者が登録すると、受け取ったトークンとパスキーを送り、ログインを終えて一覧へ移すこと", async () => {
            vi.mocked(publicFetch)
                .mockResolvedValueOnce(createApiResponse(passkeyCreationOptions))
                .mockResolvedValueOnce(createApiResponse(undefined, 200));
            vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(registeredUser));

            const { user: uiUser } = renderRegistration({ token: "admin-token", reason: "admin" });
            expect(screen.getByText(/管理者は、パスキーの登録が必要です。/)).toBeInTheDocument();
            expect(screen.queryByRole("button", { name: "あとで登録する" })).not.toBeInTheDocument();
            await uiUser.click(screen.getByRole("button", { name: "パスキーを登録" }));

            expect(await screen.findByText("list destination:")).toBeInTheDocument();
            expect(readRequest(publicFetch)).toMatchObject({
                url: "/api/auth/passkey/enrollment/options",
                body: { token: "admin-token" },
            });
            expect(readRequest(publicFetch, 1)).toMatchObject({
                url: "/api/auth/passkey/enrollment/complete",
                body: { token: "admin-token", credential: registrationCredentialJson },
            });
            expect(useUserAuthStore.getState()).toMatchObject({ user: registeredUser, isAuthenticated: true });
        });

        it("管理者がパスキーを使えない端末で開いたら、登録のボタンを出さず、ログアウトだけができること", async () => {
            removePasskeyMock();

            const { user: uiUser } = renderRegistration({ token: "admin-token", reason: "admin" });
            expect(screen.getByRole("alert")).toHaveTextContent("対応している端末でログインしてください。");
            expect(screen.queryByRole("button", { name: "パスキーを登録" })).not.toBeInTheDocument();
            await uiUser.click(screen.getByRole("button", { name: "ログアウト" }));

            expect(screen.getByText("login destination:")).toBeInTheDocument();
        });

        it("パスワードの再設定のあとは、あとで登録することもでき、登録したらログイン画面へ移すこと", async () => {
            vi.mocked(publicFetch)
                .mockResolvedValueOnce(createApiResponse(passkeyCreationOptions))
                .mockResolvedValueOnce(createApiResponse(undefined, 200));

            const { user: uiUser } = renderRegistration({ token: "reset-token", reason: "passwordReset" });
            expect(screen.getByRole("button", { name: "あとで登録する" })).toBeInTheDocument();
            await uiUser.click(screen.getByRole("button", { name: "パスキーを登録" }));

            expect(await screen.findByText("login destination:")).toBeInTheDocument();
            expect(protectedFetch).not.toHaveBeenCalled();
            expect(useNotificationStore.getState().message).toBe(passkeyMessage.registeredNeedsLogin);
        });
    });

    describe("PasskeyEnrollmentContainer", () => {
        const renderEnrollment = () =>
            renderWithProviders(
                <Routes>
                    <Route path={paths.passkey.reset} element={<PasskeyEnrollmentContainer />} />
                    <Route path={paths.passkey.resetRequest} element={<Destination name="request" />} />
                    {destinations}
                </Routes>,
                { route: paths.passkey.reset.replace(":token", "enrollment-token") },
            );

        it("リンクのトークンを確かめてから登録し、ログイン画面へ移すこと", async () => {
            vi.mocked(publicFetch)
                .mockResolvedValueOnce(createApiResponse(undefined, 204))
                .mockResolvedValueOnce(createApiResponse(passkeyCreationOptions))
                .mockResolvedValueOnce(createApiResponse(undefined, 200));

            const { user: uiUser } = renderEnrollment();
            await uiUser.click(await screen.findByRole("button", { name: "パスキーを登録" }));

            expect(await screen.findByText("login destination:")).toBeInTheDocument();
            expect(readRequest(publicFetch)).toMatchObject({
                url: "/api/auth/passkey/enrollment/verify",
                body: { token: "enrollment-token" },
            });
            expect(readRequest(publicFetch, 2)).toMatchObject({
                url: "/api/auth/passkey/enrollment/complete",
                body: { token: "enrollment-token", credential: registrationCredentialJson },
            });
            expect(useNotificationStore.getState().message).toBe(passkeyMessage.registeredNeedsLogin);
        });

        it.each([
            [400, passkeyMessage.invalidEnrollmentLink],
            [500, ""],
        ])("トークンの確認が %d で失敗したら、申し込みの画面へ「%s」を渡して移すこと", async (status, message) => {
            vi.mocked(publicFetch).mockRejectedValue(createError(status, "失敗"));

            renderEnrollment();

            expect(await screen.findByText(`request destination:${message}`)).toBeInTheDocument();
        });

        it("パスキーを使えない端末では、登録のボタンの代わりに、対応している端末で開くよう伝えること", async () => {
            removePasskeyMock();
            vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

            renderEnrollment();

            expect(await screen.findByRole("alert")).toHaveTextContent(
                "対応している端末でこのリンクを開いてください。",
            );
            expect(screen.queryByRole("button", { name: "パスキーを登録" })).not.toBeInTheDocument();
        });
    });

    it("RequestPasskeyEnrollmentContainerはメールアドレスを送り、メールを送ったことを伝えること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { user: uiUser } = renderWithProviders(<RequestPasskeyEnrollmentContainer />);
        await uiUser.type(screen.getByRole("textbox", { name: /メールアドレス/ }), "user@example.com");
        await uiUser.click(screen.getByRole("button", { name: "送信" }));

        await waitFor(() =>
            expect(useNotificationStore.getState()).toMatchObject({
                message: "パスキー再登録用メールを送信しました。",
                type: "success",
            }),
        );
        expect(readRequest(publicFetch)).toMatchObject({
            url: "/api/auth/passkey/enrollment/request",
            method: "POST",
            body: { email: "user@example.com" },
        });
    });
});
