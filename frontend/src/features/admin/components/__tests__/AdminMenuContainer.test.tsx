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
            <Route path="/admin/admins/new" element={<div>管理者を追加する画面</div>} />
            <Route path="/admin/admins" element={<div>管理者の一覧の画面</div>} />
            <Route path="/admin/role-changes" element={<div>履歴の画面</div>} />
        </Routes>,
        { route: "/admin" },
    );

describe("AdminMenuContainer", () => {
    it.each([
        [
            "メール・お知らせ配信",
            "ユーザーにメールとアプリ内のお知らせを配信します。",
            ["新規配信", "メール・お知らせ配信履歴", "メール・お知らせテンプレート"],
        ],
        [
            "管理者",
            "管理者権限の付与・解除と、変更履歴の確認を行います。",
            ["管理者を追加", "管理者一覧", "権限変更履歴"],
        ],
    ])("%sの枠に、説明と3つの画面へ移るボタンを出す", (title, description, buttons) => {
        renderMenu();

        const group = screen.getByRole("region", { name: title });
        expect(within(group).getByRole("heading", { name: title })).toBeInTheDocument();
        expect(within(group).getByText(description)).toBeInTheDocument();
        expect(
            within(group)
                .getAllByRole("button")
                .map((button) => button.textContent),
        ).toEqual(buttons);
    });

    it.each([
        ["新規配信", "新規配信の画面"],
        ["メール・お知らせ配信履歴", "配信履歴の画面"],
        ["メール・お知らせテンプレート", "テンプレートの画面"],
        ["管理者を追加", "管理者を追加する画面"],
        ["管理者一覧", "管理者の一覧の画面"],
        ["権限変更履歴", "履歴の画面"],
    ])("%s を押すと%sに移る", async (label, page) => {
        const { user } = renderMenu();

        await user.click(screen.getByRole("button", { name: label }));

        expect(screen.getByText(page)).toBeInTheDocument();
    });
});
