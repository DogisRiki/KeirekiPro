import type {
    Career,
    Certification,
    Portfolio,
    Project,
    SectionName,
    SelfPromotion,
    SnsPlatform,
} from "@/features/resume";
import { getResumeKey, TEMP_ID_PREFIX, useResumeStore } from "@/features/resume";

export const createTempId = (): string =>
    typeof crypto !== "undefined" && "randomUUID" in crypto
        ? `${TEMP_ID_PREFIX}${crypto.randomUUID()}`
        : `${TEMP_ID_PREFIX}${Date.now()}-${Math.random().toString(16).slice(2)}`;

type ListEntry = Career | Project | Certification | Portfolio | SnsPlatform | SelfPromotion;

const createNewEntry = (section: SectionName, id: string): ListEntry | null => {
    switch (section) {
        case "career": {
            const entry: Career = {
                id,
                companyName: "新しい職歴",
                startDate: "",
                endDate: null,
                active: false,
                contractType: "employee",
            };
            return entry;
        }
        case "project": {
            const entry: Project = {
                id,
                companyName: "",
                startDate: "",
                endDate: null,
                active: false,
                name: "新しいプロジェクト",
                overview: "",
                url: "",
                teamComp: "",
                scale: "",
                role: "",
                achievement: "",
                process: {
                    requirements: false,
                    basicDesign: false,
                    detailedDesign: false,
                    implementation: false,
                    integrationTest: false,
                    systemTest: false,
                    maintenance: false,
                },
                additionalProcesses: [],
                techStack: {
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
                    embedded: {
                        languages: [],
                        operatingSystems: [],
                        developmentTools: [],
                    },
                    infrastructure: {
                        languages: [],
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
                        securityTools: [],
                    },
                    dataAi: {
                        languages: [],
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
                        businessSystems: [],
                        developmentEnvironments: [],
                    },
                },
            };
            return entry;
        }
        case "certification": {
            const entry: Certification = {
                id,
                name: "新しい資格",
                date: "",
            };
            return entry;
        }
        case "portfolio": {
            const entry: Portfolio = {
                id,
                name: "新しいポートフォリオ",
                overview: "",
                techStack: "",
                link: "",
            };
            return entry;
        }
        case "snsPlatform": {
            const entry: SnsPlatform = {
                id,
                name: "新しいSNSプラットフォーム",
                link: "",
            };
            return entry;
        }
        case "selfPromotion": {
            const entry: SelfPromotion = {
                id,
                title: "新しい自己PR",
                content: "",
            };
            return entry;
        }
        case "basicInfo":
        case "summary":
        case "workingConditions":
        default:
            return null;
    }
};

export const addNewEntry = (): void => {
    const { activeSection, resume, updateSection, setActiveEntryId } = useResumeStore.getState();
    const sectionKey = getResumeKey(activeSection);
    if (!resume || !sectionKey) return;

    const tempId = createTempId();
    const newEntry = createNewEntry(activeSection, tempId);
    if (!newEntry) return;

    const currentList = resume[sectionKey] ?? [];
    updateSection(sectionKey, [newEntry, ...currentList] as typeof currentList);
    setActiveEntryId(tempId);
};
