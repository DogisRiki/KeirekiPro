import { act, screen, within } from "@testing-library/react";
import { vi } from "vitest";

import type { Resume } from "@/features/resume";
import { ExportRequirements, isTempId, TEMP_ID_PREFIX, useResumeStore } from "@/features/resume";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../__tests__/resumeTestData";

const store = () => useResumeStore.getState();

const emptyResume = (): Resume =>
    cloneResume({ date: "", lastName: "", firstName: "", summary: "", careers: [], projects: [] });

const renderRequirements = (resume: Resume) => {
    store().initializeResume(resume);
    const onEntryOpened = vi.fn();
    const utils = renderWithProviders(<ExportRequirements onEntryOpened={onEntryOpened} />);
    return { ...utils, onEntryOpened };
};

const region = () => screen.getByRole("region", { name: "エクスポートに必要な項目" });

const itemTexts = () =>
    within(region())
        .getAllByRole("listitem")
        .map((item) => (within(item).queryByRole("button") ? item.textContent : `${item.textContent}(入力済み)`));

describe("ExportRequirements", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("入力済みの項目は名前とチェックを、不足している項目はボタンを表示し、残りの数を示すこと", () => {
        renderRequirements(cloneResume({ lastName: "" }));

        expect(itemTexts()).toEqual([
            expect.stringContaining("日付(入力済み)"),
            "姓を入力",
            expect.stringContaining("名(入力済み)"),
            expect.stringContaining("職務要約(入力済み)"),
            expect.stringContaining("職歴(入力済み)"),
            expect.stringContaining("プロジェクト(入力済み)"),
            "自己PRを入力",
        ]);
        expect(within(region()).getAllByTitle("入力済み")).toHaveLength(5);
        expect(within(region()).getByText("あと2項目")).toBeInTheDocument();
    });

    it("入力がそろうと、すべて入力済みと表示し、ボタンを無くすこと", () => {
        renderRequirements(
            cloneResume({ selfPromotions: [{ id: "self-1", title: "強み", content: "内容" }], lastName: "" }),
        );

        act(() => store().updateResume({ lastName: "鈴木" }));

        expect(within(region()).getByText("すべて入力済み")).toBeInTheDocument();
        expect(within(region()).queryByRole("button")).not.toBeInTheDocument();
    });

    it.each([
        { label: "職歴", section: "career", key: "careers" },
        { label: "プロジェクト", section: "project", key: "projects" },
        { label: "自己PR", section: "selfPromotion", key: "selfPromotions" },
    ] as const)(
        "$label のボタンを押すと、そのタブで新しいエントリーを選択し、もう一度押しても増やさないこと",
        async ({ label, section, key }) => {
            const { user, onEntryOpened } = renderRequirements(emptyResume());
            const button = screen.getByRole("button", { name: `${label}を入力` });

            await user.click(button);

            const { activeSection, activeEntryId, resume } = store();
            expect(activeSection).toBe(section);
            expect(resume?.[key].map(({ id }) => id)).toEqual([activeEntryId]);
            expect(isTempId(activeEntryId ?? "")).toBe(true);
            expect(onEntryOpened).toHaveBeenCalledTimes(1);

            act(() => store().setActiveSection("basicInfo"));
            await user.click(button);

            expect(store().resume?.[key]).toHaveLength(1);
            expect(store().activeEntryId).toBe(activeEntryId);
        },
    );

    it("職務要約のボタンを押すと、職務要約の入力画面を表示すること", async () => {
        const { user, onEntryOpened } = renderRequirements(emptyResume());

        await user.click(screen.getByRole("button", { name: "職務要約を入力" }));

        expect(store().activeSection).toBe("summary");
        expect(store().dirtyEntryIds.size).toBe(0);
        expect(onEntryOpened).not.toHaveBeenCalled();
    });

    it("まだ保存していない職歴があるときは、その職歴の入力画面を表示すること", async () => {
        const tempId = `${TEMP_ID_PREFIX}1`;
        const { user } = renderRequirements({
            ...emptyResume(),
            careers: [
                {
                    id: tempId,
                    companyName: "入力中",
                    startDate: "",
                    endDate: null,
                    active: false,
                    contractType: "employee",
                },
            ],
        });

        await user.click(screen.getByRole("button", { name: "職歴を入力" }));

        expect(store().activeEntryId).toBe(tempId);
        expect(store().resume?.careers).toHaveLength(1);
    });

    it("職務経歴書を読み込んでいないときは、何も表示しないこと", () => {
        renderWithProviders(<ExportRequirements onEntryOpened={vi.fn()} />);

        expect(screen.queryByRole("region")).not.toBeInTheDocument();
    });
});
