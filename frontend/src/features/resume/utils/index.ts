import dayjs from "dayjs";
import type { ReactElement } from "react";
import { createElement } from "react";

import type { ListSectionName, Project, SectionName } from "@/features/resume";
import { sections, TEMP_ID_PREFIX } from "@/features/resume";
import { formatDate } from "@/utils";

export * from "@/features/resume/utils/pdfPreview";

export const isListSection = (section: SectionName): section is ListSectionName =>
    section !== "basicInfo" && section !== "summary" && section !== "workingConditions";

export const createCurrentSection = (activeSection: SectionName): ReactElement => {
    const currentSection = sections.find((section) => section.key === activeSection)!;
    return createElement(currentSection.component);
};

export const getEntryText = (activeSection: SectionName, entry: any) => {
    if (!isListSection(activeSection)) {
        return null;
    }
    switch (activeSection) {
        case "career":
            return {
                primary: entry.companyName,
                secondary: formatPeriod(entry.startDate, entry.endDate, entry.active),
            };
        case "project":
            return {
                primary: entry.name,
                secondary: formatPeriod(entry.startDate, entry.endDate, entry.active),
            };
        case "certification":
            return {
                primary: entry.name,
                secondary: formatDate(entry.date),
            };
        case "portfolio":
            return { primary: entry.name, secondary: entry.link };
        case "snsPlatform":
            return { primary: entry.name, secondary: entry.link };
        case "selfPromotion":
            return { primary: entry.title, secondary: entry.content };
        default:
            return {};
    }
};

/**
 * 期間を「YYYY/MM - YYYY/MM」形式または「YYYY/MM - 現在」形式の文字列に変換する
 */
const formatPeriod = (startDate: string, endDate?: string | null, isCurrent?: boolean): string => {
    if (!startDate) return "";

    const formatYm = (date: string) => {
        return dayjs(date).format("YYYY/MM");
    };

    return `${formatYm(startDate)} - ${isCurrent ? "現在" : endDate ? formatYm(endDate) : ""}`;
};

export const getResumeKey = (activeSection: SectionName) => {
    switch (activeSection) {
        case "career":
            return "careers";
        case "project":
            return "projects";
        case "certification":
            return "certifications";
        case "portfolio":
            return "portfolios";
        case "snsPlatform":
            return "snsPlatforms";
        case "selfPromotion":
            return "selfPromotions";
    }
};

export const isTempId = (id: string | null | undefined): boolean => {
    if (!id) return true;
    return id.startsWith(TEMP_ID_PREFIX);
};

export const getApiId = (id: string | null | undefined): string | null => {
    if (!id || isTempId(id)) return null;
    return id;
};

export const buildPayloadForEntry = (sectionOrType: SectionName | string, entry: any): any => {
    switch (sectionOrType) {
        case "career":
            return {
                companyName: entry.companyName,
                startDate: entry.startDate,
                endDate: entry.endDate,
                isActive: entry.active,
                contractType: entry.contractType,
            };
        case "project": {
            const p = entry as Project;
            return {
                companyName: p.companyName,
                startDate: p.startDate,
                endDate: p.endDate,
                isActive: p.active,
                name: p.name,
                overview: p.overview,
                url: p.url,
                teamComp: p.teamComp,
                scale: p.scale,
                role: p.role,
                achievement: p.achievement,
                requirements: p.process.requirements,
                basicDesign: p.process.basicDesign,
                detailedDesign: p.process.detailedDesign,
                implementation: p.process.implementation,
                integrationTest: p.process.integrationTest,
                systemTest: p.process.systemTest,
                maintenance: p.process.maintenance,
                additionalProcesses: p.additionalProcesses,
                frontendLanguages: p.techStack.frontend?.languages,
                frontendFrameworks: p.techStack.frontend?.frameworks,
                frontendLibraries: p.techStack.frontend?.libraries,
                frontendBuildTools: p.techStack.frontend?.buildTools,
                frontendPackageManagers: p.techStack.frontend?.packageManagers,
                frontendLinters: p.techStack.frontend?.linters,
                frontendFormatters: p.techStack.frontend?.formatters,
                frontendTestingTools: p.techStack.frontend?.testingTools,
                backendLanguages: p.techStack.backend?.languages,
                backendFrameworks: p.techStack.backend?.frameworks,
                backendLibraries: p.techStack.backend?.libraries,
                backendBuildTools: p.techStack.backend?.buildTools,
                backendPackageManagers: p.techStack.backend?.packageManagers,
                backendLinters: p.techStack.backend?.linters,
                backendFormatters: p.techStack.backend?.formatters,
                backendTestingTools: p.techStack.backend?.testingTools,
                ormTools: p.techStack.backend?.ormTools,
                auth: p.techStack.backend?.auth,
                mobileLanguages: p.techStack.mobile?.languages,
                mobileFrameworks: p.techStack.mobile?.frameworks,
                mobileDevelopmentTools: p.techStack.mobile?.developmentTools,
                embeddedLanguages: p.techStack.embedded?.languages,
                embeddedOperatingSystems: p.techStack.embedded?.operatingSystems,
                embeddedDevelopmentTools: p.techStack.embedded?.developmentTools,
                infrastructureLanguages: p.techStack.infrastructure?.languages,
                clouds: p.techStack.infrastructure?.clouds,
                operatingSystems: p.techStack.infrastructure?.operatingSystems,
                virtualizationTools: p.techStack.infrastructure?.virtualizationTools,
                containers: p.techStack.infrastructure?.containers,
                databases: p.techStack.infrastructure?.databases,
                webServers: p.techStack.infrastructure?.webServers,
                networkDevices: p.techStack.infrastructure?.networkDevices,
                ciCdTools: p.techStack.infrastructure?.ciCdTools,
                iacTools: p.techStack.infrastructure?.iacTools,
                monitoringTools: p.techStack.infrastructure?.monitoringTools,
                loggingTools: p.techStack.infrastructure?.loggingTools,
                securityTools: p.techStack.infrastructure?.securityTools,
                dataAiLanguages: p.techStack.dataAi?.languages,
                dataPlatforms: p.techStack.dataAi?.dataPlatforms,
                biTools: p.techStack.dataAi?.biTools,
                etlTools: p.techStack.dataAi?.etlTools,
                machineLearningTools: p.techStack.dataAi?.machineLearningTools,
                generativeAiTools: p.techStack.dataAi?.generativeAiTools,
                sourceControls: p.techStack.tools?.sourceControls,
                projectManagements: p.techStack.tools?.projectManagements,
                communicationTools: p.techStack.tools?.communicationTools,
                documentationTools: p.techStack.tools?.documentationTools,
                apiDevelopmentTools: p.techStack.tools?.apiDevelopmentTools,
                testManagementTools: p.techStack.tools?.testManagementTools,
                designTools: p.techStack.tools?.designTools,
                editors: p.techStack.tools?.editors,
                aiTools: p.techStack.tools?.aiTools,
                businessSystems: p.techStack.tools?.businessSystems,
                developmentEnvironments: p.techStack.tools?.developmentEnvironments,
            };
        }
        case "certification":
            return {
                name: entry.name,
                date: entry.date,
            };
        case "portfolio":
            return {
                name: entry.name,
                overview: entry.overview,
                techStack: entry.techStack === "" ? null : entry.techStack,
                link: entry.link,
            };
        case "snsPlatform":
            return {
                name: entry.name,
                link: entry.link,
            };
        case "selfPromotion":
            return {
                title: entry.title,
                content: entry.content,
            };
        default:
            return entry;
    }
};
