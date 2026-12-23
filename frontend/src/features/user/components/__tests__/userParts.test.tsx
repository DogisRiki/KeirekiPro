import { fireEvent, screen, waitFor } from "@testing-library/react";
import { vi } from "vitest";

import type { CredentialStatus } from "@/features/user";
import {
    AuthProviderField,
    EmailVerificationStatus,
    PasskeyBox,
    PasswordStatusBox,
    ProfileImageField,
    SettingWarning,
} from "@/features/user";
import type * as ApiClient from "@/lib/apiClient";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import {
    createApiResponse,
    getBrandIcons,
    getIconSize,
    readRequest,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";
import type { Passkey } from "@/types";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

const passwordStatus: CredentialStatus = {
    label: "パスワード設定済み",
    navigationMessage: "変更はこちらから行えます。",
    isWarning: false,
    linkTo: "changePassword",
};

const emailStatus: CredentialStatus = {
    label: "メールアドレスが未設定",
    navigationMessage: "設定はこちらから行えます。",
    isWarning: true,
    linkTo: "setEmail",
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

describe("PasswordStatusBox", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("設定状態と、「こちら」を遷移先へのリンクにした案内を表示すること", () => {
        renderWithProviders(<PasswordStatusBox status={passwordStatus} onSetEmail={vi.fn()} />);

        expect(screen.getByText("パスワード設定済み")).toBeInTheDocument();
        expect(screen.getByRole("link", { name: "こちら" })).toHaveAttribute("href", "/password/change");
        expect(screen.getByText(/変更は/)).toHaveTextContent("変更はこちらから行えます。");
    });

    it("メールアドレスの設定では、「こちら」を押すと本人確認を始める操作を呼ぶこと", async () => {
        const onSetEmail = vi.fn();
        const { user } = renderWithProviders(<PasswordStatusBox status={emailStatus} onSetEmail={onSetEmail} />);

        await user.click(screen.getByRole("button", { name: "こちら" }));

        expect(onSetEmail).toHaveBeenCalledTimes(1);
        expect(screen.queryByRole("link")).not.toBeInTheDocument();
    });

    it("警告のときは、警告のアイコンを出すこと", () => {
        renderWithProviders(<PasswordStatusBox status={emailStatus} onSetEmail={vi.fn()} />);

        expect(screen.getByTestId("CancelIcon")).toBeInTheDocument();
        expect(screen.queryByTestId("CheckCircleIcon")).not.toBeInTheDocument();
    });

    it("警告でないときは、設定済みのアイコンを出すこと", () => {
        renderWithProviders(<PasswordStatusBox status={passwordStatus} onSetEmail={vi.fn()} />);

        expect(screen.getByTestId("CheckCircleIcon")).toBeInTheDocument();
        expect(screen.queryByTestId("CancelIcon")).not.toBeInTheDocument();
    });
});

describe("PasskeyBox", () => {
    const passkeys: Passkey[] = [
        {
            id: "passkey-1",
            name: "Windows Hello",
            createdAt: "2026-12-01T09:00:00+09:00",
            lastUsedAt: "2026-12-20T09:00:00+09:00",
        },
        { id: "passkey-2", name: "iCloud キーチェーン", createdAt: "2026-12-05T09:00:00+09:00", lastUsedAt: null },
    ];
    const props = { passkeys, passkeySupported: true, removable: true, onAdd: vi.fn(), onRemove: vi.fn() };

    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("登録したパスキーごとに、名前と登録日と最終利用日を出し、使っていないものは「なし」にすること", () => {
        renderWithProviders(<PasskeyBox {...props} />);

        expect(screen.getByText("パスキー登録済み")).toBeInTheDocument();
        expect(screen.getByText("Windows Hello")).toBeInTheDocument();
        expect(screen.getByText("登録日 2026/12/01")).toBeInTheDocument();
        expect(screen.getByText("最終利用日 2026/12/20")).toBeInTheDocument();
        expect(screen.getByText("iCloud キーチェーン")).toBeInTheDocument();
        expect(screen.getByText("登録日 2026/12/05")).toBeInTheDocument();
        expect(screen.getByText("最終利用日 なし")).toBeInTheDocument();
    });

    it("「こちら」で追加を、「削除する」でそのパスキーの削除を呼び出し元に伝えること", async () => {
        const onAdd = vi.fn();
        const onRemove = vi.fn();
        const { user } = renderWithProviders(<PasskeyBox {...props} onAdd={onAdd} onRemove={onRemove} />);

        await user.click(screen.getByRole("button", { name: "こちら" }));
        await user.click(screen.getByRole("button", { name: "iCloud キーチェーンを削除する" }));

        expect(onAdd).toHaveBeenCalledTimes(1);
        expect(onRemove).toHaveBeenCalledWith(passkeys[1]);
    });

    it("未登録のときは、登録を案内すること", () => {
        renderWithProviders(<PasskeyBox {...props} passkeys={[]} />);

        expect(screen.getByText("パスキーが未登録")).toBeInTheDocument();
        expect(screen.getByText(/パスキーの登録は/)).toHaveTextContent("パスキーの登録はこちら");
    });

    it("削除できないときは、削除のボタンを出さないこと", () => {
        renderWithProviders(<PasskeyBox {...props} removable={false} />);

        expect(screen.queryByRole("button", { name: /削除する/ })).not.toBeInTheDocument();
        expect(screen.getByRole("button", { name: "こちら" })).toBeInTheDocument();
    });

    it("10個まで登録したときは、追加の代わりに上限を伝えること", () => {
        const full = Array.from({ length: 10 }, (_, index) => ({ ...passkeys[0], id: `passkey-${index}` }));
        renderWithProviders(<PasskeyBox {...props} passkeys={full} />);

        expect(screen.getByText("登録できるパスキーは10個までです。")).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "こちら" })).not.toBeInTheDocument();
    });

    it("パスキーを使えない端末では、追加と削除を出さず、理由を伝えること", () => {
        renderWithProviders(<PasskeyBox {...props} passkeySupported={false} />);

        expect(screen.getByText("お使いの端末またはブラウザは、パスキーに対応していません。")).toBeInTheDocument();
        expect(screen.queryByRole("button")).not.toBeInTheDocument();
    });
});

describe("SettingWarning", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("伝えることがあるときは、警告として表示すること", () => {
        renderWithProviders(<SettingWarning message="Googleとの連携を解除できません" />);

        expect(screen.getByRole("alert")).toHaveTextContent("Googleとの連携を解除できません");
    });

    it("伝えることが無いときは、何も表示しないこと", () => {
        renderWithProviders(<SettingWarning message={null} />);

        expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    });
});

describe("AuthProviderField", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("GoogleとGitHubの記号は読み上げられないこと", () => {
        renderWithProviders(<AuthProviderField connected={["google"]} canRemoveProvider={false} onRemove={vi.fn()} />);

        const icons = getBrandIcons(document.body);
        expect(icons).toHaveLength(2);
        icons.forEach((icon) => expect(icon).not.toHaveAccessibleName());
        expect(screen.queryAllByRole("img")).toHaveLength(0);
    });

    it("記号の大きさはGoogleが24pxで、GitHubが22pxであること", () => {
        renderWithProviders(<AuthProviderField connected={[]} canRemoveProvider={false} onRemove={vi.fn()} />);

        const [google, github] = getBrandIcons(document.body);
        expect(getIconSize(google)).toEqual({ width: "24px", height: "24px" });
        expect(getIconSize(github)).toEqual({ width: "22px", height: "22px" });
    });
});

describe("EmailVerificationStatus", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("pendingEmail があれば設定待ちのメールアドレスを確認待ちとして出す", () => {
        renderWithProviders(
            <EmailVerificationStatus email={null} emailVerified={false} pendingEmail="pending@example.com" />,
        );

        const alert = screen.getByRole("alert");
        expect(alert).toHaveTextContent("確認待ちのメールアドレス: pending@example.com");
        expect(screen.getByRole("button", { name: "確認のメールを送る" })).toBeInTheDocument();
    });

    it("emailVerified が false なら email を確認待ちとして出す", () => {
        renderWithProviders(
            <EmailVerificationStatus email="unverified@example.com" emailVerified={false} pendingEmail={null} />,
        );

        expect(screen.getByRole("alert")).toHaveTextContent("確認待ちのメールアドレス: unverified@example.com");
        expect(screen.getByRole("button", { name: "確認のメールを送る" })).toBeInTheDocument();
    });

    it("pendingEmail と確認前の email の両方があれば、pendingEmail を確認待ちとして出す", () => {
        renderWithProviders(
            <EmailVerificationStatus
                email="unverified@example.com"
                emailVerified={false}
                pendingEmail="pending@example.com"
            />,
        );

        expect(screen.getByRole("alert")).toHaveTextContent("確認待ちのメールアドレス: pending@example.com");
        expect(screen.getByRole("alert")).not.toHaveTextContent("unverified@example.com");
    });

    it("確認済みでメールアドレスの設定待ちが無いアカウントでは、確認待ちの表示を出さない", () => {
        renderWithProviders(
            <EmailVerificationStatus email="verified@example.com" emailVerified={true} pendingEmail={null} />,
        );

        expect(screen.queryByRole("alert")).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "確認のメールを送る" })).not.toBeInTheDocument();
    });

    it("送るボタンを押すと POST /api/users/me/email-verification を呼び、トーストを出す", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));
        const { user } = renderWithProviders(
            <EmailVerificationStatus email={null} emailVerified={false} pendingEmail="pending@example.com" />,
        );

        await user.click(screen.getByRole("button", { name: "確認のメールを送る" }));

        await waitFor(() =>
            expect(readRequest(protectedFetch)).toEqual({
                url: "/api/users/me/email-verification",
                method: "POST",
                body: undefined,
                accept: DEFAULT_ACCEPT,
            }),
        );
        await waitFor(() =>
            expect(useNotificationStore.getState()).toMatchObject({
                message: "確認のメールを送りました。メールの中の確認のリンクを押してください。",
                type: "success",
                isShow: true,
            }),
        );
    });
});
