import type { Resume } from "@/features/resume/types";
import type { ResumeInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * API は空の一覧と null の姓名と職務要約を項目ごと書かないので、一覧は空の一覧に、姓名は null に、職務要約は空文字にする。
 * 一覧の中身は、技術スタックの null の一覧も含めてそのまま写す(保存のときに送る本文を変えないため)
 */
export const toResume = (data: ResumeInfoResponse): Resume => ({
    id: data.id,
    resumeName: data.resumeName,
    date: data.date,
    lastName: data.lastName ?? null,
    firstName: data.firstName ?? null,
    summary: data.summary ?? "",
    createdAt: data.createdAt,
    updatedAt: data.updatedAt,
    careers: data.careers ?? [],
    projects: data.projects ?? [],
    certifications: data.certifications ?? [],
    portfolios: data.portfolios ?? [],
    snsPlatforms: data.snsPlatforms ?? [],
    selfPromotions: data.selfPromotions ?? [],
});
