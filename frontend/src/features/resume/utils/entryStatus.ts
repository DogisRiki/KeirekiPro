import dayjs from "dayjs";

import type { ListSectionName, Resume, SaveFailure, SectionName } from "@/features/resume";
import {
    BASIC_INFO_ENTRY_ID,
    getResumeKey,
    isListSection,
    isTempId,
    OCCUPATION_ENTRY_ID,
    sections,
    SUMMARY_ENTRY_ID,
    WORKING_CONDITIONS_ENTRY_ID,
} from "@/features/resume";

type ListEntryLocation = { section: ListSectionName; entry: { id: string } };

export const formatDateSafe = (date: string | null | undefined): string => {
    if (!date) return "";
    const parsed = dayjs(date);
    return parsed.isValid() ? parsed.format("YYYY-MM-DD") : "";
};

export const findListEntry = (resume: Resume, entryId: string): ListEntryLocation | undefined => {
    for (const { key } of sections) {
        const listKey = getResumeKey(key);
        if (!isListSection(key) || !listKey) continue;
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

export const isEntryComplete = (resume: Resume, entryId: string): boolean => {
    if (entryId === BASIC_INFO_ENTRY_ID) {
        return [resume.resumeName, formatDateSafe(resume.date), resume.lastName, resume.firstName].every(isFilled);
    }

    if (entryId === SUMMARY_ENTRY_ID) return isFilled(resume.summary);
    // どちらも任意なので、空にした内容も保存する
    if (entryId === WORKING_CONDITIONS_ENTRY_ID || entryId === OCCUPATION_ENTRY_ID) return true;

    const location = findListEntry(resume, entryId);
    if (!location) return false;

    const values = location.entry as Record<string, unknown>;
    const needsEndDate = (location.section === "career" || location.section === "project") && !values.active;
    return (
        REQUIRED_FIELDS[location.section].every((field) => isFilled(values[field])) &&
        (!needsEndDate || isFilled(values.endDate))
    );
};

/** target は、対象の項目の名前(例: 自己PRほか1件) */
export type SaveStatus =
    | { kind: "saved" }
    // 自動保存を待っている間も含む
    | { kind: "saving" }
    | { kind: "incomplete"; target: string }
    | { kind: "failed"; target: string };

type SaveStatusSource = {
    resume: Resume | null;
    dirtyEntryIds: Set<string>;
    savingEntryId: string | null;
    saveFailures: { [entryId: string]: SaveFailure };
};

const findSectionKey = (resume: Resume, entryId: string): SectionName | undefined => {
    if (entryId === SUMMARY_ENTRY_ID) return "summary";
    if (entryId === WORKING_CONDITIONS_ENTRY_ID) return "workingConditions";
    return findListEntry(resume, entryId)?.section;
};

const describeEntries = (resume: Resume, [firstId, ...rest]: string[]): string => {
    const section = findSectionKey(resume, firstId);
    const name = sections.find(({ key }) => key === section)?.label ?? "基本情報";
    return rest.length > 0 ? `${name}ほか${rest.length}件` : name;
};

export const getSaveStatus = ({ resume, dirtyEntryIds, savingEntryId, saveFailures }: SaveStatusSource): SaveStatus => {
    if (savingEntryId !== null) return { kind: "saving" };

    const unsavedIds = [...dirtyEntryIds];
    if (!resume || unsavedIds.length === 0) return { kind: "saved" };

    const failedIds = unsavedIds.filter((id) => id in saveFailures);
    if (failedIds.length > 0) return { kind: "failed", target: describeEntries(resume, failedIds) };
    if (unsavedIds.some((id) => isEntryComplete(resume, id))) return { kind: "saving" };
    return { kind: "incomplete", target: describeEntries(resume, unsavedIds) };
};

type ExportRequirementKey = "date" | "lastName" | "firstName" | "summary" | "career" | "project" | "selfPromotion";

export type ExportRequirement = { key: ExportRequirementKey; label: string; isFilled: boolean };

export const getExportRequirements = (resume: Resume): ExportRequirement[] => {
    const hasSaved = (entries: { id: string }[]) => entries.some(({ id }) => !isTempId(id));

    return [
        { key: "date", label: "日付", isFilled: isFilled(formatDateSafe(resume.date)) },
        { key: "lastName", label: "姓", isFilled: isFilled(resume.lastName) },
        { key: "firstName", label: "名", isFilled: isFilled(resume.firstName) },
        { key: "summary", label: "職務要約", isFilled: isFilled(resume.summary) },
        { key: "career", label: "職歴", isFilled: hasSaved(resume.careers) },
        { key: "project", label: "プロジェクト", isFilled: hasSaved(resume.projects) },
        { key: "selfPromotion", label: "自己PR", isFilled: hasSaved(resume.selfPromotions) },
    ];
};
