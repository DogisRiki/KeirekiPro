import type React from "react";

import type {
    AdditionalProcess,
    ContractType,
    Occupation,
    TechStack,
    WorkingConditions as WorkingConditionsResponse,
} from "@/lib/api/generated/keirekiProAPI.schemas";

export type SectionName =
    | "basicInfo"
    | "summary"
    | "workingConditions"
    | "career"
    | "project"
    | "certification"
    | "portfolio"
    | "snsPlatform"
    | "selfPromotion";

export type ListSectionName = Exclude<SectionName, "basicInfo" | "summary" | "workingConditions">;

export interface SectionInfo {
    key: SectionName;
    label: string;
    type: "single" | "list"; // エントリーリストを表示するか否か
    component: React.ComponentType;
}

export interface Process {
    requirements: boolean;
    basicDesign: boolean;
    detailedDesign: boolean;
    implementation: boolean; // 実装・単体テスト
    integrationTest: boolean;
    systemTest: boolean;
    maintenance: boolean; // 運用・保守
}

export type ProcessName = keyof Process | AdditionalProcess;

export interface Career {
    id: string;
    companyName: string;
    startDate: string; // yyyy-MM
    endDate: string | null; // yyyy-MM
    active: boolean;
    contractType: ContractType;
}

/** 未入力の項目は空文字 */
export type WorkingConditions = Required<WorkingConditionsResponse>;

export interface Project {
    id: string;
    companyName: string;
    startDate: string; // yyyy-MM-dd
    endDate: string | null; // yyyy-MM-dd
    active: boolean;
    name: string;
    overview: string;
    url: string; // 未入力は空文字
    teamComp: string;
    scale: string; // 未入力は空文字
    role: string;
    achievement: string;
    process: Process;
    additionalProcesses: AdditionalProcess[];
    techStack: TechStack;
}

export interface Certification {
    id: string;
    name: string;
    date: string; // yyyy-MM-dd
}

export interface Portfolio {
    id: string;
    name: string;
    overview: string;
    techStack: string | null;
    link: string;
}

export interface SnsPlatform {
    id: string;
    name: string;
    link: string;
}

export interface SelfPromotion {
    id: string;
    title: string;
    content: string;
}

export interface Resume {
    id: string;
    resumeName: string;
    occupation: Occupation | null; // 未選択は null
    date: string; // yyyy-MM-dd
    lastName: string | null;
    firstName: string | null;
    summary: string; // 未入力は空文字
    workingConditions: WorkingConditions;
    createdAt: string;
    updatedAt: string;
    careers: Career[];
    projects: Project[];
    certifications: Certification[];
    portfolios: Portfolio[];
    snsPlatforms: SnsPlatform[];
    selfPromotions: SelfPromotion[];
}

/**
 * API の答えの形をそのまま使う(分類の中の一覧は null のこともある)
 */
export type { AdditionalProcess, ContractType, Occupation, TechStack };
