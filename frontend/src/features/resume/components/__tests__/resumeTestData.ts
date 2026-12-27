import type { Resume, TechStack } from "@/features/resume";
import type { GetResumeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const resumeSummaries: GetResumeListResponse["resumes"] = [
    {
        id: "resume-1",
        resumeName: "Alpha Resume",
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-02T00:00:00.000Z",
        missingExportItemCount: 2,
    },
    {
        id: "resume-2",
        resumeName: "Beta Resume",
        createdAt: "2024-02-01T00:00:00.000Z",
        updatedAt: "2024-02-02T00:00:00.000Z",
        missingExportItemCount: 0,
    },
];

export const emptyTechStack: TechStack = {
    frontend: {
        languages: [],
        frameworks: [],
        libraries: [],
        buildTools: [],
        packageManagers: [],
        linters: [],
        formatters: [],
        testingTools: [],
    },
    backend: {
        languages: [],
        frameworks: [],
        libraries: [],
        buildTools: [],
        packageManagers: [],
        linters: [],
        formatters: [],
        testingTools: [],
        ormTools: [],
        auth: [],
    },
    mobile: {
        languages: [],
        frameworks: [],
        developmentTools: [],
    },
    infrastructure: {
        clouds: [],
        operatingSystems: [],
        virtualizationTools: [],
        containers: [],
        databases: [],
        webServers: [],
        networkDevices: [],
        ciCdTools: [],
        iacTools: [],
        monitoringTools: [],
        loggingTools: [],
    },
    dataAi: {
        dataPlatforms: [],
        biTools: [],
        etlTools: [],
        machineLearningTools: [],
        generativeAiTools: [],
    },
    tools: {
        sourceControls: [],
        projectManagements: [],
        communicationTools: [],
        documentationTools: [],
        apiDevelopmentTools: [],
        testManagementTools: [],
        designTools: [],
        editors: [],
        aiTools: [],
        developmentEnvironments: [],
    },
};

const resume: Resume = {
    id: "resume-1",
    resumeName: "Alpha Resume",
    date: "2024-01-01",
    lastName: "Yamada",
    firstName: "Taro",
    summary: "要約",
    workingConditions: { availableDays: "", availableFrom: "", workStyle: "", nearestStation: "", desiredRate: "" },
    createdAt: "2024-01-01T00:00:00.000Z",
    updatedAt: "2024-01-02T00:00:00.000Z",
    careers: [
        {
            id: "career-1",
            companyName: "Company A",
            startDate: "2020-01",
            endDate: null,
            active: true,
            contractType: "employee",
        },
    ],
    projects: [
        {
            id: "project-1",
            companyName: "Company A",
            startDate: "2020-01",
            endDate: null,
            active: true,
            name: "Project A",
            overview: "Project overview",
            teamComp: "Team A",
            role: "Developer",
            achievement: "Delivered features",
            process: {
                requirements: true,
                basicDesign: false,
                detailedDesign: false,
                implementation: true,
                integrationTest: false,
                systemTest: false,
                maintenance: false,
            },
            techStack: emptyTechStack,
        },
    ],
    certifications: [],
    portfolios: [],
    snsPlatforms: [],
    selfPromotions: [],
};

export const cloneResume = (overrides: Partial<Resume> = {}): Resume => ({
    ...structuredClone(resume),
    ...overrides,
});
