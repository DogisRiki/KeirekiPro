import { screen } from "@testing-library/react";
import { vi } from "vitest";

import { AdminMailOptInSwitch } from "@/features/user";
import { renderWithProviders } from "@/test";

describe("AdminMailOptInSwitch", () => {
    it("スイッチと重要なお知らせは届く説明を出す", async () => {
        const onToggle = vi.fn();
        const { user, unmount } = renderWithProviders(<AdminMailOptInSwitch enabled={true} onToggle={onToggle} />);

        const toggle = screen.getByRole("switch", { name: /お知らせメールの受信/ });
        expect(toggle).toBeChecked();
        expect(
            screen.getByText("受信しない設定にしても、サービス終了などの重要なお知らせは送信されます"),
        ).toBeInTheDocument();

        await user.click(toggle);
        expect(onToggle).toHaveBeenCalledWith(false);

        unmount();
        renderWithProviders(<AdminMailOptInSwitch enabled={false} onToggle={onToggle} />);
        const offToggle = screen.getByRole("switch", { name: /お知らせメールの受信/ });
        expect(offToggle).not.toBeChecked();

        await user.click(offToggle);
        expect(onToggle).toHaveBeenLastCalledWith(true);
    });
});
