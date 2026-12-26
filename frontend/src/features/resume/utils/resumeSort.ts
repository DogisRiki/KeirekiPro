import type { ResumeSummary } from "@/lib/api/generated/keirekiProAPI.schemas";

export const RESUME_SORT_LABELS = {
    name: "名前順",
    createdAt: "作成日順",
    updatedAt: "更新日順",
} as const;

export type ResumeSortType = keyof typeof RESUME_SORT_LABELS;

/** 日付の並び順は、新しいものを先にする */
export const compareResumes = (sortType: ResumeSortType) => (a: ResumeSummary, b: ResumeSummary) =>
    sortType === "name"
        ? a.resumeName.normalize("NFKC").localeCompare(b.resumeName.normalize("NFKC"))
        : new Date(b[sortType]).getTime() - new Date(a[sortType]).getTime();
