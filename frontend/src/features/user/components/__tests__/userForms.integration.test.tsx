import { fireEvent, screen, waitFor, within } from "@testing-library/react";
import { Route, Routes, useLocation } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 利用者の情報の取得と利用者の機能のまとまりの要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import type { SettingMessages } from "@/features/user";
import {
    ChangePasswordContainer,
    ChangePasswordForm,
    SetEmailContainer,
    SettingUserContainer,
    SettingUserForm,
} from "@/features/user";
import { ApiError, type ApiResponse, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import {
    authenticationCredentialJson,
    createApiResponse,
    installPasskeyMock,
    passkeyCreationOptions,
    passkeyRequestOptions,
    readRequest,
    registrationCredentialJson,
    removePasskeyMock,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";
import type { Passkey, User } from "@/types";

const baseUser: User = {
    id: "user-1",
    email: "user@example.com",
    username: "current-user",
    profileImage: null,
    twoFactorAuthEnabled: false,
    hasPassword: true,
    authProviders: ["google"],
    roles: [],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

const messages: SettingMessages = {
    credentialStatus: {
        label: "パスワード設定済み",
        navigationMessage: "パスワードの変更はこちら",
        isWarning: false,
        linkTo: "changePassword",
    },
    providerMessage: null,
    passkeyMessage: null,
};

// 表示を切り替えるボタンの名前(パスワードを表示)に当たらないように、欄の名前の全体と比べる
const PASSWORD_LABEL = /^パスワード\s*\*?$/;

const isUserInfoRequest = (url: string, method: string | undefined) => url === "/api/users/me" && method === "GET";

// 設定の画面は、開くと利用者の情報を取り直す。その答えはサーバーの今の利用者で返し、操作で送る要求には積んだ答えを順に返す
let serverUser: User = baseUser;
const queuedResponses: (ApiResponse<unknown> | ApiError)[] = [];
const respondNext = (response: ApiResponse<unknown>) => queuedResponses.push(response);
const rejectNext = (status: number, data: unknown) => queuedResponses.push(new ApiError(status, data, new Headers()));

const NavigationErrorMessage = () => {
    const state = useLocation().state as { errorResponse?: { message: string } } | null;
    return <>{state?.errorResponse?.message}</>;
};

const UserDestination = () => (
    <div>
        user destination:
        <NavigationErrorMessage />
    </div>
);

const sentRequests = () =>
    vi
        .mocked(protectedFetch)
        .mock.calls.map((_, index) => readRequest(protectedFetch, index))
        .filter((request) => !isUserInfoRequest(request.url, request.method));

const firstSentRequest = () => {
    const [request] = sentRequests();
    if (request === undefined) {
        throw new Error("操作で送った要求がありません");
    }
    return request;
};

describe("user forms", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        serverUser = baseUser;
        queuedResponses.length = 0;
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockImplementation(async (url, options) => {
            if (isUserInfoRequest(url, options.method)) return createApiResponse(serverUser);
            const response = queuedResponses.shift();
            if (response instanceof ApiError) throw response;
            return response;
        });
    });

    it("SettingUserContainerは保存後に更新後ユーザーをストアとsuccess通知へ反映すること", async () => {
        const updatedUser = { ...baseUser, username: "updated-user", twoFactorAuthEnabled: true };
        useUserAuthStore.getState().setLogin(baseUser);
        respondNext(createApiResponse(updatedUser));

        const { user } = renderWithProviders(<SettingUserContainer />);

        const usernameInput = await screen.findByRole("textbox", { name: /ユーザー名/ });
        await user.clear(usernameInput);
        await user.type(usernameInput, "updated-user");
        await user.click(screen.getByRole("switch", { name: /二段階認証/ }));
        await user.click(screen.getByRole("button", { name: "保存" }));

        await waitFor(() => expect(sentRequests()).toHaveLength(1));
        const request = firstSentRequest();
        expect(request).toMatchObject({ url: "/api/users/me", method: "PUT", accept: DEFAULT_ACCEPT });
        expect([...(request.body as FormData).entries()]).toEqual([
            ["username", "updated-user"],
            ["twoFactorAuthEnabled", "true"],
        ]);
        expect(useUserAuthStore.getState().user).toEqual(updatedUser);
        expect(useNotificationStore.getState()).toMatchObject({
            message: "ユーザー情報を更新しました。",
            type: "success",
            isShow: true,
        });
    });

    it("SettingUserContainerはプロバイダー解除をUIから反映すること", async () => {
        useUserAuthStore.getState().setLogin(baseUser);
        respondNext(createApiResponse(undefined, 204));

        const { user } = renderWithProviders(<SettingUserContainer />);

        await user.click(await screen.findByRole("button", { name: "解除する" }));

        await waitFor(() =>
            expect(firstSentRequest()).toMatchObject({
                url: "/api/users/me/auth-provider/google",
                method: "DELETE",
            }),
        );
        expect(useUserAuthStore.getState().user?.authProviders).toEqual([]);
        expect(useNotificationStore.getState()).toMatchObject({
            message: "連携を解除しました。",
            type: "success",
            isShow: true,
        });
    });

    it("SettingUserContainerは退会確認のcancelでは削除せずconfirmでログアウトしてログイン画面へ遷移すること", async () => {
        useUserAuthStore.getState().setLogin(baseUser);
        respondNext(createApiResponse(undefined, 204));

        const { user } = renderWithProviders(
            <Routes>
                <Route path={paths.user} element={<SettingUserContainer />} />
                <Route path={paths.login} element={<div>login destination</div>} />
            </Routes>,
            { route: paths.user },
        );

        await user.click(await screen.findByRole("button", { name: "退会" }));
        await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "いいえ" }));
        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(sentRequests()).toEqual([]);

        await user.click(screen.getByRole("button", { name: "退会" }));
        await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "はい" }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(firstSentRequest()).toMatchObject({ url: "/api/users/me", method: "DELETE" });
        expect(useUserAuthStore.getState().isAuthenticated).toBe(false);
    });

    it("SettingUserFormはloading中に保存できずfield errorが表示されること", () => {
        useErrorMessageStore.setState({
            message: null,
            errors: {
                username: ["ユーザー名を入力してください。"],
                authProviders: ["連携を解除できません。"],
            },
        });

        renderWithProviders(
            <SettingUserForm
                email="user@example.com"
                emailVerified={true}
                pendingEmail={null}
                username=""
                onUsernameChange={vi.fn()}
                profileImageUrl={null}
                onProfileImageChange={vi.fn()}
                showTwoFactor
                twoFactorEnabled={false}
                twoFactorDisabled={false}
                onToggleTwoFactor={vi.fn()}
                adminMailOptIn={true}
                onToggleAdminMailOptIn={vi.fn()}
                onSetEmail={vi.fn()}
                passkeys={[]}
                passkeySupported
                canRemovePasskey={false}
                onAddPasskey={vi.fn()}
                onRemovePasskey={vi.fn()}
                authProviders={[]}
                canRemoveProvider={false}
                onRemoveProvider={vi.fn()}
                messages={messages}
                onSave={vi.fn()}
                onDelete={vi.fn()}
                loading
            />,
        );

        expect(screen.getByRole("button", { name: "保存" })).toBeDisabled();
        expect(screen.getByText(/ユーザー名を入力してください。/)).toBeInTheDocument();
        expect(screen.getByText(/連携を解除できません。/)).toBeInTheDocument();
    });

    it("SettingUserContainerは設定待ちのメールアドレスを確認待ちとして出し、確認済みなら出さないこと", async () => {
        useUserAuthStore.getState().setLogin({ ...baseUser, pendingEmail: "new@example.com" });

        const { unmount } = renderWithProviders(<SettingUserContainer />);

        expect(await screen.findByText("確認待ちのメールアドレス: new@example.com")).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "確認のメールを送る" })).toBeInTheDocument();

        unmount();
        useUserAuthStore.getState().setLogin(baseUser);
        renderWithProviders(<SettingUserContainer />);

        expect(await screen.findByRole("textbox", { name: /ユーザー名/ })).toBeInTheDocument();
        expect(screen.queryByText(/確認待ちのメールアドレス/)).not.toBeInTheDocument();
    });

    it("SettingUserContainerはサーバーから届いた二段階認証の設定を出し、スイッチを触らずに保存したときは送らないこと", async () => {
        const latestUser = { ...baseUser, twoFactorAuthEnabled: true };
        useUserAuthStore.getState().setLogin(baseUser);
        serverUser = latestUser;
        respondNext(createApiResponse({ ...latestUser, username: "updated-user" }));

        const { user } = renderWithProviders(<SettingUserContainer />);

        await waitFor(() => expect(screen.getByRole("switch", { name: /二段階認証/ })).toBeChecked());
        const usernameInput = screen.getByRole("textbox", { name: /ユーザー名/ });
        await user.clear(usernameInput);
        await user.type(usernameInput, "updated-user");
        await user.click(screen.getByRole("button", { name: "保存" }));

        await waitFor(() => expect(sentRequests()).toHaveLength(1));
        expect([...(firstSentRequest().body as FormData).entries()]).toEqual([["username", "updated-user"]]);
    });

    it("SettingUserContainerはJPEG、PNG、GIFのほかの画像を受け付けず、エラーを出すこと", async () => {
        useUserAuthStore.getState().setLogin(baseUser);
        const createObjectURL = vi.spyOn(URL, "createObjectURL").mockReturnValue("blob:preview");
        renderWithProviders(<SettingUserContainer />);
        await screen.findByRole("textbox", { name: /ユーザー名/ });

        fireEvent.change(screen.getByDisplayValue(""), {
            target: { files: [new File(["image"], "me.webp", { type: "image/webp" })] },
        });

        expect(useErrorMessageStore.getState().message).toBe(
            "プロフィール画像はJPEG、PNG、GIFのいずれかである必要があります。",
        );
        expect(createObjectURL).not.toHaveBeenCalled();
    });

    it("SettingUserContainerは画像を選び直したときと画面を離れるときに、前のプレビューをメモリから外すこと", async () => {
        useUserAuthStore.getState().setLogin(baseUser);
        vi.spyOn(URL, "createObjectURL").mockReturnValueOnce("blob:first").mockReturnValueOnce("blob:second");
        const revokeObjectURL = vi.spyOn(URL, "revokeObjectURL").mockImplementation(() => {});
        const { unmount } = renderWithProviders(<SettingUserContainer />);
        await screen.findByRole("textbox", { name: /ユーザー名/ });
        const choose = (name: string) =>
            fireEvent.change(screen.getByDisplayValue(""), {
                target: { files: [new File(["image"], name, { type: "image/png" })] },
            });

        choose("first.png");
        expect(screen.getByRole("img", { name: "プロフィール画像" })).toHaveAttribute("src", "blob:first");
        expect(revokeObjectURL).not.toHaveBeenCalled();

        choose("second.png");
        expect(revokeObjectURL).toHaveBeenCalledWith("blob:first");
        expect(revokeObjectURL).not.toHaveBeenCalledWith("blob:second");

        unmount();
        expect(revokeObjectURL).toHaveBeenCalledWith("blob:second");
    });

    it("ChangePasswordContainerは成功後に入力値をクリアしsuccess通知を設定すること", async () => {
        useUserAuthStore.getState().setLogin({ ...baseUser, authProviders: [] });
        respondNext(createApiResponse(undefined, 204));

        const { user } = renderWithProviders(<ChangePasswordContainer />);

        const nowPasswordInput = screen.getByPlaceholderText("現在のパスワード");
        const newPasswordInput = screen.getByPlaceholderText("新しいパスワード");
        await user.type(nowPasswordInput, "current-pass");
        await user.type(newPasswordInput, "next-pass");
        await user.click(screen.getByRole("button", { name: "変更" }));

        await waitFor(() =>
            expect(firstSentRequest()).toEqual({
                url: "/api/users/me/password",
                method: "PATCH",
                body: { nowPassword: "current-pass", newPassword: "next-pass" },
                accept: DEFAULT_ACCEPT,
            }),
        );
        expect(nowPasswordInput).toHaveValue("");
        expect(newPasswordInput).toHaveValue("");
        expect(useNotificationStore.getState()).toMatchObject({
            message: "パスワードを変更しました。",
            type: "success",
            isShow: true,
        });
    });

    it("ChangePasswordFormはloading中に送信できずfield errorが表示されること", () => {
        useErrorMessageStore.setState({
            message: null,
            errors: {
                nowPassword: ["現在のパスワードを入力してください。"],
                newPassword: ["新しいパスワードを入力してください。"],
            },
        });

        renderWithProviders(
            <ChangePasswordForm
                nowPassword=""
                newPassword=""
                onNowPasswordChange={vi.fn()}
                onNewPasswordChange={vi.fn()}
                onSubmit={vi.fn()}
                loading
            />,
        );

        expect(screen.getByRole("button", { name: "変更" })).toBeDisabled();
        expect(screen.getByText(/現在のパスワードを入力してください。/)).toBeInTheDocument();
        expect(screen.getByText(/新しいパスワードを入力してください。/)).toBeInTheDocument();
    });

    describe("SetEmailContainer", () => {
        const providerOnlyUser: User = {
            ...baseUser,
            email: null,
            hasPassword: false,
            emailVerified: false,
        };

        const renderSetEmail = () =>
            renderWithProviders(
                <Routes>
                    <Route path={paths.email.set} element={<SetEmailContainer />} />
                    <Route path={paths.user} element={<UserDestination />} />
                </Routes>,
                { route: paths.email.set },
            );

        const submitEmail = async (user: ReturnType<typeof renderSetEmail>["user"]) => {
            await user.type(screen.getByRole("textbox", { name: /メールアドレス/ }), "provider@example.com");
            await user.click(screen.getByRole("button", { name: "設定" }));
        };

        it("メールアドレスだけを送り、更新後ユーザーを反映して、確認のメールを案内すること", async () => {
            // 設定したメールアドレスは、確認を済ませるまで設定待ちになる
            const updatedUser: User = { ...providerOnlyUser, pendingEmail: "provider@example.com" };
            useUserAuthStore.getState().setLogin(providerOnlyUser);
            respondNext(createApiResponse(updatedUser));

            const { user } = renderSetEmail();
            expect(screen.queryByLabelText(/パスワード/)).not.toBeInTheDocument();
            await submitEmail(user);

            expect(await screen.findByText("user destination:")).toBeInTheDocument();
            expect(firstSentRequest()).toEqual({
                url: "/api/users/me/email",
                method: "POST",
                body: { email: "provider@example.com" },
                accept: DEFAULT_ACCEPT,
            });
            expect(useUserAuthStore.getState().user).toEqual(updatedUser);
            expect(useNotificationStore.getState()).toMatchObject({
                message:
                    "確認のメールを送りました。\nメールの中の確認のリンクを押すまで、メールアドレスは設定待ちです。",
                type: "success",
                isShow: true,
            });
        });

        it("本人確認の期限が切れていたら、もう一度本人確認をするよう伝えてユーザー設定へ戻すこと", async () => {
            useUserAuthStore.getState().setLogin(providerOnlyUser);
            rejectNext(403, { message: passkeyMessage.reauthenticationRequired, errors: {} });

            const { user } = renderSetEmail();
            await submitEmail(user);

            expect(
                await screen.findByText(`user destination:${passkeyMessage.reauthenticationRequired}`),
            ).toBeInTheDocument();
        });

        it("メールアドレスの誤りは入力欄に出し、画面を移らないこと", async () => {
            useUserAuthStore.getState().setLogin(providerOnlyUser);
            useErrorMessageStore.setState({
                message: null,
                errors: { email: ["メールアドレスの形式が正しくありません。"] },
            });

            renderSetEmail();

            expect(screen.getByText(/メールアドレスの形式が正しくありません。/)).toBeInTheDocument();
        });

        it("メールアドレスを設定済みの利用者は、ユーザー設定へ戻すこと", () => {
            useUserAuthStore.getState().setLogin(baseUser);

            renderSetEmail();

            expect(screen.getByText("user destination:")).toBeInTheDocument();
        });
    });

    describe("SettingUserContainerのパスキー", () => {
        const passkey: Passkey = {
            id: "passkey-1",
            name: "Windows Hello",
            createdAt: "2026-12-01T09:00:00+09:00",
            lastUsedAt: null,
        };
        const passkeyUser: User = { ...baseUser, hasPassword: false, passkeys: [passkey] };

        const renderSettings = (route: string = paths.user) =>
            renderWithProviders(
                <Routes>
                    <Route
                        path={paths.user}
                        element={
                            <>
                                <NavigationErrorMessage />
                                <SettingUserContainer />
                            </>
                        }
                    />
                    <Route path={paths.email.set} element={<div>set email destination</div>} />
                </Routes>,
                { route },
            );

        const confirmWithPassword = async (user: ReturnType<typeof renderSettings>["user"]) => {
            const dialog = await screen.findByRole("dialog", { name: "本人確認" });
            await user.type(within(dialog).getByLabelText(PASSWORD_LABEL), "current-pass");
            await user.click(within(dialog).getByRole("button", { name: "確認" }));
        };

        beforeEach(() => {
            installPasskeyMock();
        });

        afterEach(removePasskeyMock);

        it("パスワードで本人確認をしてからパスキーを登録し、パスワードの欄と二段階認証のスイッチを消すこと", async () => {
            useUserAuthStore.getState().setLogin(baseUser);
            respondNext(createApiResponse(undefined, 204));
            respondNext(createApiResponse(passkeyCreationOptions));
            respondNext(createApiResponse(undefined, 204));

            const { user } = renderSettings();
            expect(await screen.findByRole("switch", { name: /二段階認証/ })).toBeInTheDocument();
            expect(screen.getByText("パスキーが未登録")).toBeInTheDocument();
            await user.click(screen.getByRole("button", { name: "こちら" }));
            expect(sentRequests()).toEqual([]);
            serverUser = passkeyUser;
            await confirmWithPassword(user);

            expect(await screen.findByText("パスキー登録済み")).toBeInTheDocument();
            expect(sentRequests()).toMatchObject([
                {
                    url: "/api/users/me/reauthentication/password",
                    method: "POST",
                    body: { password: "current-pass" },
                },
                { url: "/api/users/me/passkeys/options", method: "POST" },
                { url: "/api/users/me/passkeys", method: "POST", body: registrationCredentialJson },
            ]);
            expect(screen.queryByRole("switch", { name: /二段階認証/ })).not.toBeInTheDocument();
            expect(screen.queryByRole("link", { name: "こちら" })).not.toBeInTheDocument();
            expect(useNotificationStore.getState()).toMatchObject({
                message: passkeyMessage.registered,
                type: "success",
            });
        });

        it("削除の確認で「いいえ」なら何も送らず、「はい」なら本人確認をしてから削除すること", async () => {
            useUserAuthStore.getState().setLogin(passkeyUser);
            serverUser = passkeyUser;
            respondNext(createApiResponse(passkeyRequestOptions));
            respondNext(createApiResponse(undefined, 204));
            respondNext(createApiResponse(undefined, 204));

            const { user } = renderSettings();
            const removeButton = await screen.findByRole("button", { name: "Windows Helloを削除する" });
            await user.click(removeButton);
            await user.click(
                within(screen.getByRole("dialog", { name: "パスキーの削除" })).getByRole("button", { name: "いいえ" }),
            );
            await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
            expect(sentRequests()).toEqual([]);

            await user.click(removeButton);
            await user.click(
                within(screen.getByRole("dialog", { name: "パスキーの削除" })).getByRole("button", { name: "はい" }),
            );
            await user.click(await screen.findByRole("button", { name: "パスキーで確認" }));

            await waitFor(() => expect(useUserAuthStore.getState().user?.passkeys).toEqual([]));
            expect(sentRequests()).toMatchObject([
                { url: "/api/users/me/reauthentication/passkey/options", method: "POST" },
                {
                    url: "/api/users/me/reauthentication/passkey",
                    method: "POST",
                    body: authenticationCredentialJson,
                },
                { url: "/api/users/me/passkeys/passkey-1", method: "DELETE" },
            ]);
            expect(useNotificationStore.getState()).toMatchObject({
                message: "パスキーを削除しました。",
                type: "success",
            });
        });

        it("本人確認の期限が切れていたら、もう一度本人確認をするよう伝え、次の操作で確認し直すこと", async () => {
            useUserAuthStore.getState().setLogin(baseUser);
            respondNext(createApiResponse(undefined, 204));
            rejectNext(403, { message: passkeyMessage.reauthenticationRequired, errors: {} });

            const { user } = renderSettings();
            await user.click(await screen.findByRole("button", { name: "こちら" }));
            await confirmWithPassword(user);

            await waitFor(() =>
                expect(useErrorMessageStore.getState().message).toBe(passkeyMessage.reauthenticationRequired),
            );
            await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
            await user.click(screen.getByRole("button", { name: "こちら" }));

            expect(await screen.findByRole("dialog", { name: "本人確認" })).toBeInTheDocument();
        });

        it("連携先での本人確認から戻ったら、登録のボタンを押してもらい、確認し直さずに登録すること", async () => {
            const providerUser: User = { ...baseUser, hasPassword: false };
            useUserAuthStore.getState().setLogin(providerUser);
            serverUser = providerUser;
            respondNext(createApiResponse(passkeyCreationOptions));
            respondNext(createApiResponse(undefined, 204));

            const { user } = renderSettings(`${paths.user}?reauthentication=passkey`);
            const dialog = await screen.findByRole("dialog", { name: "パスキーの登録" });
            expect(sentRequests()).toEqual([]);
            serverUser = passkeyUser;
            await user.click(within(dialog).getByRole("button", { name: "パスキーを登録" }));

            expect(await screen.findByText("パスキー登録済み")).toBeInTheDocument();
            expect(sentRequests().map(({ url }) => url)).toEqual([
                "/api/users/me/passkeys/options",
                "/api/users/me/passkeys",
            ]);
        });

        it("連携先での本人確認から戻って登録をやめても、確認が有効なうちは確認し直さずに登録を始めること", async () => {
            const providerUser: User = { ...baseUser, hasPassword: false };
            useUserAuthStore.getState().setLogin(providerUser);
            serverUser = providerUser;
            respondNext(createApiResponse(passkeyCreationOptions));
            respondNext(createApiResponse(undefined, 204));

            const { user } = renderSettings(`${paths.user}?reauthentication=passkey`);
            const dialog = await screen.findByRole("dialog", { name: "パスキーの登録" });
            await user.click(within(dialog).getByRole("button", { name: "キャンセル" }));
            await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
            serverUser = passkeyUser;
            await user.click(screen.getByRole("button", { name: "こちら" }));

            expect(await screen.findByText("パスキー登録済み")).toBeInTheDocument();
            expect(sentRequests().map(({ url }) => url)).toEqual([
                "/api/users/me/passkeys/options",
                "/api/users/me/passkeys",
            ]);
        });

        it("連携先での本人確認に失敗して戻ったら、失敗を伝え、登録の画面を出さないこと", async () => {
            useUserAuthStore.getState().setLogin(baseUser);

            renderSettings(`${paths.user}?reauthentication=failed`);

            expect(await screen.findByText(passkeyMessage.reauthenticationFailed)).toBeInTheDocument();
            expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
        });

        it("メールアドレスの設定のための本人確認から戻ったら、メールアドレスの設定の画面へ移すこと", async () => {
            useUserAuthStore.getState().setLogin({ ...baseUser, email: null, hasPassword: false });

            renderSettings(`${paths.user}?reauthentication=email`);

            expect(await screen.findByText("set email destination")).toBeInTheDocument();
        });

        it("メールアドレスの設定は、本人確認をしてから画面を移ること", async () => {
            const noEmailUser: User = { ...passkeyUser, email: null, emailVerified: false };
            useUserAuthStore.getState().setLogin(noEmailUser);
            serverUser = noEmailUser;
            respondNext(createApiResponse(passkeyRequestOptions));
            respondNext(createApiResponse(undefined, 204));

            const { user } = renderSettings();
            const [setEmailButton] = await screen.findAllByRole("button", { name: "こちら" });
            await user.click(setEmailButton);
            await user.click(await screen.findByRole("button", { name: "パスキーで確認" }));

            expect(await screen.findByText("set email destination")).toBeInTheDocument();
        });
    });
});
