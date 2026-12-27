import { toResume } from "@/features/resume";
import type { ResumeInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

import { cloneResume } from "../../components/__tests__/resumeTestData";

const baseResponse: ResumeInfoResponse = {
    id: "resume-1",
    resumeName: "Alpha Resume",
    date: "2024-01-01",
    createdAt: "2024-01-01T00:00:00.000Z",
    updatedAt: "2024-01-02T00:00:00.000Z",
};

describe("toResume", () => {
    it("API が返した項目をそのまま写すこと", () => {
        const response: ResumeInfoResponse = {
            ...baseResponse,
            occupation: "qa",
            lastName: "Yamada",
            firstName: "Taro",
            summary: "要約",
            workingConditions: { availableDays: "週3日", nearestStation: "渋谷駅" },
            careers: [
                {
                    id: "career-1",
                    companyName: "Acme",
                    startDate: "2020-04",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
            ],
            projects: [],
            certifications: [{ id: "certification-1", name: "基本情報技術者", date: "2021-04" }],
            portfolios: [
                {
                    id: "portfolio-1",
                    name: "Portfolio",
                    overview: "概要",
                    techStack: "React",
                    link: "https://example.com",
                },
            ],
            snsPlatforms: [{ id: "sns-1", name: "GitHub", link: "https://github.com/example" }],
            selfPromotions: [{ id: "self-1", title: "強み", content: "内容" }],
        };

        expect(toResume(response)).toEqual({
            id: "resume-1",
            resumeName: "Alpha Resume",
            occupation: "qa",
            date: "2024-01-01",
            lastName: "Yamada",
            firstName: "Taro",
            summary: "要約",
            workingConditions: {
                availableDays: "週3日",
                availableFrom: "",
                workStyle: "",
                nearestStation: "渋谷駅",
                desiredRate: "",
            },
            createdAt: "2024-01-01T00:00:00.000Z",
            updatedAt: "2024-01-02T00:00:00.000Z",
            careers: response.careers,
            projects: [],
            certifications: response.certifications,
            portfolios: response.portfolios,
            snsPlatforms: response.snsPlatforms,
            selfPromotions: response.selfPromotions,
        });
    });

    it("書かれていない一覧を空の一覧にし、書かれていない職種と姓名を null に、職務要約と稼働条件を空文字にすること", () => {
        expect(toResume(baseResponse)).toEqual({
            ...baseResponse,
            occupation: null,
            lastName: null,
            firstName: null,
            summary: "",
            workingConditions: {
                availableDays: "",
                availableFrom: "",
                workStyle: "",
                nearestStation: "",
                desiredRate: "",
            },
            careers: [],
            projects: [],
            certifications: [],
            portfolios: [],
            snsPlatforms: [],
            selfPromotions: [],
        });
    });

    it("プロジェクトに書かれていない URL と規模を空文字に、追加の工程を空の一覧にし、書かれた値は残すこと", () => {
        const { url: _url, scale: _scale, additionalProcesses: _processes, ...project } = cloneResume().projects[0];
        const details = { url: "https://example.com", scale: "200台", additionalProcesses: ["construction" as const] };

        expect(toResume({ ...baseResponse, projects: [project, { ...project, ...details }] }).projects).toEqual([
            { ...project, url: "", scale: "", additionalProcesses: [] },
            { ...project, ...details },
        ]);
    });
});
