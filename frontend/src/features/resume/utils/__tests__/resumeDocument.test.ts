import type { Career, Project, Resume } from "@/features/resume";
import { buildResumeDocument } from "@/features/resume";

import { cloneResume, emptyTechStack } from "../../components/__tests__/resumeTestData";

const project = (overrides: Partial<Project>): Project => ({ ...cloneResume().projects[0]!, ...overrides });

const withLanguages = (languages: string[], overrides: Partial<Project>): Project =>
    project({ ...overrides, techStack: { ...emptyTechStack, backend: { languages } } });

const build = (overrides: Partial<Resume>) => buildResumeDocument(cloneResume({ date: "2024-03-01", ...overrides }));

describe("buildResumeDocument", () => {
    it.each(["", "Invalid Date"])("日付が「%s」のときは、日付を空にすること", (date) => {
        const resumeDocument = build({
            date,
            careers: [
                {
                    id: "career-1",
                    companyName: "Company A",
                    startDate: date,
                    endDate: date,
                    active: false,
                    contractType: "employee",
                },
            ],
            projects: [project({ startDate: date, endDate: date, active: false })],
            certifications: [{ id: "certification-1", name: "資格", date }],
        });

        expect(resumeDocument.asOfDate).toBe("");
        expect(resumeDocument.careers).toEqual([{ period: "", companyName: "Company A" }]);
        expect(resumeDocument.companies[0]).toMatchObject({
            period: "",
            projects: [{ periodStart: "", periodEnd: "" }],
        });
        expect(resumeDocument.certifications).toEqual([{ acquiredAt: "", name: "資格" }]);
    });

    it("終了の年月を入力していない期間は、開始の年月だけを表示すること", () => {
        const { careers } = build({
            careers: [
                {
                    id: "career-1",
                    companyName: "Company A",
                    startDate: "2020-01",
                    endDate: null,
                    active: false,
                    contractType: "employee",
                },
            ],
        });

        expect(careers[0]?.period).toBe("2020年1月 〜 ");
    });

    it.each([
        { lastName: "山田", firstName: null, fullName: "山田" },
        { lastName: null, firstName: "太郎", fullName: "太郎" },
        { lastName: null, firstName: null, fullName: "" },
    ])("氏名の片方($lastName、$firstName)だけでも、余分な空白を付けないこと", ({ fullName, ...name }) => {
        expect(build(name).fullName).toBe(fullName);
    });

    it("期間が分からないプロジェクトの技術は、年数を付けずに表示すること", () => {
        const { skills } = build({
            projects: [withLanguages(["Go"], { startDate: "", endDate: null, active: true })],
        });

        expect(skills).toEqual([{ label: "言語", skills: [{ name: "Go", experience: "" }] }]);
    });

    it("書類の日付より後に始まる継続中のプロジェクトは、年数に含めないこと", () => {
        const { skills } = build({
            projects: [
                withLanguages(["Go"], { startDate: "2025-01", endDate: null, active: true }),
                withLanguages(["Go"], { startDate: "2023-01", endDate: "2023-12", active: false }),
            ],
        });

        expect(skills[0]?.skills).toEqual([{ name: "Go", experience: "1年" }]);
    });

    it.each([
        { name: "離れた期間", second: ["2021-03", "2021-04"], experience: "4か月" },
        { name: "重なる期間", second: ["2020-02", "2020-03"], experience: "3か月" },
        { name: "含まれる期間", second: ["2020-01", "2020-01"], experience: "2か月" },
        { name: "続く期間", second: ["2020-03", "2020-12"], experience: "1年" },
    ])("$name の月を、重ならないように合計すること", ({ second, experience }) => {
        const { skills } = build({
            projects: [
                withLanguages(["Go"], { startDate: "2020-01", endDate: "2020-02", active: false }),
                withLanguages(["Go"], { startDate: second[0], endDate: second[1], active: false }),
            ],
        });

        expect(skills[0]?.skills).toEqual([{ name: "Go", experience }]);
    });

    it("経験の長い順に並べ、同じ長さなら入力した順に並べること", () => {
        const { skills } = build({
            projects: [
                withLanguages(["B", "A"], { startDate: "2020-01", endDate: "2020-01", active: false }),
                withLanguages(["C"], { startDate: "2020-01", endDate: "2020-06", active: false }),
            ],
        });

        expect(skills[0]?.skills.map(({ name }) => name)).toEqual(["C", "B", "A"]);
    });

    it("稼働条件は、入力した項目だけを決まった順に並べること", () => {
        const { conditions } = build({
            workingConditions: {
                desiredRate: "月60万円",
                nearestStation: "渋谷駅",
                workStyle: "リモート",
                availableFrom: " 　",
                availableDays: "週3日",
            },
        });

        expect(conditions).toEqual([
            { label: "稼働可能日数", value: "週3日" },
            { label: "稼働形態", value: "リモート" },
            { label: "最寄り駅", value: "渋谷駅" },
            { label: "希望単価", value: "月60万円" },
        ]);
    });

    it("入力の途中で開始年月の無い業務委託の職歴は、プロジェクトの取引先の判定に使わないこと", () => {
        const freelance: Career = {
            id: "career-1",
            companyName: "屋号",
            startDate: "",
            endDate: null,
            active: true,
            contractType: "freelance",
        };
        const isClient = (startDate: string) =>
            build({
                careers: [{ ...freelance, startDate }],
                projects: [project({ companyName: "取引先", startDate: "2023-01", endDate: null, active: true })],
            }).companies[0]?.isClient;

        expect(isClient("")).toBe(false);
        expect(isClient("2024-01")).toBe(true);
    });

    it("同じ会社名の業務委託と会社員が、プロジェクトの全期間と重なるときは、先に並ぶ職歴に合わせること", () => {
        const career = { companyName: "Company A", endDate: null, active: true };
        const { companies } = build({
            careers: [
                { ...career, id: "career-1", startDate: "2024-04", contractType: "freelance" },
                { ...career, id: "career-2", startDate: "2020-04", contractType: "employee" },
            ],
            projects: [
                project({ companyName: "Company A", startDate: "2025-04", endDate: "2025-06", active: false }),
                project({ companyName: "Company A", startDate: "2025-04", endDate: null, active: true }),
            ],
        });

        expect(companies).toHaveLength(1);
        expect(companies[0]).toMatchObject({ isClient: true, period: "2024年4月 〜 現在" });
    });

    it("会社名を入力していないプロジェクトには、会社名の無い職歴の期間を付けないこと", () => {
        const { companies } = build({
            careers: [
                {
                    id: "career-1",
                    companyName: "",
                    startDate: "2020-01",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
            ],
            projects: [project({ companyName: "" })],
        });

        expect(companies[0]).toMatchObject({ name: "", period: "" });
    });
});
