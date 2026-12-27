import type { Resume } from "@/features/resume/types";
import type { ResumeInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * API は空の一覧と、未入力の姓名と職務要約と稼働条件を項目ごと書かない。
 * 一覧の中身は、技術スタックの null の一覧も含めてそのまま写す(保存のときに送る本文を変えないため)
 */
export const toResume = (data: ResumeInfoResponse): Resume => ({
    id: data.id,
    resumeName: data.resumeName,
    date: data.date,
    lastName: data.lastName ?? null,
    firstName: data.firstName ?? null,
    summary: data.summary ?? "",
    workingConditions: {
        availableDays: data.workingConditions?.availableDays ?? "",
        availableFrom: data.workingConditions?.availableFrom ?? "",
        workStyle: data.workingConditions?.workStyle ?? "",
        nearestStation: data.workingConditions?.nearestStation ?? "",
        desiredRate: data.workingConditions?.desiredRate ?? "",
    },
    createdAt: data.createdAt,
    updatedAt: data.updatedAt,
    careers: data.careers ?? [],
    projects: data.projects ?? [],
    certifications: data.certifications ?? [],
    portfolios: data.portfolios ?? [],
    snsPlatforms: data.snsPlatforms ?? [],
    selfPromotions: data.selfPromotions ?? [],
});
