import { screen, within } from "@testing-library/react";
import { useState } from "react";

import { SelectedUserTable } from "@/features/admin";
import type { DraftSelectedUser } from "@/features/admin";
import { renderWithProviders } from "@/test";

const users: DraftSelectedUser[] = Array.from({ length: 23 }, (_, index) => ({
    id: `u-${index + 1}`,
    username: `利用者${index + 1}`,
    email: `user${index + 1}@example.com`,
}));

/** 外した結果を持つ親 */
const Harness = () => {
    const [selected, setSelected] = useState(users);
    return (
        <SelectedUserTable
            users={selected}
            onRemove={(id) => setSelected((current) => current.filter((user) => user.id !== id))}
            onClear={() => setSelected([])}
        />
    );
};

const rowNames = () =>
    within(screen.getByRole("table", { name: "選択したユーザー" }))
        .getAllByRole("row")
        .map((row) => row.firstChild?.textContent);

describe("SelectedUserTable", () => {
    it("10人ずつ出し、ページを切り替え、×で1人を外し、すべて外すで表を消す", async () => {
        const { user } = renderWithProviders(<Harness />);

        expect(screen.getByText("23 人を選択中")).toBeInTheDocument();
        expect(screen.getByText("全 23 人中 1〜10 人を表示")).toBeInTheDocument();
        expect(rowNames()).toEqual(users.slice(0, 10).map((u) => u.username));

        await user.click(screen.getByRole("button", { name: "3ページ目へ" }));
        expect(screen.getByText("全 23 人中 21〜23 人を表示")).toBeInTheDocument();
        expect(rowNames()).toEqual(["利用者21", "利用者22", "利用者23"]);

        // 最後のページの人をすべて外すと、前のページを出す
        for (const name of ["利用者21", "利用者22", "利用者23"]) {
            await user.click(screen.getByRole("button", { name: `${name} を外す` }));
        }
        expect(screen.getByText("20 人を選択中")).toBeInTheDocument();
        expect(screen.getByText("全 20 人中 11〜20 人を表示")).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "すべて外す" }));
        expect(screen.queryByRole("table")).not.toBeInTheDocument();
    });

    it("10人以下ならページの切り替えを出さない", () => {
        renderWithProviders(<SelectedUserTable users={users.slice(0, 2)} onRemove={() => {}} onClear={() => {}} />);

        expect(screen.getByText("全 2 人中 1〜2 人を表示")).toBeInTheDocument();
        expect(screen.queryByRole("navigation")).not.toBeInTheDocument();
    });
});
