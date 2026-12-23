import { fireEvent, screen, within } from "@testing-library/react";
import { vi } from "vitest";

import type { LoginSettingsProps } from "@/features/user";
import { LoginSettings, ProfileImageField, ProfileSettings } from "@/features/user";
import type * as ApiClient from "@/lib/apiClient";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import {
    createApiResponse,
    getBrandIcons,
    getIconSize,
    readRequest,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";
import type { Passkey, User } from "@/types";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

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

/** ファイル選択の欄(画面に出ない input 要素。値が空の入力欄はこれだけ) */
const fileInput = () => screen.getByDisplayValue("");

describe("ProfileImageField", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("今のプロフィール画像を表示すること", () => {
        renderWithProviders(<ProfileImageField currentImage="https://example.com/me.png" onChange={vi.fn()} />);

        expect(screen.getByRole("img", { name: "プロフィール画像" })).toHaveAttribute(
            "src",
            "https://example.com/me.png",
        );
    });

    it("プロフィール画像が無いときは、既定の表示にすること", () => {
        renderWithProviders(<ProfileImageField currentImage={null} onChange={vi.fn()} />);

        expect(screen.queryByRole("img", { name: "プロフィール画像" })).not.toBeInTheDocument();
        expect(screen.getByTestId("PersonIcon")).toBeInTheDocument();
    });

    it("画像を読み込めなかったときは、既定の表示に切り替えること", () => {
        renderWithProviders(<ProfileImageField currentImage="https://example.com/broken.png" onChange={vi.fn()} />);

        fireEvent.error(screen.getByRole("img", { name: "プロフィール画像" }));

        expect(screen.queryByRole("img", { name: "プロフィール画像" })).not.toBeInTheDocument();
        expect(screen.getByTestId("PersonIcon")).toBeInTheDocument();
    });

    it("ファイルの選択で、サーバーが受け付けるJPEG、PNG、GIFの画像だけを選べるようにすること", () => {
        renderWithProviders(<ProfileImageField currentImage={null} onChange={vi.fn()} />);

        expect(fileInput()).toHaveAttribute("accept", "image/jpeg,image/png,image/gif");
    });

    it("カメラのボタンを押すと、ファイルの選択を開くこと", async () => {
        const openDialog = vi.spyOn(HTMLInputElement.prototype, "click").mockImplementation(() => {});
        const { user } = renderWithProviders(<ProfileImageField currentImage={null} onChange={vi.fn()} />);

        await user.click(screen.getByRole("button", { name: "プロフィール画像を変更" }));

        expect(openDialog).toHaveBeenCalledTimes(1);
    });

    it("画像を選んだときは、そのファイルを呼び出し元に渡すこと", () => {
        const onChange = vi.fn();
        renderWithProviders(<ProfileImageField currentImage={null} onChange={onChange} />);
        const file = new File(["image"], "me.png", { type: "image/png" });

        fireEvent.change(fileInput(), { target: { files: [file] } });

        expect(onChange).toHaveBeenCalledWith(file);
    });

    it("ファイルを選ばずに閉じたときは、呼び出し元に渡さないこと", () => {
        const onChange = vi.fn();
        renderWithProviders(<ProfileImageField currentImage={null} onChange={onChange} />);

        fireEvent.change(fileInput(), { target: { files: [] } });

        expect(onChange).not.toHaveBeenCalled();
    });

    it("読み込めなかった後に画像を選び直すと、画像の表示に戻すこと", () => {
        renderWithProviders(<ProfileImageField currentImage="https://example.com/me.png" onChange={vi.fn()} />);
        fireEvent.error(screen.getByRole("img", { name: "プロフィール画像" }));

        fireEvent.change(fileInput(), {
            target: { files: [new File(["image"], "me.png", { type: "image/png" })] },
        });

        expect(screen.getByRole("img", { name: "プロフィール画像" })).toHaveAttribute(
            "src",
            "https://example.com/me.png",
        );
    });
});

describe("ProfileSettings のメールアドレス", () => {
    const renderProfile = (overrides: Partial<User>, onSetEmail = vi.fn()) =>
        renderWithProviders(
            <ProfileSettings
                user={{ ...baseUser, ...overrides }}
                username="current-user"
                onUsernameChange={vi.fn()}
                profileImageUrl={null}
                onProfileImageChange={vi.fn()}
                onSetEmail={onSetEmail}
                onSave={vi.fn()}
                loading={false}
            />,
        );

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("確認済みなら、変えられない欄に出し、ボタンを出さないこと", () => {
        renderProfile({});

        const field = screen.getByLabelText("メールアドレス（変更できません）");
        expect(field).toHaveValue("user@example.com");
        expect(field).toBeDisabled();
        expect(screen.queryByRole("button", { name: "確認メールを送る" })).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: /メールアドレスを/ })).not.toBeInTheDocument();
        expect(screen.queryByText("確認メールのリンクを開くと完了します")).not.toBeInTheDocument();
    });

    it("未設定なら、設定のボタンだけを出し、押すと呼び出し元に伝えること", async () => {
        const onSetEmail = vi.fn();
        const { user } = renderProfile({ email: null, emailVerified: false }, onSetEmail);

        expect(screen.getByLabelText("メールアドレス")).toHaveValue("未設定");
        expect(screen.queryByRole("button", { name: "確認メールを送る" })).not.toBeInTheDocument();
        await user.click(screen.getByRole("button", { name: "メールアドレスを設定する" }));

        expect(onSetEmail).toHaveBeenCalledTimes(1);
    });

    it("設定したメールアドレスが確認待ちなら、そのアドレスと、確認メールを送るボタンと変更のボタンを出すこと", () => {
        renderProfile({ email: null, emailVerified: false, pendingEmail: "pending@example.com" });

        expect(screen.getByLabelText("メールアドレス（確認待ち）")).toHaveValue("pending@example.com");
        expect(screen.getByText("確認メールのリンクを開くと完了します")).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "確認メールを送る" })).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "メールアドレスを変更する" })).toBeInTheDocument();
    });

    it("今のメールアドレスが確認待ちなら、変更のボタンを出さないこと", () => {
        renderProfile({ emailVerified: false });

        expect(screen.getByLabelText("メールアドレス（確認待ち）")).toHaveValue("user@example.com");
        expect(screen.getByRole("button", { name: "確認メールを送る" })).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: /メールアドレスを/ })).not.toBeInTheDocument();
    });

    it("「確認メールを送る」を押すと、確認のメールを送る要求を出し、送ったことを知らせること", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));
        const { user } = renderProfile({ email: null, emailVerified: false, pendingEmail: "pending@example.com" });

        await user.click(screen.getByRole("button", { name: "確認メールを送る" }));

        await vi.waitFor(() =>
            expect(useNotificationStore.getState()).toMatchObject({
                message: "確認のメールを送りました。メールの中の確認のリンクを押してください。",
                type: "success",
                isShow: true,
            }),
        );
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/users/me/email-verification",
            method: "POST",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
    });
});

describe("LoginSettings", () => {
    const passkeys: Passkey[] = [
        {
            id: "passkey-1",
            name: "Windows Hello",
            createdAt: "2026-12-01T09:00:00+09:00",
            lastUsedAt: "2026-12-20T09:00:00+09:00",
        },
        { id: "passkey-2", name: "iCloud キーチェーン", createdAt: "2026-12-05T09:00:00+09:00", lastUsedAt: null },
    ];

    const renderLogin = (overrides: Partial<User>, props: Partial<LoginSettingsProps> = {}) =>
        renderWithProviders(
            <LoginSettings
                user={{ ...baseUser, ...overrides }}
                twoFactorEnabled={false}
                onToggleTwoFactor={vi.fn()}
                passkeySupported
                onAddPasskey={vi.fn()}
                onRemovePasskey={vi.fn()}
                onRemoveProvider={vi.fn()}
                onMoveToProfile={vi.fn()}
                loading={false}
                {...props}
            />,
        );

    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("パスワードがあれば、変更の画面へのリンクと二段階認証のスイッチを出すこと", () => {
        renderLogin({});

        expect(screen.getByRole("link", { name: "パスワードを変更する" })).toHaveAttribute("href", "/password/change");
        expect(screen.getByRole("switch", { name: "二段階認証" })).toBeEnabled();
        expect(screen.getByText("無効")).toBeInTheDocument();
    });

    it("パスワードが無ければ、パスワードと二段階認証を出さないこと", () => {
        renderLogin({ hasPassword: false });

        expect(screen.queryByText("パスワード")).not.toBeInTheDocument();
        expect(screen.queryByRole("switch")).not.toBeInTheDocument();
    });

    it("パスワードがあってもメールアドレスが無ければ、変更の画面へのリンクを出さないこと", () => {
        renderLogin({ email: null, emailVerified: false, pendingEmail: "new@example.com" });

        expect(screen.getByText("パスワード")).toBeInTheDocument();
        expect(screen.queryByRole("link")).not.toBeInTheDocument();
    });

    it("登録したパスキーごとに、名前と登録日と最終利用日を出し、使っていないものは「なし」にすること", () => {
        renderLogin({ passkeys });

        expect(screen.getByText("2個登録済み")).toBeInTheDocument();
        const items = within(screen.getByRole("list", { name: "登録済みのパスキー" })).getAllByRole("listitem");
        expect(items).toHaveLength(2);
        expect(items[0]).toHaveTextContent(/Windows Hello登録日 2026年12月1日最終利用日 2026年12月20日/);
        expect(items[1]).toHaveTextContent(/iCloud キーチェーン登録日 2026年12月5日最終利用日 なし/);
    });

    it("「追加」で追加を、「削除」でそのパスキーの削除を呼び出し元に伝えること", async () => {
        const onAddPasskey = vi.fn();
        const onRemovePasskey = vi.fn();
        const { user } = renderLogin({ passkeys }, { onAddPasskey, onRemovePasskey });

        await user.click(screen.getByRole("button", { name: "パスキーを追加する" }));
        await user.click(screen.getByRole("button", { name: "iCloud キーチェーンを削除する" }));

        expect(onAddPasskey).toHaveBeenCalledTimes(1);
        expect(onRemovePasskey).toHaveBeenCalledWith(passkeys[1]);
    });

    it("パスキーが無いときは、登録のボタンを出し、一覧を出さないこと", () => {
        renderLogin({});

        expect(screen.getByText("未登録")).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "パスキーを登録する" })).toBeInTheDocument();
        expect(screen.queryByRole("list")).not.toBeInTheDocument();
    });

    it("削除できない最後のパスキーは、理由を出し、削除のボタンを押せなくすること", () => {
        renderLogin({ passkeys: passkeys.slice(0, 1) });

        expect(screen.getByText("最後の1個は削除できません")).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "Windows Helloを削除する" })).toBeDisabled();
        expect(screen.getByRole("button", { name: "パスキーを追加する" })).toBeEnabled();
    });

    it("10個まで登録したときは、上限と伝え、追加のボタンを出さないこと", () => {
        const full = Array.from({ length: 10 }, (_, index) => ({ ...passkeys[0], id: `passkey-${index}` }));
        renderLogin({ passkeys: full });

        expect(screen.getByText("10個登録済み（上限）")).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "パスキーを追加する" })).not.toBeInTheDocument();
    });

    it("パスキーを使えない端末では、追加と削除を出さず、理由を伝えること", () => {
        renderLogin({ passkeys }, { passkeySupported: false });

        expect(screen.getByText("お使いの端末またはブラウザは、パスキーに対応していません。")).toBeInTheDocument();
        expect(screen.getByRole("list", { name: "登録済みのパスキー" })).toBeInTheDocument();
        expect(screen.queryByRole("button")).not.toBeInTheDocument();
    });

    it("連携中のアカウントだけに解除のボタンを出し、押すとその連携先を呼び出し元に伝えること", async () => {
        const onRemoveProvider = vi.fn();
        const { user } = renderLogin({ authProviders: ["github"] }, { onRemoveProvider });

        expect(screen.getByText("連携済み")).toBeInTheDocument();
        expect(screen.getByText("未連携")).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "Googleの連携を解除する" })).not.toBeInTheDocument();
        await user.click(screen.getByRole("button", { name: "GitHubの連携を解除する" }));

        expect(onRemoveProvider).toHaveBeenCalledWith("github");
    });

    it("パスキーの登録が要るために解除できないときは、理由を出し、「プロフィール」へのリンクにしないこと", () => {
        renderLogin({ hasPassword: false, authProviders: ["google"] });

        expect(screen.getByText("解除にはパスキーの登録が必要")).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: /連携を解除する|パスキーの登録/ })).not.toBeInTheDocument();
    });

    it("解除を断られた理由をいつも出し、解除しようとした連携先が分かれば、その行に出すこと", () => {
        useErrorMessageStore.setState({ message: null, errors: { authProviders: ["連携を解除できません。"] } });
        const { unmount } = renderLogin({ authProviders: [] });
        expect(screen.getByText(/連携を解除できません。/)).toBeInTheDocument();

        unmount();
        renderLogin({ authProviders: ["google", "github"] }, { removingProvider: "google" });
        const error = screen.getByText(/連携を解除できません。/);
        expect(screen.getByText("Google").compareDocumentPosition(error)).toBe(Node.DOCUMENT_POSITION_FOLLOWING);
        expect(screen.getByText("GitHub").compareDocumentPosition(error)).toBe(Node.DOCUMENT_POSITION_PRECEDING);
    });

    it("二段階認証を変えられなかった理由を出すこと", () => {
        useErrorMessageStore.setState({
            message: null,
            errors: { twoFactorAuthEnabled: ["二段階認証を変更できません。"] },
        });
        renderLogin({});

        expect(screen.getByText(/二段階認証を変更できません。/)).toBeInTheDocument();
    });

    it("操作の答えを待つ間は、パスキーと連携のボタンを押せなくすること", () => {
        renderLogin({ passkeys, authProviders: ["google"] }, { loading: true });

        const buttons = screen.getAllByRole("button");
        expect(buttons).toHaveLength(4);
        buttons.forEach((button) => expect(button).toBeDisabled());
    });

    it("GoogleとGitHubの記号は、読み上げられず、同じ大きさであること", () => {
        renderLogin({ hasPassword: false, authProviders: ["google"] });

        const icons = getBrandIcons(document.body).filter((icon) => getIconSize(icon).width === "22px");
        expect(icons).toHaveLength(2);
        icons.forEach((icon) => {
            expect(icon).not.toHaveAccessibleName();
            expect(getIconSize(icon).height).toBe("22px");
        });
        expect(screen.queryAllByRole("img")).toHaveLength(0);
    });
});
