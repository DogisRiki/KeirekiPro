import type { Project, Resume } from "@/features/resume";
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
            careers: [{ id: "career-1", companyName: "Company A", startDate: date, endDate: date, active: false }],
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
            careers: [{ id: "career-1", companyName: "Company A", startDate: "2020-01", endDate: null, active: false }],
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

    it("会社名を入力していないプロジェクトには、会社名の無い職歴の期間を付けないこと", () => {
        const { companies } = build({
            careers: [{ id: "career-1", companyName: "", startDate: "2020-01", endDate: null, active: true }],
            projects: [project({ companyName: "" })],
        });

        expect(companies[0]).toMatchObject({ name: "", period: "" });
    });
});
