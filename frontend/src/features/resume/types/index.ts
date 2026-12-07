import type React from "react";

import type { TechStack } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * セクション名
 */
export type SectionName =
    | "basicInfo"
    | "career"
    | "project"
    | "certification"
    | "portfolio"
    | "snsPlatform"
    | "selfPromotion";

/**
 * セクション情報の定義
 */
export interface SectionInfo {
    key: SectionName;
    label: string; // 表示名
    type: "single" | "list"; // セクションタイプ(エントリーリストを表示するか否か)
    component: React.ComponentType; // 対応するコンポーネント
}

/**
 * 作業工程名
 */
type ProcessName =
    | "要件定義"
    | "基本設計"
    | "詳細設計"
    | "実装・単体テスト"
    | "結合テスト"
    | "総合テスト"
    | "運用・保守";

/**
 * 作業工程
 */
export interface Process {
    requirements: boolean; // 要件定義
    basicDesign: boolean; // 基本設計
    detailedDesign: boolean; // 詳細設計
    implementation: boolean; // 実装・単体テスト
    integrationTest: boolean; // 結合テスト
    systemTest: boolean; // 総合テスト
    maintenance: boolean; // 運用・保守
}

/**
 * 作業工程バインド
 */
export type ProcessMap = Record<keyof Process, ProcessName>;

/**
 * 職歴
 */
export interface Career {
    id: string;
    companyName: string;
    startDate: string; // yyyy-MM
    endDate: string | null; // yyyy-MM
    active: boolean;
}

/**
 * プロジェクト
 */
export interface Project {
    id: string;
    companyName: string;
    startDate: string; // yyyy-MM-dd
    endDate: string | null; // yyyy-MM-dd
    active: boolean;
    name: string;
    overview: string;
    teamComp: string;
    role: string;
    achievement: string;
    process: Process;
    techStack: TechStack;
}

/**
 * 資格
 */
export interface Certification {
    id: string;
    name: string;
    date: string; // yyyy-MM-dd
}

/**
 * ポートフォリオ
 */
export interface Portfolio {
    id: string;
    name: string;
    overview: string;
    techStack: string | null;
    link: string;
}

/**
 * SNSプラットフォーム
 */
export interface SnsPlatform {
    id: string;
    name: string;
    link: string;
}

/**
 * 自己PR
 */
export interface SelfPromotion {
    id: string;
    title: string;
    content: string;
}

/**
 * 職務経歴書
 */
export interface Resume {
    id: string;
    resumeName: string;
    date: string; // yyyy-MM-dd
    lastName: string | null;
    firstName: string | null;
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
 * 技術スタック
 *
 * API の答えの形をそのまま使う(分類の中の一覧は null のこともある)
 */
export type { TechStack };
