import { screen } from "@testing-library/react";
import type { ComponentType } from "react";
import { Route, Routes } from "react-router";
import { vi } from "vitest";

// 画面の中身は、それぞれの部品のテストで確かめる。ここでは見出しと戻るのボタンだけを見る
vi.mock("@/features/admin", () => ({
    AdminMenuContainer: () => <div>中身</div>,
    AdminListContainer: () => <div>中身</div>,
    AdminAddContainer: () => <div>中身</div>,
    AdminRoleChangeListContainer: () => <div>中身</div>,
    AnnouncementListContainer: () => <div>中身</div>,
    AnnouncementComposeContainer: () => <div>中身</div>,
    AnnouncementDetailContainer: () => <div>中身</div>,
    TemplateListContainer: () => <div>中身</div>,
    TemplateEditContainer: () => <div>中身</div>,
}));

import { AdminAnnouncementDetail } from "@/pages/AdminAnnouncementDetail";
import { AdminAnnouncementList } from "@/pages/AdminAnnouncementList";
import { AdminAnnouncementNew } from "@/pages/AdminAnnouncementNew";
import { AdminHome } from "@/pages/AdminHome";
import { AdminList } from "@/pages/AdminList";
import { AdminNew } from "@/pages/AdminNew";
import { AdminRoleChangeList } from "@/pages/AdminRoleChangeList";
import { AdminTemplateEdit } from "@/pages/AdminTemplateEdit";
import { AdminTemplateList } from "@/pages/AdminTemplateList";
import { renderWithProviders } from "@/test";

describe("管理の画面の見出しと戻るのボタン", () => {
    it("管理トップには、URL を直接開いたときに職務経歴書の一覧へ移る戻るのボタンを出す", async () => {
        const { user } = renderWithProviders(
            <Routes>
                <Route path="/admin" element={<AdminHome />} />
                <Route path="/resume/list" element={<div>職務経歴書の一覧</div>} />
            </Routes>,
            { route: "/admin" },
        );
        expect(screen.getByRole("heading", { name: "管理" })).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "戻る" }));

        expect(screen.getByText("職務経歴書の一覧")).toBeInTheDocument();
    });

    it.each([
        ["メール・お知らせ配信履歴", AdminAnnouncementList],
        ["新規配信", AdminAnnouncementNew],
        ["配信詳細", AdminAnnouncementDetail],
        ["メール・お知らせテンプレート", AdminTemplateList],
        ["メール・お知らせテンプレート", AdminTemplateEdit],
        ["管理者一覧", AdminList],
        ["管理者を追加", AdminNew],
        ["権限変更履歴", AdminRoleChangeList],
    ] as [string, ComponentType][])("見出し「%s」の画面には、戻るのボタンを出さない", (headline, Page) => {
        renderWithProviders(<Page />);

        expect(screen.getByRole("heading", { name: headline })).toBeInTheDocument();
        expect(screen.getByText("中身")).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "戻る" })).not.toBeInTheDocument();
    });
});
