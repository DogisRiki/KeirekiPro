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
    it.each([
        ["管理", AdminHome, "/resume/list", "職務経歴書の一覧"],
        ["メール・お知らせ配信履歴", AdminAnnouncementList, "/admin", "管理の画面"],
        ["新規配信", AdminAnnouncementNew, "/admin", "管理の画面"],
        ["配信詳細", AdminAnnouncementDetail, "/admin", "管理の画面"],
        ["メール・お知らせテンプレート", AdminTemplateList, "/admin", "管理の画面"],
        ["メール・お知らせテンプレート", AdminTemplateEdit, "/admin", "管理の画面"],
        ["管理者一覧", AdminList, "/admin", "管理の画面"],
        ["管理者を追加", AdminNew, "/admin", "管理の画面"],
        ["権限変更履歴", AdminRoleChangeList, "/admin", "管理の画面"],
    ] as [string, ComponentType, string, string][])(
        "見出し「%s」と、URL を直接開いたときに戻り先へ移る戻るのボタンを出す",
        async (headline, Page, fallbackPath, fallbackPage) => {
            const { user } = renderWithProviders(
                <Routes>
                    <Route path="/page" element={<Page />} />
                    <Route path={fallbackPath} element={<div>{fallbackPage}</div>} />
                </Routes>,
                { route: "/page" },
            );

            expect(screen.getByRole("heading", { name: headline })).toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "戻る" }));

            expect(screen.getByText(fallbackPage)).toBeInTheDocument();
        },
    );
});
