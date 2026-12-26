import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { screen, waitFor } from "@testing-library/react";

import { passkeyMessage } from "@/config/messages";
import type { ReauthenticationPurpose } from "@/features/user";
import { ReauthenticationDialog } from "@/features/user";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import {
    createApiResponse,
    createCancelError,
    installPasskeyMock,
    passkeyRequestOptions,
    readRequest,
    removePasskeyMock,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";
import type { User } from "@/types";
import { takeReauthenticationPath } from "@/utils";

const passwordUser: User = {
    id: "user-1",
    email: "user@example.com",
    username: "current-user",
    profileImage: null,
    twoFactorAuthEnabled: true,
    hasPassword: true,
    authProviders: ["google", "github"],
    roles: ["USER"],
    emailVerified: true,
    pendingEmail: null,
    adminMailOptIn: true,
    passkeys: [],
};

// 表示を切り替えるボタンの名前(パスワードを表示)に当たらないように、欄の名前の全体と比べる
const PASSWORD_LABEL = /^パスワード\s*\*?$/;

const REMOVE_PASSWORD_NOTICE = /パスキーを登録すると、パスワードは削除されます。/;

const renderDialog = (user: User, purpose: ReauthenticationPurpose = "passkey") => {
    const onClose = vi.fn();
    const onVerified = vi.fn();
    const utils = renderWithProviders(
        <ReauthenticationDialog user={user} purpose={purpose} onClose={onClose} onVerified={onVerified} />,
    );
    return { ...utils, onClose, onVerified };
};

const submitPassword = async (user: ReturnType<typeof renderDialog>["user"]) => {
    await user.type(screen.getByLabelText(PASSWORD_LABEL), "current-pass");
    await user.click(screen.getByRole("button", { name: "確認" }));
};

describe("ReauthenticationDialog", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    afterEach(() => {
        removePasskeyMock();
        window.history.replaceState(null, "", "/");
    });

    it("パスキーがあればパスキーだけで確認し、取り消したときは確認できなかったことを伝えて開いたままにする", async () => {
        const { get } = installPasskeyMock();
        get.mockRejectedValue(createCancelError());
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(passkeyRequestOptions));
        const { user, onVerified, onClose } = renderDialog({
            ...passwordUser,
            passkeys: [{ id: "passkey-1", name: "Windows Hello", createdAt: "2026-12-01T09:00:00Z", lastUsedAt: null }],
        });
        expect(screen.queryByLabelText(PASSWORD_LABEL)).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "Googleで確認" })).not.toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "パスキーで確認" }));

        await waitFor(() =>
            expect(useErrorMessageStore.getState().message).toBe(passkeyMessage.reauthenticationFailed),
        );
        expect(onVerified).not.toHaveBeenCalled();
        expect(onClose).not.toHaveBeenCalled();
    });

    it("二段階認証が有効なら、パスワードのあとに認証コードを確かめてから、確認が済んだことを伝える", async () => {
        vi.mocked(protectedFetch)
            .mockResolvedValueOnce(createApiResponse(undefined, 202))
            .mockResolvedValueOnce(createApiResponse(undefined, 204));
        const { user, onVerified } = renderDialog(passwordUser);

        await submitPassword(user);
        expect(await screen.findByText(/認証コードを送信しました。/)).toBeInTheDocument();
        expect(onVerified).not.toHaveBeenCalled();
        expect(screen.getByRole("button", { name: "確認" })).toBeDisabled();
        await user.type(screen.getByRole("textbox"), "123456");
        await user.click(screen.getByRole("button", { name: "確認" }));

        await waitFor(() => expect(onVerified).toHaveBeenCalledTimes(1));
        expect(readRequest(protectedFetch, 1)).toMatchObject({
            url: "/api/users/me/reauthentication/2fa",
            method: "POST",
            body: { code: "123456" },
        });
    });

    it.each([
        [400, "パスワードの入力からやり直す"],
        [500, "認証コードの入力を続けられる"],
    ])("認証コードの確認が %d で失敗したら、%s", async (status) => {
        vi.mocked(protectedFetch)
            .mockResolvedValueOnce(createApiResponse(undefined, 202))
            .mockRejectedValueOnce(new ApiError(status, { message: "失敗", errors: {} }, new Headers()));
        const { user, onVerified } = renderDialog(passwordUser);

        await submitPassword(user);
        await user.type(await screen.findByRole("textbox"), "123456");
        await user.click(screen.getByRole("button", { name: "確認" }));

        await waitFor(() => expect(screen.queryAllByLabelText(PASSWORD_LABEL)).toHaveLength(status === 400 ? 1 : 0));
        await waitFor(() => expect(screen.queryAllByText(/認証コードを送信/)).toHaveLength(status === 400 ? 0 : 1));
        expect(onVerified).not.toHaveBeenCalled();
    });

    it("パスワードの誤りは入力欄に出す", () => {
        useErrorMessageStore.setState({ message: null, errors: { password: ["パスワードが正しくありません。"] } });

        renderDialog(passwordUser);

        expect(screen.getByText(/パスワードが正しくありません。/)).toBeInTheDocument();
    });

    it("パスワードが消えることは、パスキーのための確認でだけ伝える", () => {
        const { unmount } = renderDialog(passwordUser, "passkey");
        expect(screen.getByText(REMOVE_PASSWORD_NOTICE)).toBeInTheDocument();
        unmount();

        renderDialog(passwordUser, "email");
        expect(screen.queryByText(REMOVE_PASSWORD_NOTICE)).not.toBeInTheDocument();
    });

    it("パスキーもパスワードも無ければ、連携しているアカウントの画面へ、目的を渡して移る", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ authorizationUrl: "#github-login" }));
        const { user } = renderDialog({ ...passwordUser, hasPassword: false }, "email");
        expect(screen.getByRole("button", { name: "Googleで確認" })).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "GitHubで確認" }));

        await waitFor(() => expect(window.location.hash).toBe("#github-login"));
        expect(readRequest(protectedFetch)).toMatchObject({
            url: "/api/users/me/reauthentication/oidc",
            method: "POST",
            body: { provider: "github", purpose: "email" },
        });
    });

    it.each([
        ["passkey", "/user?tab=login&reauthentication=failed"],
        ["email", "/user?reauthentication=failed"],
    ] as const)("%sのための確認でほかのアカウントの画面へ移る前に、始めた種類を残すこと", async (purpose, path) => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ authorizationUrl: `#${purpose}-return` }));
        const { user } = renderDialog({ ...passwordUser, hasPassword: false }, purpose);

        await user.click(screen.getByRole("button", { name: "Googleで確認" }));

        await waitFor(() => expect(window.location.hash).toBe(`#${purpose}-return`));
        expect(takeReauthenticationPath()).toBe(path);
    });

    it("「キャンセル」で閉じることを伝える", async () => {
        const { user, onClose, onVerified } = renderDialog(passwordUser);

        await user.click(screen.getByRole("button", { name: "キャンセル" }));

        expect(onClose).toHaveBeenCalledTimes(1);
        expect(onVerified).not.toHaveBeenCalled();
    });
});
