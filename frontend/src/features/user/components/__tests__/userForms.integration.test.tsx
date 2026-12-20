import { fireEvent, screen, waitFor, within } from "@testing-library/react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// 利用者の情報の取得と利用者の機能のまとまりの要求は protectedFetch で送るので、送る関数だけを差し替える
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { paths } from "@/config/paths";
import {
    ChangePasswordContainer,
    ChangePasswordForm,
    SetEmailAndPasswordContainer,
    SettingUserContainer,
    SettingUserForm,
} from "@/features/user";
import { type ApiResponse, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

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
};

const messages = {
    emailPasswordStatusLabel: "パスワード設定済み",
    emailPasswordNavigationMessage: "パスワードを変更できます",
    emailPasswordIsWarning: false,
    emailPasswordLinkPath: paths.password.change,
    providerMessage: null,
};

const isUserInfoRequest = (url: string, method: string | undefined) => url === "/api/users/me" && method === "GET";

// 設定の画面は、開くと利用者の情報を取り直す。その答えはサーバーの今の利用者で返し、操作で送る要求には積んだ答えを順に返す
let serverUser: User = baseUser;
const queuedResponses: ApiResponse<unknown>[] = [];
const respondNext = (response: ApiResponse<unknown>) => queuedResponses.push(response);

// 利用者の情報の取得を除いた、操作で送った要求
const sentRequests = () =>
    vi
        .mocked(protectedFetch)
        .mock.calls.map((_, index) => readRequest(protectedFetch, index))
        .filter((request) => !isUserInfoRequest(request.url, request.method));

// 操作で送った最初の要求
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
        vi.mocked(protectedFetch).mockImplementation(async (url, options) =>
            isUserInfoRequest(url, options.method) ? createApiResponse(serverUser) : queuedResponses.shift(),
        );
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
                twoFactorEnabled={false}
                twoFactorDisabled={false}
                onToggleTwoFactor={vi.fn()}
                adminMailOptIn={true}
                onToggleAdminMailOptIn={vi.fn()}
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

    it("SetEmailAndPasswordContainerはprovider onlyではemailを含めて送信し更新後ユーザーを反映すること", async () => {
        const providerOnlyUser = {
            ...baseUser,
            email: null,
            hasPassword: false,
            authProviders: ["google" as const],
        };
        // 設定したメールアドレスは、確認を済ませるまで設定待ちになる
        const updatedUser = {
            ...baseUser,
            email: null,
            hasPassword: true,
            authProviders: ["google" as const],
            emailVerified: false,
            pendingEmail: "provider@example.com",
        };
        useUserAuthStore.getState().setLogin(providerOnlyUser);
        respondNext(createApiResponse(updatedUser));

        const { user } = renderWithProviders(
            <Routes>
                <Route path={paths.emailPassword.set} element={<SetEmailAndPasswordContainer />} />
                <Route path={paths.user} element={<div>user destination</div>} />
                <Route path={paths.login} element={<div>login destination</div>} />
            </Routes>,
            { route: paths.emailPassword.set },
        );

        // パスワードを持たないアカウントでは、現在のパスワードの入力欄を出さない
        expect(screen.queryByLabelText(/^現在のパスワード/)).not.toBeInTheDocument();
        await user.type(screen.getByRole("textbox", { name: /メールアドレス/ }), "provider@example.com");
        const passwordInputs = screen.getAllByLabelText(/パスワード/);
        await user.type(passwordInputs[0], "pass1234");
        await user.type(passwordInputs[1], "pass1234");
        await user.click(screen.getByRole("button", { name: "設定" }));

        await waitFor(() =>
            expect(firstSentRequest()).toEqual({
                url: "/api/users/me/email-password",
                method: "POST",
                body: { email: "provider@example.com", password: "pass1234", confirmPassword: "pass1234" },
                accept: DEFAULT_ACCEPT,
            }),
        );
        expect(useUserAuthStore.getState().user).toEqual(updatedUser);
        expect(useNotificationStore.getState()).toMatchObject({
            message: "確認のメールを送りました。\nメールの中の確認のリンクを押すまで、メールアドレスは設定待ちです。",
            type: "success",
            isShow: true,
        });
    });

    it("PASSWORD_WITH_PROVIDER では今のパスワードの入力欄を出し、currentPassword を送る", async () => {
        // メールアドレスが設定待ちで、パスワードと外部連携があるアカウント
        const pendingUser: User = {
            ...baseUser,
            email: null,
            hasPassword: true,
            authProviders: ["google"],
            emailVerified: false,
            pendingEmail: "old@example.com",
        };
        const updatedUser: User = { ...pendingUser, pendingEmail: "new@example.com" };
        useUserAuthStore.getState().setLogin(pendingUser);
        respondNext(createApiResponse(updatedUser));

        const { user } = renderWithProviders(
            <Routes>
                <Route path={paths.emailPassword.set} element={<SetEmailAndPasswordContainer />} />
                <Route path={paths.user} element={<div>user destination</div>} />
                <Route path={paths.login} element={<div>login destination</div>} />
            </Routes>,
            { route: paths.emailPassword.set },
        );

        await user.type(screen.getByRole("textbox", { name: /メールアドレス/ }), "new@example.com");
        await user.type(screen.getByLabelText(/^現在のパスワード/), "current123");
        const passwordInputs = screen.getAllByLabelText(/^パスワード/);
        await user.type(passwordInputs[0], "pass1234");
        await user.type(passwordInputs[1], "pass1234");
        await user.click(screen.getByRole("button", { name: "設定" }));

        await waitFor(() =>
            expect(firstSentRequest()).toEqual({
                url: "/api/users/me/email-password",
                method: "POST",
                body: {
                    email: "new@example.com",
                    currentPassword: "current123",
                    password: "pass1234",
                    confirmPassword: "pass1234",
                },
                accept: DEFAULT_ACCEPT,
            }),
        );
        expect(useUserAuthStore.getState().user).toEqual(updatedUser);
        expect(await screen.findByText("user destination")).toBeInTheDocument();
    });
});
