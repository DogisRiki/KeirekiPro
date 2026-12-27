import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";

import type { Project, TechStack } from "@/features/resume";
import { TechStackFieldList, techStackInfo, useResumeStore } from "@/features/resume";
import { protectedFetch } from "@/lib/apiClient";
import { createApiResponse, renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume, emptyTechStack } from "../../../__tests__/resumeTestData";

/** カテゴリごとに見分けられる値を入れる */
const masterTechStack: TechStack = {
    ...structuredClone(emptyTechStack),
    frontend: { ...emptyTechStack.frontend, languages: ["TypeScript", "JavaScript"] },
    backend: { ...emptyTechStack.backend, languages: ["Java", "Kotlin"] },
};

const renderList = ({
    project = {},
    activeEntryId = "project-1",
}: { project?: Partial<Project>; activeEntryId?: string | null } = {}) => {
    const base = cloneResume();
    const store = useResumeStore.getState();
    store.setResume({ ...base, projects: [{ ...base.projects[0], ...project }] });
    store.setActiveSection("project");
    store.setActiveEntryId(activeEntryId);
    return renderWithProviders(<TechStackFieldList />);
};

const currentTechStack = () => useResumeStore.getState().resume?.projects[0].techStack;

const searchInput = () => screen.getByRole("combobox", { name: "技術スタックを検索して追加" });

const typeKeyword = (keyword: string) => {
    act(() => searchInput().focus());
    fireEvent.change(searchInput(), { target: { value: keyword } });
};

const search = async (keyword: string) => {
    typeKeyword(keyword);
    return (await screen.findAllByRole("option")).map((option) => option.textContent);
};

/**
 * 閉じたカテゴリの欄は隠れるため、開いたカテゴリの欄だけが操作の対象になる
 */
const openCategory = async (user: ReturnType<typeof renderList>["user"], title: string) => {
    const summary = screen.getByRole("button", { name: title });
    await user.click(summary);
    await waitFor(() => expect(summary).toHaveAttribute("aria-expanded", "true"));
};

describe("TechStackFieldList", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(masterTechStack));
    });

    it.each(techStackInfo)("$title を開くと、そのカテゴリの入力欄を表示すること", async ({ title, fields }) => {
        const { user } = renderList();

        await openCategory(user, title);

        const categoryFields = screen.getAllByRole("combobox").filter((input) => input !== searchInput());
        expect(categoryFields).toHaveLength(fields.length);
        fields.forEach((field) => {
            expect(screen.getByRole("combobox", { name: field.label })).toBeInTheDocument();
        });
    });

    it("プロジェクトで選んでいる値を、対応する欄に表示すること", async () => {
        const { user } = renderList({
            project: {
                techStack: {
                    ...structuredClone(emptyTechStack),
                    backend: { ...emptyTechStack.backend, languages: ["Java"] },
                },
            },
        });

        await openCategory(user, "フロントエンド");
        expect(screen.queryByRole("button", { name: "Java" })).not.toBeInTheDocument();

        await openCategory(user, "バックエンド");
        expect(screen.getByRole("button", { name: "Java" })).toBeInTheDocument();
    });

    it("欄の候補には、マスタの同じ項目の値を出すこと", async () => {
        const { user } = renderList();

        await openCategory(user, "バックエンド");
        await user.click(screen.getByRole("combobox", { name: "言語" }));

        const optionNames = (await screen.findAllByRole("option")).map((option) => option.textContent);
        expect(optionNames).toEqual(["Java", "Kotlin"]);
    });

    it("欄に値を足すと、プロジェクトのその項目だけを更新すること", async () => {
        const original = {
            ...structuredClone(emptyTechStack),
            frontend: { ...emptyTechStack.frontend, languages: ["TypeScript"] },
            tools: { ...emptyTechStack.tools, editors: ["VSCode"] },
        };
        const { user } = renderList({ project: { techStack: original } });

        await openCategory(user, "バックエンド");
        await user.type(screen.getByRole("combobox", { name: "言語" }), "java{Enter}");

        expect(currentTechStack()).toEqual({
            ...original,
            backend: { ...original.backend, languages: ["Java"] },
        });
        expect(useResumeStore.getState().dirtyEntryIds.has("project-1")).toBe(true);
    });

    it("プロジェクトが選ばれていないときは、値を足してもストアを変えないこと", async () => {
        const { user } = renderList({ activeEntryId: null });
        const before = useResumeStore.getState().resume;

        await openCategory(user, "バックエンド");
        await user.type(screen.getByRole("combobox", { name: "言語" }), "Java{Enter}");

        expect(useResumeStore.getState().resume).toBe(before);
        expect(useResumeStore.getState().dirtyEntryIds.size).toBe(0);
    });

    it("プロジェクトに技術スタックが無いときは、値を足してもストアを変えないこと", async () => {
        const { user } = renderList({ project: { techStack: null as unknown as TechStack } });

        await openCategory(user, "バックエンド");
        await user.type(screen.getByRole("combobox", { name: "言語" }), "Java{Enter}");

        expect(currentTechStack()).toBeNull();
        expect(useResumeStore.getState().dirtyEntryIds.size).toBe(0);
    });

    describe("技術スタックの検索", () => {
        const searchMaster: TechStack = {
            ...structuredClone(emptyTechStack),
            frontend: { ...emptyTechStack.frontend, frameworks: ["React"], libraries: ["React Hook Form"] },
            infrastructure: { ...emptyTechStack.infrastructure, containers: ["Docker", "Docker Compose"] },
            tools: { ...emptyTechStack.tools, developmentEnvironments: ["Docker Compose"] },
        };

        beforeEach(() => {
            vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(searchMaster));
        });

        it("分類をまたいだ候補を、分類の名前と一緒に表示すること", async () => {
            renderList();
            expect(screen.queryByRole("option")).not.toBeInTheDocument();

            expect(await search("docker")).toEqual([
                "Dockerインフラ / コンテナ",
                "Docker Composeインフラ / コンテナ",
                "Docker Compose開発支援ツール / 開発環境",
            ]);
        });

        it("選択した職種に合う分類の候補を、先に表示すること", async () => {
            vi.mocked(protectedFetch).mockResolvedValue(
                createApiResponse({
                    ...structuredClone(emptyTechStack),
                    backend: { ...emptyTechStack.backend, languages: ["C"] },
                    embedded: { ...emptyTechStack.embedded, languages: ["C"] },
                }),
            );
            renderList();
            act(() => useResumeStore.getState().updateOccupation("embedded"));

            expect(await search("C")).toEqual(["C組み込み / 言語", "Cバックエンド / 言語"]);
        });

        it.each([
            { keyword: "rea", name: "名前の一部" },
            { keyword: "React", name: "名前の全体" },
        ])("$name を入力して Enter を押すと、先頭の候補を追加し、入力を空にすること", async ({ keyword }) => {
            const original = {
                ...structuredClone(emptyTechStack),
                frontend: { ...emptyTechStack.frontend, frameworks: ["Vue.js"], languages: ["TypeScript"] },
                tools: { ...emptyTechStack.tools, editors: ["VSCode"] },
            };
            const { user } = renderList({ project: { techStack: original } });
            await user.click(searchInput());
            await search(keyword);

            await user.keyboard("{Enter}");

            expect(currentTechStack()).toEqual({
                ...original,
                frontend: { ...original.frontend, frameworks: ["Vue.js", "React"] },
            });
            expect(useResumeStore.getState().dirtyEntryIds.has("project-1")).toBe(true);
            expect(searchInput()).toHaveValue("");
            expect(searchInput()).toHaveFocus();
            expect(screen.queryByRole("option")).not.toBeInTheDocument();
        });

        it("2つの分類にある技術は、選択した候補の分類にだけ追加すること", async () => {
            const { user } = renderList({ project: { techStack: structuredClone(emptyTechStack) } });
            await search("docker compose");

            await user.click(screen.getByRole("option", { name: /開発支援ツール/ }));

            expect(currentTechStack()).toEqual({
                ...emptyTechStack,
                tools: { ...emptyTechStack.tools, developmentEnvironments: ["Docker Compose"] },
            });
        });

        it("追加済みの技術は「追加済み」と表示し、選択できないようにすること", async () => {
            renderList({
                project: {
                    techStack: {
                        ...structuredClone(emptyTechStack),
                        infrastructure: { ...emptyTechStack.infrastructure, containers: ["docker compose"] },
                    },
                },
            });
            await search("docker compose");

            const [inInfrastructure, inTools] = screen.getAllByRole("option");
            expect(inInfrastructure).toHaveTextContent("Docker Compose（追加済み）");
            expect(inInfrastructure).toHaveAttribute("aria-disabled", "true");
            expect(inTools).not.toHaveTextContent("追加済み");
            expect(inTools).toHaveAttribute("aria-disabled", "false");
        });

        it("候補が無いときは、分類の入力項目を使うことを案内すること", async () => {
            renderList();

            typeKeyword("社内フレームワーク");

            expect(await screen.findByText("候補にない技術は、下の分類を開いて入力できます。")).toBeInTheDocument();
        });

        it("候補を読み込んでいる間は、読み込み中であることを表示すること", async () => {
            vi.mocked(protectedFetch).mockReturnValue(new Promise(() => {}));
            renderList();

            typeKeyword("react");

            expect(await screen.findByText("候補を読み込んでいます。")).toBeInTheDocument();
        });

        it.each([
            { name: "Esc を押す", key: "{Escape}" },
            { name: "Tab で離れる", key: "{Tab}" },
        ])("$name と、何も追加せずに入力を空にして候補を閉じること", async ({ key }) => {
            const { user } = renderList();
            const before = currentTechStack();
            await user.click(searchInput());
            await search("react");

            await user.keyboard(key);

            expect(searchInput()).toHaveValue("");
            expect(screen.queryByRole("option")).not.toBeInTheDocument();
            expect(currentTechStack()).toBe(before);
        });
    });

    it("分類の見出しに、その分類に追加済みの技術の名前を表示すること", () => {
        renderList({
            project: {
                techStack: {
                    ...structuredClone(emptyTechStack),
                    backend: { ...emptyTechStack.backend, languages: ["Go"], frameworks: ["Echo"] },
                },
            },
        });

        const summary = screen.getByRole("button", { name: "バックエンド" });
        expect(within(summary).getByText("Go、Echo")).toBeInTheDocument();
        expect(summary).toHaveAccessibleDescription("Go、Echo");
        expect(screen.getByRole("button", { name: "フロントエンド" })).toHaveTextContent(/^フロントエンド$/);
    });
});
