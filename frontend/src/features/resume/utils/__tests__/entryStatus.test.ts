import type { Resume, SaveFailure } from "@/features/resume";
import {
    BASIC_INFO_ENTRY_ID,
    formatDateSafe,
    getExportRequirements,
    getSaveStatus,
    isEntryComplete,
    OCCUPATION_ENTRY_ID,
    SUMMARY_ENTRY_ID,
    TEMP_ID_PREFIX,
    WORKING_CONDITIONS_ENTRY_ID,
} from "@/features/resume";

import { cloneResume } from "../../components/__tests__/resumeTestData";

const TEMP_ID = `${TEMP_ID_PREFIX}1`;

const fullResume = (): Resume =>
    cloneResume({
        certifications: [{ id: "certification-1", name: "基本情報技術者", date: "2020-04" }],
        portfolios: [
            { id: "portfolio-1", name: "Portfolio A", overview: "概要", techStack: null, link: "https://a.example" },
        ],
        snsPlatforms: [{ id: "sns-1", name: "GitHub", link: "https://github.com/example" }],
        selfPromotions: [{ id: "self-1", title: "強み", content: "内容" }],
    });

const listKeys = ["careers", "projects", "certifications", "portfolios", "snsPlatforms", "selfPromotions"] as const;

const withEntryPatch = (entryId: string, patch: Record<string, unknown>): Resume => {
    const resume = fullResume();
    const lists = listKeys.map((key) => [
        key,
        resume[key].map((entry) => (entry.id === entryId ? { ...entry, ...patch } : entry)),
    ]);
    return { ...resume, ...(Object.fromEntries(lists) as Partial<Resume>) };
};

describe("formatDateSafe", () => {
    it.each([
        ["2024-05-06T00:00:00", "2024-05-06"],
        ["invalid-date", ""],
        ["", ""],
        [null, ""],
        [undefined, ""],
    ])("%s を %s にすること", (date, expected) => {
        expect(formatDateSafe(date)).toBe(expected);
    });
});

describe("isEntryComplete", () => {
    it.each([
        BASIC_INFO_ENTRY_ID,
        SUMMARY_ENTRY_ID,
        // 次の2つは、未入力でも保存する
        OCCUPATION_ENTRY_ID,
        WORKING_CONDITIONS_ENTRY_ID,
        "career-1",
        "project-1",
        "certification-1",
        "portfolio-1",
        "sns-1",
        "self-1",
    ])("%s の必須項目がすべて入力済みのときは、そろっていると判定すること", (entryId) => {
        expect(isEntryComplete(fullResume(), entryId)).toBe(true);
    });

    it.each(["resumeName", "date", "lastName", "firstName"])(
        "基本情報の %s が空のときは、そろっていないと判定すること",
        (field) => {
            expect(isEntryComplete({ ...fullResume(), [field]: "" }, BASIC_INFO_ENTRY_ID)).toBe(false);
        },
    );

    it.each(["", " \n　"])("職務要約が %j のときは、そろっていないと判定すること", (summary) => {
        expect(isEntryComplete({ ...fullResume(), summary }, SUMMARY_ENTRY_ID)).toBe(false);
    });

    it.each([
        ["career-1", ["companyName", "startDate"]],
        ["project-1", ["companyName", "startDate", "name", "overview", "teamComp", "role", "achievement"]],
        ["certification-1", ["name", "date"]],
        ["portfolio-1", ["name", "overview", "link"]],
        ["sns-1", ["name", "link"]],
        ["self-1", ["title", "content"]],
    ])("%s の必須項目が1つでも空か空白だけのときは、そろっていないと判定すること", (entryId, fields) => {
        const results = fields.flatMap((field) =>
            ["", "  "].map((value) => isEntryComplete(withEntryPatch(entryId, { [field]: value }), entryId)),
        );

        expect(results).toEqual(fields.flatMap(() => [false, false]));
    });

    it.each(["career-1", "project-1"])("%s は、継続中でないときだけ終了年月を必須とすること", (entryId) => {
        const check = (patch: Record<string, unknown>) => isEntryComplete(withEntryPatch(entryId, patch), entryId);

        expect(check({ active: true, endDate: null })).toBe(true);
        expect(check({ active: false, endDate: null })).toBe(false);
        expect(check({ active: false, endDate: "2024-01" })).toBe(true);
    });

    it("ポートフォリオの技術スタックは必須としないこと", () => {
        expect(isEntryComplete(withEntryPatch("portfolio-1", { techStack: "" }), "portfolio-1")).toBe(true);
    });

    it("職務経歴書に無いIDは、そろっていないと判定すること", () => {
        expect(isEntryComplete(fullResume(), "career-99")).toBe(false);
    });
});

describe("getSaveStatus", () => {
    const status = (
        dirtyIds: string[],
        {
            resume = fullResume(),
            savingEntryId = null,
            saveFailures = {},
        }: {
            resume?: Resume | null;
            savingEntryId?: string | null;
            saveFailures?: { [entryId: string]: SaveFailure };
        } = {},
    ) => getSaveStatus({ resume, dirtyEntryIds: new Set(dirtyIds), savingEntryId, saveFailures });

    const incomplete = () => withEntryPatch("career-1", { startDate: "" });

    it("未保存のエントリーが無いときは saved にすること", () => {
        expect(status([])).toEqual({ kind: "saved" });
        expect(status([], { resume: null })).toEqual({ kind: "saved" });
    });

    it("保存中は、ほかのエントリーが失敗していても saving にすること", () => {
        expect(
            status(["career-1", "project-1"], {
                savingEntryId: "career-1",
                saveFailures: { "project-1": "rejected" },
            }),
        ).toEqual({ kind: "saving" });
    });

    it.each(["connection", "rejected"] as const)(
        "未保存のエントリーの保存が %s で失敗したときは、failed と、失敗した項目の名前にすること",
        (failure) => {
            expect(status(["career-1", "project-1"], { saveFailures: { "project-1": failure } })).toEqual({
                kind: "failed",
                target: "プロジェクト",
            });
        },
    );

    it("必須項目がそろった未保存のエントリーがあるときは、保存を待っている間も saving にすること", () => {
        expect(status(["career-1", "project-1"], { resume: incomplete() })).toEqual({ kind: "saving" });
    });

    it.each([
        [BASIC_INFO_ENTRY_ID, "基本情報"],
        [SUMMARY_ENTRY_ID, "職務要約"],
        ["career-1", "職歴"],
        ["project-1", "プロジェクト"],
        ["certification-1", "保有資格"],
        ["portfolio-1", "ポートフォリオ"],
        ["sns-1", "SNS"],
        ["self-1", "自己PR"],
    ])("未保存の %s だけが必須項目の未入力のときは、incomplete と「%s」にすること", (entryId, target) => {
        const blank = { companyName: "", name: "", title: "" };
        const resume = { ...withEntryPatch(entryId, blank), lastName: "", summary: "" };

        expect(status([entryId], { resume })).toEqual({ kind: "incomplete", target });
    });

    it("職種の保存に失敗したときは、対象を「基本情報」にすること", () => {
        const saveFailures = { [OCCUPATION_ENTRY_ID]: "rejected" } as const;

        expect(status([OCCUPATION_ENTRY_ID], { saveFailures })).toEqual({ kind: "failed", target: "基本情報" });
    });

    it("稼働条件の保存に失敗したときは、対象を「稼働条件」にすること", () => {
        const saveFailures = { [WORKING_CONDITIONS_ENTRY_ID]: "rejected" } as const;

        expect(status([WORKING_CONDITIONS_ENTRY_ID], { saveFailures })).toEqual({ kind: "failed", target: "稼働条件" });
    });

    it("対象の項目が2件以上あるときは、最初の1件の名前に残りの件数を付けること", () => {
        const resume = { ...incomplete(), lastName: "" };
        const saveFailures = { "sns-1": "rejected", "self-1": "connection", "project-1": "connection" } as const;

        expect(status(["career-1", BASIC_INFO_ENTRY_ID], { resume })).toEqual({
            kind: "incomplete",
            target: "職歴ほか1件",
        });
        expect(status(["career-1", "sns-1", "self-1", "project-1"], { resume, saveFailures })).toEqual({
            kind: "failed",
            target: "SNSほか2件",
        });
    });
});

describe("getExportRequirements", () => {
    const missing = (resume: Resume) =>
        getExportRequirements(resume)
            .filter(({ isFilled }) => !isFilled)
            .map(({ label }) => label);

    it("必要な7項目を、決まった順で返すこと", () => {
        expect(getExportRequirements(fullResume()).map(({ label }) => label)).toEqual([
            "日付",
            "姓",
            "名",
            "職務要約",
            "職歴",
            "プロジェクト",
            "自己PR",
        ]);
    });

    it("すべて入力済みのときは、不足を無しとすること", () => {
        expect(missing(fullResume())).toEqual([]);
    });

    it.each([
        ["日付", { date: "invalid-date" }],
        ["姓", { lastName: " " }],
        ["名", { firstName: "" }],
        ["職務要約", { summary: " " }],
        ["職歴", { careers: [] }],
        ["プロジェクト", { projects: [] }],
        ["自己PR", { selfPromotions: [] }],
    ] satisfies [string, Partial<Resume>][])("%s だけが無いときは、その項目だけを不足とすること", (label, patch) => {
        expect(missing({ ...fullResume(), ...patch })).toEqual([label]);
    });

    it("職歴、プロジェクト、自己PRは、まだ保存していないものだけのときは不足とすること", () => {
        const resume = fullResume();
        const unsaved: Resume = {
            ...resume,
            careers: resume.careers.map((entry) => ({ ...entry, id: TEMP_ID })),
            projects: resume.projects.map((entry) => ({ ...entry, id: TEMP_ID })),
            selfPromotions: resume.selfPromotions.map((entry) => ({ ...entry, id: TEMP_ID })),
        };

        expect(missing(unsaved)).toEqual(["職歴", "プロジェクト", "自己PR"]);
    });
});
