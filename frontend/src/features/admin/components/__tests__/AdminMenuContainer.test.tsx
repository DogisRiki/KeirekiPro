import { screen, within } from "@testing-library/react";
import { Route, Routes } from "react-router";

import { AdminMenuContainer } from "@/features/admin";
import { renderWithProviders } from "@/test";

const renderMenu = () =>
    renderWithProviders(
        <Routes>
            <Route path="/admin" element={<AdminMenuContainer />} />
            <Route path="/admin/announcements/new" element={<div>新規配信の画面</div>} />
            <Route path="/admin/announcements" element={<div>配信履歴の画面</div>} />
            <Route path="/admin/templates" element={<div>テンプレートの画面</div>} />
        </Routes>,
        { route: "/admin" },
    );

describe("AdminMenuContainer", () => {
    it("メール・お知らせ配信の枠に、説明と3つの画面へ移るボタンを出す", () => {
        renderMenu();

        const group = screen.getByRole("region", { name: "メール・お知らせ配信" });
        expect(within(group).getByRole("heading", { name: "メール・お知らせ配信" })).toBeInTheDocument();
        expect(within(group).getByText("ユーザーにメールとアプリ内のお知らせを配信します。")).toBeInTheDocument();
        expect(
            within(group)
                .getAllByRole("button")
                .map((button) => button.textContent),
        ).toEqual(["新規配信", "メール・お知らせ配信履歴", "メール・お知らせテンプレート"]);
    });

    it.each([
        ["新規配信", "新規配信の画面"],
        ["メール・お知らせ配信履歴", "配信履歴の画面"],
        ["メール・お知らせテンプレート", "テンプレートの画面"],
    ])("%s を押すと%sに移る", async (label, page) => {
        const { user } = renderMenu();

        await user.click(screen.getByRole("button", { name: label }));

        expect(screen.getByText(page)).toBeInTheDocument();
    });
});
