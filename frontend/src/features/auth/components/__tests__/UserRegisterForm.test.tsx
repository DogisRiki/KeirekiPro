import { screen } from "@testing-library/react";
import { useState } from "react";
import { vi } from "vitest";

import { UserRegisterForm } from "@/features/auth";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

const NOTE =
    "※サービス終了などの重要なお知らせは、この設定にかかわらず送信されます。設定はユーザー設定からいつでも変更できます。";

/** 受信の設定を画面の中で持ち、変わった値を onAdminMailOptInChange にも知らせる */
const Harness = ({ onAdminMailOptInChange }: { onAdminMailOptInChange: (v: boolean) => void }) => {
    const [adminMailOptIn, setAdminMailOptIn] = useState(true);
    return (
        <UserRegisterForm
            email="new-user@example.com"
            onEmailChange={vi.fn()}
            adminMailOptIn={adminMailOptIn}
            onAdminMailOptInChange={(v) => {
                setAdminMailOptIn(v);
                onAdminMailOptInChange(v);
            }}
            onSubmit={vi.fn()}
        />
    );
};

describe("UserRegisterForm", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("チェックを入れた状態で出し、注意の文を出し、登録のボタンを押せるかに関わらない", async () => {
        const onAdminMailOptInChange = vi.fn();
        const { user } = renderWithProviders(<Harness onAdminMailOptInChange={onAdminMailOptInChange} />);

        const optIn = screen.getByRole("checkbox", { name: "運営からのお知らせメールを受け取る" });
        expect(optIn).toBeChecked();
        expect(optIn).not.toBeRequired();
        expect(screen.getByText(NOTE)).toBeInTheDocument();

        // 規約とプライバシーポリシーに同意するまでは、受信の設定によらず押せない
        const submitButton = screen.getByRole("button", { name: "登録" });
        expect(submitButton).toBeDisabled();
        await user.click(optIn);
        expect(optIn).not.toBeChecked();
        expect(onAdminMailOptInChange).toHaveBeenLastCalledWith(false);
        expect(submitButton).toBeDisabled();

        // 同意すれば、受信の設定のチェックを外したままでも押せる
        await user.click(screen.getByRole("checkbox", { name: /利用規約/ }));
        await user.click(screen.getByRole("checkbox", { name: /プライバシーポリシー/ }));
        expect(submitButton).toBeEnabled();

        await user.click(optIn);
        expect(optIn).toBeChecked();
        expect(onAdminMailOptInChange).toHaveBeenLastCalledWith(true);
        expect(submitButton).toBeEnabled();
    });
});
