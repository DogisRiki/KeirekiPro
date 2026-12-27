import type { Occupation, TechStack } from "@/features/resume";
import { createTechStackSearchOptions, filterTechStackSearchOptions, techStackInfo } from "@/features/resume";
import { setNestedValue } from "@/utils";

import { emptyTechStack } from "../../components/__tests__/resumeTestData";

describe("createTechStackSearchOptions", () => {
    it("すべての分類の項目の技術を、分類の名前を付けて候補にすること", () => {
        const fields = techStackInfo.flatMap(({ title, fields }) =>
            fields.map(({ label, path }) => ({ name: path.join("."), path, categoryLabel: `${title} / ${label}` })),
        );
        const master: TechStack = structuredClone(emptyTechStack);
        fields.forEach(({ name, path }) => setNestedValue(master, path, [name]));

        expect(fields).toHaveLength(54);
        expect(createTechStackSearchOptions(master)).toEqual(fields);
    });

    it("値の無い分類があっても、ほかの分類の候補を返すこと", () => {
        expect(createTechStackSearchOptions({ backend: { languages: ["Go"] } } as TechStack)).toEqual([
            { name: "Go", path: ["backend", "languages"], categoryLabel: "バックエンド / 言語" },
        ]);
    });
});

describe("filterTechStackSearchOptions", () => {
    const toOption = (name: string, categoryLabel = "分類") => ({ name, path: ["path"], categoryLabel });
    const options = [
        toOption("Preact"),
        toOption("React Native"),
        toOption("Docker Compose", "A"),
        toOption("React Hook Form"),
        toOption("Docker Swarm"),
        toOption("React"),
        toOption("Docker Compose", "B"),
        toOption("Vue.js"),
    ];

    it("大文字と小文字と前後の空白を区別せず、完全一致、前方一致、部分一致の順に並べること", () => {
        expect(filterTechStackSearchOptions(options, " rEACT ").map(({ name }) => name)).toEqual([
            "React",
            "React Hook Form",
            "React Native",
            "Preact",
        ]);
    });

    it("同じ名前の候補を、隣り合うように並べること", () => {
        expect(
            filterTechStackSearchOptions(options, "docker").map(({ name, categoryLabel }) => [name, categoryLabel]),
        ).toEqual([
            ["Docker Compose", "A"],
            ["Docker Compose", "B"],
            ["Docker Swarm", "分類"],
        ]);
    });

    const languageMaster = {
        backend: { languages: ["Java", "Kotlin", "C", "Python", "Swift"] },
        mobile: { languages: ["Swift", "Kotlin", "Java"] },
        embedded: { languages: ["C", "Python"] },
        infrastructure: { languages: ["Python"] },
        dataAi: { languages: ["Python"] },
    } as TechStack;
    const occupationCases: [Occupation | null, string, string][] = [
        ["mobile", "Swift", "モバイル"],
        ["mobile", "Kotlin", "モバイル"],
        ["mobile", "Java", "モバイル"],
        ["backend", "Swift", "バックエンド"],
        ["backend", "Kotlin", "バックエンド"],
        ["embedded", "C", "組み込み"],
        ["infrastructure", "Python", "インフラ"],
        ["dataScientist", "Python", "データ分析・AI"],
        ["systemEngineer", "Swift", "モバイル"],
        [null, "Swift", "モバイル"],
        [null, "Kotlin", "モバイル"],
        [null, "Java", "バックエンド"],
        [null, "C", "バックエンド"],
    ];

    it.each(occupationCases)("職種が %s のとき、%s の候補は「%s」を先に並べること", (occupation, name, category) => {
        const found = filterTechStackSearchOptions(createTechStackSearchOptions(languageMaster), name, occupation);

        expect(found[0]).toMatchObject({ name, categoryLabel: `${category} / 言語` });
    });

    it.each(["", "  ", "該当しない名前"])("「%s」では、候補を返さないこと", (input) => {
        expect(filterTechStackSearchOptions(options, input)).toEqual([]);
    });
});
