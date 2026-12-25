import dayjs from "dayjs";

import type { Resume, SaveFailure, SectionName } from "@/features/resume";
import { BASIC_INFO_ENTRY_ID, getResumeKey, isTempId, sections } from "@/features/resume";

type ListSectionName = Exclude<SectionName, "basicInfo">;

type ListEntryLocation = { section: ListSectionName; entry: { id: string } };

export const formatDateSafe = (date: string | null | undefined): string => {
    if (!date) return "";
    const parsed = dayjs(date);
    return parsed.isValid() ? parsed.format("YYYY-MM-DD") : "";
};

export const findListEntry = (resume: Resume, entryId: string): ListEntryLocation | undefined => {
    for (const { key } of sections) {
        const listKey = getResumeKey(key);
        if (key === "basicInfo" || !listKey) continue;
        const entry = resume[listKey].find((item) => item.id === entryId);
        if (entry) return { section: key, entry };
    }
    return undefined;
};

/** backend が必須とする項目。違うものにすると、自動保存で必須エラーが表示されるか、保存できるのに保存されない */
const REQUIRED_FIELDS: Record<ListSectionName, readonly string[]> = {
    career: ["companyName", "startDate"],
    project: ["companyName", "startDate", "name", "overview", "teamComp", "role", "achievement"],
    certification: ["name", "date"],
    portfolio: ["name", "overview", "link"],
    snsPlatform: ["name", "link"],
    selfPromotion: ["title", "content"],
};

const isFilled = (value: unknown): boolean => typeof value === "string" && value.trim() !== "";

/**
 * エントリーの必須項目がすべて入力済みか
 */
export const isEntryComplete = (resume: Resume, entryId: string): boolean => {
    if (entryId === BASIC_INFO_ENTRY_ID) {
        return [resume.resumeName, formatDateSafe(resume.date), resume.lastName, resume.firstName].every(isFilled);
    }

    const location = findListEntry(resume, entryId);
    if (!location) return false;

    const values = location.entry as Record<string, unknown>;
    const needsEndDate = (location.section === "career" || location.section === "project") && !values.active;
    return (
        REQUIRED_FIELDS[location.section].every((field) => isFilled(values[field])) &&
        (!needsEndDate || isFilled(values.endDate))
    );
};

export type SaveStatus = "saving" | "failed" | "unsaved" | "incomplete" | "saved";

type SaveStatusSource = {
    resume: Resume | null;
    dirtyEntryIds: Set<string>;
    savingEntryId: string | null;
    saveFailures: { [entryId: string]: SaveFailure };
};

export const getSaveStatus = ({ resume, dirtyEntryIds, savingEntryId, saveFailures }: SaveStatusSource): SaveStatus => {
    if (savingEntryId !== null) return "saving";

    const unsavedIds = [...dirtyEntryIds];
    if (!resume || unsavedIds.length === 0) return "saved";
    if (unsavedIds.some((id) => id in saveFailures)) return "failed";
    if (unsavedIds.some((id) => isEntryComplete(resume, id))) return "unsaved";
    return "incomplete";
};

type ExportRequirementKey = "date" | "lastName" | "firstName" | "career" | "project" | "selfPromotion";

export type ExportRequirement = { key: ExportRequirementKey; label: string; isFilled: boolean };

/**
 * エクスポートに必要な項目と、それぞれが入力済みか。職歴とプロジェクトと自己PRは、保存済みのものが1件以上あれば入力済みとする
 */
export const getExportRequirements = (resume: Resume): ExportRequirement[] => {
    const hasSaved = (entries: { id: string }[]) => entries.some(({ id }) => !isTempId(id));

    return [
        { key: "date", label: "日付", isFilled: isFilled(formatDateSafe(resume.date)) },
        { key: "lastName", label: "姓", isFilled: isFilled(resume.lastName) },
        { key: "firstName", label: "名", isFilled: isFilled(resume.firstName) },
        { key: "career", label: "職歴", isFilled: hasSaved(resume.careers) },
        { key: "project", label: "プロジェクト", isFilled: hasSaved(resume.projects) },
        { key: "selfPromotion", label: "自己PR", isFilled: hasSaved(resume.selfPromotions) },
    ];
};
