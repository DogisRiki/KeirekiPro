import type { ListSectionName, Occupation } from "@/features/resume";
import {
    buildResumeDocument,
    getEntryExamples,
    getExamples,
    getProcessOptions,
    LONG_TEXT_MAX_LENGTH,
    OCCUPATION_GROUPS,
    processList,
    SUMMARY_MAX_LENGTH,
} from "@/features/resume";

import { cloneResume, emptyTechStack } from "../../components/__tests__/resumeTestData";

/** backend の TestOccupations_MatchSharedFile と TestService_MastersHaveExampleCandidates が、同じファイルを使う */
const files = import.meta.glob<string>(
    "../../../../../../backend/internal/resume/testdata/export/html/{occupations,example_candidates}.json",
    { query: "?raw", import: "default", eager: true },
);

const readFile = (name: string): unknown =>
    JSON.parse(Object.entries(files).find(([path]) => path.endsWith(`/${name}`))![1]);

const shared = readFile("occupations.json") as {
    processes: { code: string; label: string }[];
    occupations: { code: Occupation; processes: string[]; firstSkillLabel: string }[];
};

const occupations = OCCUPATION_GROUPS.flatMap((group) => group.occupations);

const emptyProject = {
    ...cloneResume().projects[0]!,
    process: {
        requirements: false,
        basicDesign: false,
        detailedDesign: false,
        implementation: false,
        integrationTest: false,
        systemTest: false,
        maintenance: false,
    },
};

const fullTechStack = Object.fromEntries(
    Object.entries(emptyTechStack).map(([group, lists]) => [
        group,
        Object.fromEntries(Object.keys(lists).map((name) => [name, [`${group}-${name}`]])),
    ]),
);

describe("職種と作業工程の一覧", () => {
    it("工程の名前と並びが、backend と同じであること", () => {
        expect(Object.entries(processList).map(([code, label]) => ({ code, label }))).toEqual(shared.processes);
    });

    it("職種と並びが、backend と同じであること", () => {
        expect(occupations.map(({ value }) => value)).toEqual(shared.occupations.map(({ code }) => code));
        expect(occupations).toHaveLength(18);
    });

    it.each(shared.occupations)(
        "$code の工程の選択肢と、スキルの一覧の先頭の分類が、backend と同じであること",
        ({ code, processes, firstSkillLabel }) => {
            expect(getProcessOptions(code, emptyProject)).toEqual(processes);

            const { skills } = buildResumeDocument(
                cloneResume({ occupation: code, projects: [{ ...emptyProject, techStack: fullTechStack }] }),
            );
            expect(skills[0]?.label).toBe(firstSkillLabel);
            const names = skills.flatMap((group) => group.skills.map(({ name }) => name));
            expect(new Set(names).size).toBe(names.length);
            expect(names).toHaveLength(54);
        },
    );
});

describe("職種ごとの記入例", () => {
    it.each([{ value: null, label: "未選択" }, ...occupations])(
        "$label の記入例が、すべての項目にあり、入力できる長さであること",
        ({ value }) => {
            const { summary, project, techStack, certification, portfolio, selfPromotion } = getExamples(value);

            const limits: [string, number][] = [
                [summary, SUMMARY_MAX_LENGTH],
                [project.name, 50],
                [project.overview, LONG_TEXT_MAX_LENGTH],
                [project.teamComp, 100],
                [project.scale, 100],
                [project.role, LONG_TEXT_MAX_LENGTH],
                [project.achievements.join("\n"), LONG_TEXT_MAX_LENGTH],
                [techStack, LONG_TEXT_MAX_LENGTH],
                [certification, 50],
                [portfolio.name, 50],
                [portfolio.overview, LONG_TEXT_MAX_LENGTH],
                [portfolio.techStack, LONG_TEXT_MAX_LENGTH],
                [selfPromotion.title, 50],
                [selfPromotion.content, LONG_TEXT_MAX_LENGTH],
            ];
            limits.forEach(([example, max]) => {
                expect(example).not.toBe("");
                expect(example.length).toBeLessThanOrEqual(max);
            });
        },
    );

    it("職種ごとに、違う職務要約とプロジェクトの記入例であること", () => {
        const all = [null, ...occupations.map(({ value }) => value)].map(getExamples);

        expect(new Set(all.map(({ summary }) => summary)).size).toBe(19);
        expect(new Set(all.map(({ project }) => project.name)).size).toBe(19);
    });

    it.each(occupations)("$label のプロジェクトの期間が、職務要約の「直近の◯年間」と同じであること", ({ value }) => {
        const years = Number(/直近の(\d)年間/.exec(getExamples(value).summary)?.[1]);
        const dates = Object.fromEntries(
            getEntryExamples("project", value).map((example) => [example.name, example.value]),
        );

        expect(dates).toMatchObject({ 開始年月: `${2024 - years}/04`, 終了年月: "2024/03" });
    });

    // 入力の候補は backend のデータベースにあるので、候補にあることは backend のテストが確認する
    it("記入例の技術と資格が、候補にあることを backend が確認する一覧と同じであること", () => {
        const all = [null, ...occupations.map(({ value }) => value)].map(getExamples);
        const unique = (names: string[]) => [...new Set(names)].sort();

        expect({
            techStacks: unique(
                all.flatMap(({ techStack, portfolio }) => [
                    ...techStack.split("、"),
                    ...portfolio.techStack.split(", "),
                ]),
            ),
            certifications: unique(all.map(({ certification }) => certification)),
        }).toEqual(readFile("example_candidates.json"));
    });

    it("登録が0件のときの記入例を、職種の内容にすること", () => {
        const read = (section: ListSectionName, occupation: Occupation | null) =>
            getEntryExamples(section, occupation).map(({ value }) => value);

        expect(read("project", null)).toContain("ECサイトのマイクロサービス化プロジェクト");
        expect(read("project", "infrastructure")).toContain("基幹システムのAWS移行プロジェクト");
        expect(read("certification", "infrastructure")).toContain("LPIC-1");
        expect(read("portfolio", "infrastructure")).toContain("自宅サーバーの監視環境");
        expect(read("selfPromotion", "infrastructure")).toContain("安定稼働を支える運用改善力");
        expect(read("snsPlatform", "uiDesigner")).toEqual(["Behance", "https://www.behance.net/example"]);
    });
});
