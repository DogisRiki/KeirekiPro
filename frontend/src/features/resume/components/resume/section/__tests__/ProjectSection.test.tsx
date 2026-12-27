import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";

import type { Process, Project } from "@/features/resume";
import { ProjectSection, useResumeStore } from "@/features/resume";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume, emptyTechStack } from "../../../__tests__/resumeTestData";

type FieldErrors = Record<string, string[]>;

const renderSection = ({
    project = {},
    errors,
}: {
    project?: Partial<Project>;
    errors?: FieldErrors;
} = {}) => {
    const base = cloneResume();
    const store = useResumeStore.getState();
    store.setResume({ ...base, projects: [{ ...base.projects[0], ...project }] });
    store.setActiveSection("project");
    store.setActiveEntryId("project-1");
    if (errors) {
        store.setEntryErrors("project-1", errors);
    }
    return renderWithProviders(<ProjectSection />);
};

const currentProject = () => useResumeStore.getState().resume?.projects[0];

const datePickerGroup = (label: RegExp) => screen.getByRole("group", { name: label });

/** MUI は必須・無効・エラーの状態をラベルのクラスにも付ける */
const fieldLabel = (text: string) => screen.getByText(text, { selector: "label" });

/** 作業工程の選択欄(ラベルと関連付いていないため名前が空になる。会社名の欄とは名前で区別する) */
const processSelect = () => screen.getByRole("combobox", { name: "" });

const expectProcessError = (hasError: boolean) => {
    if (hasError) {
        expect(fieldLabel("作業工程")).toHaveClass("Mui-error");
    } else {
        expect(fieldLabel("作業工程")).not.toHaveClass("Mui-error");
    }
};

const textFields = [
    { label: /^プロジェクト名/, key: "name" },
    { label: /^プロジェクト概要/, key: "overview" },
    { label: /^URL/, key: "url" },
    { label: /^チーム構成/, key: "teamComp" },
    { label: /^規模/, key: "scale" },
    { label: /^役割/, key: "role" },
    { label: /^主な成果/, key: "achievement" },
] as const;

const processKeys: (keyof Process)[] = [
    "requirements",
    "basicDesign",
    "detailedDesign",
    "implementation",
    "integrationTest",
    "systemTest",
    "maintenance",
];

describe("ProjectSection", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(emptyTechStack));
    });

    it("プロジェクトが選ばれていないときは、選択を促す文言だけを表示すること", () => {
        useResumeStore.getState().setResume(cloneResume());
        useResumeStore.getState().setActiveSection("project");

        renderWithProviders(<ProjectSection />);

        expect(screen.getByText("一覧からプロジェクトを選択してください。")).toBeInTheDocument();
        expect(screen.queryByRole("textbox", { name: /^プロジェクト名/ })).not.toBeInTheDocument();
    });

    it("職歴の保存でストアの会社名が書き換わると、入力欄に表示し、未保存にしないこと", () => {
        renderSection();

        act(() => {
            const store = useResumeStore.getState();
            store.updateResumeFromServer({ projects: [{ ...store.resume!.projects[0], companyName: "Company B" }] });
        });

        expect(screen.getByRole("combobox", { name: /^会社名/ })).toHaveValue("Company B");
        expect(currentProject()?.companyName).toBe("Company B");
        expect(useResumeStore.getState().dirtyEntryIds.size).toBe(0);
    });

    it("同じ会社名の職歴が2件あっても、会社名の候補に1件だけ表示すること", () => {
        renderSection();
        const { resume, updateResumeFromServer } = useResumeStore.getState();
        const career = { ...resume!.careers[0], companyName: "Company B" };
        act(() =>
            updateResumeFromServer({
                careers: [
                    { ...career, id: "career-b1", contractType: "employee" },
                    { ...career, id: "career-b2", contractType: "freelance" },
                ],
            }),
        );

        fireEvent.change(screen.getByRole("combobox", { name: /^会社名/ }), { target: { value: "Company" } });

        expect(screen.getAllByRole("option").map((option) => option.textContent)).toEqual(["Company B"]);
    });

    it.each(textFields)("$key の入力欄を変更すると、ストアのプロジェクトに反映すること", ({ label, key }) => {
        renderSection();

        fireEvent.change(screen.getByRole("textbox", { name: label }), { target: { value: `新しい${key}` } });

        expect(currentProject()?.[key]).toBe(`新しい${key}`);
        expect(useResumeStore.getState().dirtyEntryIds.has("project-1")).toBe(true);
    });

    it.each(["受発注システムの新規開発（コピー）", "新しいプロジェクト（コピー）"])(
        "複製したプロジェクトの名前「%s」の入力欄を押すと、名前を空にせずに全体を選択すること",
        (name) => {
            renderSection({ project: { name } });
            const input = screen.getByRole<HTMLInputElement>("textbox", { name: /^プロジェクト名/ });
            input.setSelectionRange(0, 0);

            fireEvent.focus(input);

            expect(input).toHaveValue(name);
            expect(input.selectionStart).toBe(0);
            expect(input.selectionEnd).toBe(name.length);
            expect(currentProject()?.name).toBe(name);
            expect(useResumeStore.getState().dirtyEntryIds.has("project-1")).toBe(false);
        },
    );

    it("名前が「新しいプロジェクト」のときに名前の入力欄を押すと、名前を空にすること", () => {
        renderSection({ project: { name: "新しいプロジェクト" } });
        const input = screen.getByRole("textbox", { name: /^プロジェクト名/ });

        fireEvent.focus(input);

        expect(input).toHaveValue("");
        expect(currentProject()?.name).toBe("");
    });

    it.each(["受発注システムの新規開発", "受発注（コピー）システムの新規開発"])(
        "名前「%s」の入力欄を押しても、名前を空にせず、選択もしないこと",
        (name) => {
            renderSection({ project: { name } });
            const input = screen.getByRole<HTMLInputElement>("textbox", { name: /^プロジェクト名/ });
            input.setSelectionRange(0, 0);

            fireEvent.focus(input);

            expect(input).toHaveValue(name);
            expect(input.selectionEnd).toBe(0);
        },
    );

    it.each(textFields)("$key にエラーがあるときは、その欄をエラー表示にしてメッセージを出すこと", ({ label, key }) => {
        renderSection({ errors: { [key]: [`${key}のエラー`] } });

        expect(screen.getByRole("textbox", { name: label })).toHaveAttribute("aria-invalid", "true");
        expect(screen.getByText(`${key}のエラー`)).toBeInTheDocument();
        textFields
            .filter((field) => field.key !== key)
            .forEach((field) => {
                expect(screen.getByRole("textbox", { name: field.label })).toHaveAttribute("aria-invalid", "false");
            });
    });

    it("会社名にエラーがあるときは、会社名の欄をエラー表示にしてメッセージを出すこと", () => {
        renderSection({ errors: { companyName: ["会社名のエラー"] } });

        expect(screen.getByRole("combobox", { name: /^会社名/ })).toHaveAttribute("aria-invalid", "true");
        expect(screen.getByText("会社名のエラー")).toBeInTheDocument();
    });

    it("技術スタックにエラーがあるときは、技術スタックの一覧の上にメッセージを出すこと", () => {
        renderSection({ errors: { techStack: ["技術スタックの数のエラー", "技術スタックの長さのエラー"] } });

        const message = screen.getByText(/技術スタックの数のエラー/);
        expect(message).toHaveTextContent("技術スタックの長さのエラー");
        expect(message).toHaveClass("Mui-error");
        const [firstStack] = screen.getAllByRole("button", { name: /フロントエンド/ });
        expect(message.compareDocumentPosition(firstStack)).toBe(Node.DOCUMENT_POSITION_FOLLOWING);
        textFields.forEach(({ label }) => {
            expect(screen.getByRole("textbox", { name: label })).toHaveAttribute("aria-invalid", "false");
        });
    });

    it("エラーが無いときは、どの欄もエラー表示にしないこと", () => {
        renderSection();

        expect(screen.getByRole("combobox", { name: /^会社名/ })).toHaveAttribute("aria-invalid", "false");
        textFields.forEach(({ label }) => {
            expect(screen.getByRole("textbox", { name: label })).toHaveAttribute("aria-invalid", "false");
        });
        expect(datePickerGroup(/^プロジェクト開始年月/)).toHaveAttribute("aria-invalid", "false");
        expect(datePickerGroup(/^プロジェクト終了年月/)).toHaveAttribute("aria-invalid", "false");
    });

    it("開始年月にエラーがあるときは、開始年月の欄だけをエラー表示にすること", () => {
        renderSection({ errors: { startDate: ["開始年月のエラー"] } });

        expect(datePickerGroup(/^プロジェクト開始年月/)).toHaveAttribute("aria-invalid", "true");
        expect(datePickerGroup(/^プロジェクト終了年月/)).toHaveAttribute("aria-invalid", "false");
        expect(screen.getByText("開始年月のエラー")).toBeInTheDocument();
    });

    it("終了年月にエラーがあるときは、終了年月の欄だけをエラー表示にすること", () => {
        renderSection({ project: { active: false, endDate: "2021-03" }, errors: { endDate: ["終了年月のエラー"] } });

        expect(datePickerGroup(/^プロジェクト終了年月/)).toHaveAttribute("aria-invalid", "true");
        expect(datePickerGroup(/^プロジェクト開始年月/)).toHaveAttribute("aria-invalid", "false");
        expect(screen.getByText("終了年月のエラー")).toBeInTheDocument();
    });

    it("担当中のときは、終了年月を必須にせず、入力できないようにすること", () => {
        renderSection({ project: { active: true, endDate: null } });

        const endDateField = fieldLabel("プロジェクト終了年月");
        expect(endDateField).not.toHaveClass("Mui-required");
        expect(endDateField).toHaveClass("Mui-disabled");
    });

    it("担当中でないときは、終了年月を必須にすること", () => {
        renderSection({ project: { active: false, endDate: "2021-03" } });

        const endDateField = fieldLabel("プロジェクト終了年月");
        expect(endDateField).toHaveClass("Mui-required");
        expect(endDateField).not.toHaveClass("Mui-disabled");
    });

    it("選ばれている作業工程を、定義の順に読点で区切って表示すること", () => {
        renderSection();

        expect(processSelect()).toHaveTextContent("要件定義、実装・単体テスト");
    });

    it("作業工程の選択肢では、選ばれている工程だけにチェックを付けること", () => {
        renderSection();

        fireEvent.mouseDown(processSelect());
        const listbox = screen.getByRole("listbox");
        const checkedLabels = within(listbox)
            .getAllByRole("option")
            .filter((option) => within(option).getByRole("checkbox").matches(":checked"))
            .map((option) => option.textContent);

        expect(checkedLabels).toEqual(["要件定義", "実装・単体テスト"]);
    });

    it("作業工程を選ぶと、選んだ工程を加えた内容でストアを更新すること", () => {
        renderSection();

        fireEvent.mouseDown(processSelect());
        fireEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "基本設計" }));

        expect(currentProject()?.process).toEqual({
            requirements: true,
            basicDesign: true,
            detailedDesign: false,
            implementation: true,
            integrationTest: false,
            systemTest: false,
            maintenance: false,
        });
        expect(currentProject()?.additionalProcesses).toEqual([]);
    });

    const openProcessLabels = () => {
        fireEvent.mouseDown(processSelect());
        return screen.getAllByRole("option").map((option) => option.textContent);
    };

    it("職種を選択していないときは、開発の7つの工程を選択肢にすること", () => {
        renderSection();

        expect(openProcessLabels()).toEqual([
            "要件定義",
            "基本設計",
            "詳細設計",
            "実装・単体テスト",
            "結合テスト",
            "総合テスト",
            "運用・保守",
        ]);
    });

    it("職種を変更すると、その職種の工程と、選択済みの工程を選択肢にし、別の工程を選んでも選択済みの工程を残すこと", () => {
        renderSection();
        act(() => useResumeStore.getState().updateOccupation("qa"));

        expect(processSelect()).toHaveTextContent("要件定義、実装・単体テスト");
        expect(openProcessLabels()).toEqual([
            "要件定義",
            "実装・単体テスト",
            "テスト計画",
            "テスト設計",
            "テスト実行",
            "不具合管理",
            "テスト自動化",
            "品質分析・改善",
        ]);
        fireEvent.click(screen.getByRole("option", { name: "テスト設計" }));
        fireEvent.click(screen.getByRole("option", { name: "実装・単体テスト" }));

        expect(screen.getByText("要件定義、テスト設計")).toBeInTheDocument();
        expect(currentProject()).toMatchObject({
            process: { requirements: true, implementation: false, systemTest: false },
            additionalProcesses: ["testDesign"],
        });
    });

    it("ほかの職種の工程を外しても、一覧を開いている間は項目とフォーカスを残し、閉じたあとの一覧から除くこと", async () => {
        renderSection();
        act(() => useResumeStore.getState().updateOccupation("qa"));
        fireEvent.mouseDown(processSelect());
        const option = screen.getByRole("option", { name: "実装・単体テスト" });
        act(() => option.focus());
        fireEvent.click(option);

        expect(currentProject()?.process.implementation).toBe(false);
        expect(option).toBeInTheDocument();
        expect(option).toHaveFocus();
        expect(within(option).getByRole("checkbox", { hidden: true })).not.toBeChecked();

        fireEvent.keyDown(option, { key: "Escape" });
        await waitFor(() => expect(screen.queryByRole("listbox")).not.toBeInTheDocument());

        expect(openProcessLabels()).not.toContain("実装・単体テスト");
    });

    it("選ばれている作業工程を選び直すと、その工程を外すこと", () => {
        renderSection();

        fireEvent.mouseDown(processSelect());
        fireEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "要件定義" }));

        expect(currentProject()?.process.requirements).toBe(false);
        expect(currentProject()?.process.implementation).toBe(true);
    });

    it.each([...processKeys, "additionalProcesses"])(
        "工程 %s にエラーがあるときは、作業工程の欄をエラー表示にしてメッセージを出すこと",
        (key) => {
            renderSection({ errors: { [key]: [`${key}のエラー`] } });

            expect(screen.getByText(`${key}のエラー`)).toBeInTheDocument();
            expectProcessError(true);
        },
    );

    it("作業工程のエラーが無いときは、作業工程の欄をエラー表示にしないこと", () => {
        renderSection({ errors: { name: ["プロジェクト名のエラー"] } });

        expectProcessError(false);
    });

    it("複数の工程に同じエラーがあるときは、メッセージを1回だけ出すこと", () => {
        renderSection({
            errors: {
                requirements: ["工程を1つ以上選択してください。"],
                maintenance: ["工程を1つ以上選択してください。", "運用・保守のエラー"],
            },
        });

        expect(screen.getAllByText(/工程を1つ以上選択してください。/)).toHaveLength(1);
        expect(screen.getByText("・ 工程を1つ以上選択してください。 ・ 運用・保守のエラー")).toBeInTheDocument();
    });
});
