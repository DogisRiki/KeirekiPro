import type { Resume } from "@/features/resume/types";
import type { ResumeInfoResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * API が返した職務経歴書を、ストアに置く職務経歴書に直す
 *
 * API は空の一覧と null の姓名を項目ごと書かないので、一覧は空の一覧に、姓名は null にする。
 * 一覧の中身は、技術スタックの null の一覧も含めてそのまま写す(保存のときに送る本文を変えないため)
 * @param data API が返した職務経歴書
 * @returns ストアに置く職務経歴書
 */
export const toResume = (data: ResumeInfoResponse): Resume => ({
    id: data.id,
    resumeName: data.resumeName,
    date: data.date,
    lastName: data.lastName ?? null,
    firstName: data.firstName ?? null,
    createdAt: data.createdAt,
    updatedAt: data.updatedAt,
    careers: data.careers ?? [],
    projects: data.projects ?? [],
    certifications: data.certifications ?? [],
    portfolios: data.portfolios ?? [],
    snsPlatforms: data.snsPlatforms ?? [],
    selfPromotions: data.selfPromotions ?? [],
});
