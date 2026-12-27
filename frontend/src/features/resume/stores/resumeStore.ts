import type { ListSectionName, Occupation, Resume, SectionName, WorkingConditions } from "@/features/resume";
import { isListSection, isTempId } from "@/features/resume";
import { createStore } from "@/lib/store";
import { onUserSessionEnd } from "@/stores";

type ResumeArrayKeys = "careers" | "projects" | "certifications" | "portfolios" | "snsPlatforms" | "selfPromotions";

type ActiveEntryIdsBySection = Record<ListSectionName, string | null>;

const initialActiveEntryIdsBySection: ActiveEntryIdsBySection = {
    career: null,
    project: null,
    certification: null,
    portfolio: null,
    snsPlatform: null,
    selfPromotion: null,
};

type FieldErrors = {
    [field: string]: string[];
};

type ErrorsByEntryId = {
    [entryId: string]: FieldErrors;
};

/**
 * 基本情報セクション用の特別なエントリーID
 */
export const BASIC_INFO_ENTRY_ID = "__basicInfo__";

export const SUMMARY_ENTRY_ID = "__summary__";

export const WORKING_CONDITIONS_ENTRY_ID = "__workingConditions__";

/** 基本情報は姓名がそろうまで保存できないので、職種は別に保存する */
export const OCCUPATION_ENTRY_ID = "__occupation__";

const SINGLE_ENTRY_IDS = [BASIC_INFO_ENTRY_ID, SUMMARY_ENTRY_ID, WORKING_CONDITIONS_ENTRY_ID, OCCUPATION_ENTRY_ID];

export const isSingleEntryId = (entryId: string): boolean => SINGLE_ENTRY_IDS.includes(entryId);

/**
 * 保存に失敗した理由。connection は通信かサーバーの失敗で、次の自動保存で送り直す。
 * rejected は入力内容を受け付けなかった失敗で、利用者が編集するか「再試行」を押すまで送り直さない
 */
export type SaveFailure = "connection" | "rejected";

type SaveFailures = { [entryId: string]: SaveFailure };

const withoutKey = <T extends object>(record: T, key: string): T => {
    const next = { ...record };
    delete next[key as keyof T];
    return next;
};

const withDirtyEntryIds = (dirtyEntryIds: Set<string>) => ({ dirtyEntryIds, isDirty: dirtyEntryIds.size > 0 });

interface ResumeStoreState {
    activeSection: SectionName;

    activeEntryIdsBySection: ActiveEntryIdsBySection;

    // 現在のセクションのアクティブエントリーID（派生値として取得）
    activeEntryId: string | null;

    resume: Resume | null;

    // 未保存の変更があるかどうか(dirtyEntryIdsが空でないとき真)
    isDirty: boolean;

    // 基本情報はBASIC_INFO_ENTRY_ID、職務要約はSUMMARY_ENTRY_ID、稼働条件はWORKING_CONDITIONS_ENTRY_ID、職種はOCCUPATION_ENTRY_ID
    dirtyEntryIds: Set<string>;

    errorsByEntryId: ErrorsByEntryId;

    // 最後の保存に失敗し、そのあと編集していないエントリー
    saveFailures: SaveFailures;

    savingEntryId: string | null;
    // 職歴のIDごとの、最後にサーバーに保存した会社名(編集していない職歴の会社名は入っていないことがある)
    savedCompanyNames: Record<string, string>;

    setActiveSection: (section: SectionName) => void;
    setActiveEntryId: (entryId: string | null) => void;
    /** 作成したエントリーの一時的なIDを、サーバーのIDに置き換える。選択中のエントリーは変えない */
    replaceActiveEntryId: (tempId: string, entryId: string) => void;
    setResume: (resume: Resume) => void;
    initializeResume: (resume: Resume) => void;
    syncResumeFromServer: (resume: Resume) => void;
    updateResume: (patch: Partial<Resume>) => void;
    updateSummary: (summary: string) => void;
    updateWorkingConditions: (patch: Partial<WorkingConditions>) => void;
    updateOccupation: (occupation: Occupation | null) => void;
    updateResumeFromServer: (patch: Partial<Resume>) => void;
    updateSection: (section: ResumeArrayKeys, data: Resume[ResumeArrayKeys]) => void;
    updateEntry: (
        section: ResumeArrayKeys,
        entryId: string,
        updatedData: Partial<Resume[ResumeArrayKeys][number]>,
    ) => void;
    removeEntry: (section: ResumeArrayKeys, entryId: string) => void;
    clearResume: () => void;
    setSavedCompanyName: (careerId: string, companyName: string) => void;
    addDirtyEntryId: (entryId: string) => void;
    removeDirtyEntryId: (entryId: string) => void;
    clearDirtyEntryIds: (entryIds: string[]) => void;
    setEntryErrors: (entryId: string, errors: FieldErrors) => void;
    clearEntryErrors: (entryId: string) => void;
    clearAllEntryErrors: () => void;
    getEntryErrors: (entryId: string) => FieldErrors;
    startSaving: (entryId: string) => void;
    finishSaving: () => void;
    setSaveFailure: (entryId: string, failure: SaveFailure) => void;
    clearSaveFailures: () => void;
}

const getActiveEntryId = (
    activeSection: SectionName,
    activeEntryIdsBySection: ActiveEntryIdsBySection,
): string | null => {
    return isListSection(activeSection) ? activeEntryIdsBySection[activeSection] : null;
};

const RESUME_KEYS = {
    career: "careers",
    project: "projects",
    certification: "certifications",
    portfolio: "portfolios",
    snsPlatform: "snsPlatforms",
    selfPromotion: "selfPromotions",
} as const satisfies Record<ListSectionName, ResumeArrayKeys>;

const pickKeys = <T>(record: Record<string, T>, isPicked: (key: string) => boolean): Record<string, T> =>
    Object.fromEntries(Object.entries(record).filter(([key]) => isPicked(key)));

/** サーバーに無い既存のエントリーは、未保存でも残さない */
const mergeUnsavedEntries = (server: Resume, local: Resume | null, dirtyEntryIds: Set<string>): Resume => {
    if (!local) return server;

    const mergeList = <T extends { id: string }>(serverList: T[], localList: T[]): T[] => {
        const unsaved = new Map(localList.filter(({ id }) => dirtyEntryIds.has(id)).map((entry) => [entry.id, entry]));
        return [
            ...[...unsaved.values()].filter(({ id }) => isTempId(id)),
            ...serverList.map((entry) => unsaved.get(entry.id) ?? entry),
        ];
    };

    const { resumeName, date, lastName, firstName, summary, workingConditions, occupation } = local;
    return {
        ...server,
        ...(dirtyEntryIds.has(BASIC_INFO_ENTRY_ID) && { resumeName, date, lastName, firstName }),
        ...(dirtyEntryIds.has(SUMMARY_ENTRY_ID) && { summary }),
        ...(dirtyEntryIds.has(WORKING_CONDITIONS_ENTRY_ID) && { workingConditions }),
        ...(dirtyEntryIds.has(OCCUPATION_ENTRY_ID) && { occupation }),
        careers: mergeList(server.careers, local.careers),
        projects: mergeList(server.projects, local.projects),
        certifications: mergeList(server.certifications, local.certifications),
        portfolios: mergeList(server.portfolios, local.portfolios),
        snsPlatforms: mergeList(server.snsPlatforms, local.snsPlatforms),
        selfPromotions: mergeList(server.selfPromotions, local.selfPromotions),
    };
};

export const useResumeStore = createStore<ResumeStoreState>((set, get) => ({
    activeSection: "basicInfo",
    activeEntryIdsBySection: { ...initialActiveEntryIdsBySection },
    activeEntryId: null,
    resume: null,
    isDirty: false,
    dirtyEntryIds: new Set(),
    errorsByEntryId: {},
    saveFailures: {},
    savingEntryId: null,
    savedCompanyNames: {},

    setActiveSection: (section) =>
        set((state) => ({
            activeSection: section,
            activeEntryId: getActiveEntryId(section, state.activeEntryIdsBySection),
        })),

    setActiveEntryId: (entryId) =>
        set((state) => {
            const { activeSection } = state;
            if (!isListSection(activeSection)) {
                return { activeEntryId: null };
            }
            return {
                activeEntryIdsBySection: {
                    ...state.activeEntryIdsBySection,
                    [activeSection]: entryId,
                },
                activeEntryId: entryId,
            };
        }),

    replaceActiveEntryId: (tempId, entryId) =>
        set((state) => {
            const activeEntryIdsBySection = { ...state.activeEntryIdsBySection };
            (Object.keys(activeEntryIdsBySection) as ListSectionName[]).forEach((section) => {
                if (activeEntryIdsBySection[section] === tempId) activeEntryIdsBySection[section] = entryId;
            });
            return {
                activeEntryIdsBySection,
                activeEntryId: getActiveEntryId(state.activeSection, activeEntryIdsBySection),
            };
        }),

    setResume: (resume) => set({ resume, isDirty: false }),

    // 画面初期表示時に使用
    initializeResume: (resume) =>
        set({
            resume,
            isDirty: false,
            activeSection: "basicInfo",
            activeEntryIdsBySection: { ...initialActiveEntryIdsBySection },
            activeEntryId: null,
            dirtyEntryIds: new Set(),
            errorsByEntryId: {},
            saveFailures: {},
            savedCompanyNames: {},
        }),

    syncResumeFromServer: (resume) =>
        set((state) => {
            const merged = mergeUnsavedEntries(resume, state.resume, state.dirtyEntryIds);
            const mergedIds = new Set(Object.values(RESUME_KEYS).flatMap((key) => merged[key].map(({ id }) => id)));
            const isKept = (id: string) => state.dirtyEntryIds.has(id) && (isSingleEntryId(id) || mergedIds.has(id));

            const activeEntryIdsBySection = { ...state.activeEntryIdsBySection };
            (Object.keys(activeEntryIdsBySection) as ListSectionName[]).forEach((section) => {
                const entryId = activeEntryIdsBySection[section];
                if (entryId && !mergedIds.has(entryId)) activeEntryIdsBySection[section] = null;
            });

            return {
                resume: merged,
                activeEntryIdsBySection,
                activeEntryId: getActiveEntryId(state.activeSection, activeEntryIdsBySection),
                ...withDirtyEntryIds(new Set([...state.dirtyEntryIds].filter(isKept))),
                errorsByEntryId: pickKeys(state.errorsByEntryId, isKept),
                saveFailures: pickKeys(state.saveFailures, isKept),
            };
        }),

    // 基本情報の部分更新（基本情報を未保存にする）
    updateResume: (patch) =>
        set((state) => ({
            resume: state.resume ? { ...state.resume, ...patch } : null,
            ...withDirtyEntryIds(new Set(state.dirtyEntryIds).add(BASIC_INFO_ENTRY_ID)),
            saveFailures: withoutKey(state.saveFailures, BASIC_INFO_ENTRY_ID),
        })),

    updateSummary: (summary) =>
        set((state) => ({
            resume: state.resume ? { ...state.resume, summary } : null,
            ...withDirtyEntryIds(new Set(state.dirtyEntryIds).add(SUMMARY_ENTRY_ID)),
            saveFailures: withoutKey(state.saveFailures, SUMMARY_ENTRY_ID),
        })),

    updateWorkingConditions: (patch) =>
        set((state) => ({
            resume: state.resume
                ? { ...state.resume, workingConditions: { ...state.resume.workingConditions, ...patch } }
                : null,
            ...withDirtyEntryIds(new Set(state.dirtyEntryIds).add(WORKING_CONDITIONS_ENTRY_ID)),
            saveFailures: withoutKey(state.saveFailures, WORKING_CONDITIONS_ENTRY_ID),
        })),

    updateOccupation: (occupation) =>
        set((state) => ({
            resume: state.resume ? { ...state.resume, occupation } : null,
            ...withDirtyEntryIds(new Set(state.dirtyEntryIds).add(OCCUPATION_ENTRY_ID)),
            saveFailures: withoutKey(state.saveFailures, OCCUPATION_ENTRY_ID),
        })),

    // サーバーからのレスポンスで職務経歴書を部分更新（isDirtyは変更しない）
    updateResumeFromServer: (patch) =>
        set((state) => ({
            resume: state.resume ? { ...state.resume, ...patch } : null,
        })),

    updateSection: (section, data) =>
        set((state) => {
            const currentIds = new Set(state.resume?.[section]?.map((item) => item.id) ?? []);
            const newIds = data.map((item) => item.id).filter((id) => !currentIds.has(id));
            const newDirtyEntryIds = new Set(state.dirtyEntryIds);
            newIds.forEach((id) => newDirtyEntryIds.add(id));

            return {
                resume: state.resume
                    ? {
                          ...state.resume,
                          [section]: data,
                      }
                    : null,
                ...withDirtyEntryIds(newDirtyEntryIds),
            };
        }),

    updateEntry: (section, entryId, updatedData) =>
        set((state) => {
            if (!state.resume) return { resume: null };
            const sectionData = state.resume[section];
            const newDirtyEntryIds = new Set(state.dirtyEntryIds);
            newDirtyEntryIds.add(entryId);

            // 未保存の変更が無い職歴の会社名は、サーバーに保存した会社名と同じである
            const savedCareer =
                section === "careers" && !state.dirtyEntryIds.has(entryId)
                    ? state.resume.careers.find((career) => career.id === entryId)
                    : undefined;

            return {
                ...(savedCareer && {
                    savedCompanyNames: { ...state.savedCompanyNames, [entryId]: savedCareer.companyName },
                }),
                resume: {
                    ...state.resume,
                    [section]: sectionData.map((entry) =>
                        entry.id === entryId ? { ...entry, ...updatedData } : entry,
                    ),
                },
                ...withDirtyEntryIds(newDirtyEntryIds),
                saveFailures: withoutKey(state.saveFailures, entryId),
            };
        }),

    // ストアからのみ削除
    removeEntry: (section, entryId) =>
        set((state) => {
            if (!state.resume) return { resume: null };
            const sectionData = state.resume[section];
            const newDirtyEntryIds = new Set(state.dirtyEntryIds);
            newDirtyEntryIds.delete(entryId);

            return {
                resume: {
                    ...state.resume,
                    [section]: sectionData.filter((entry) => entry.id !== entryId),
                },
                ...withDirtyEntryIds(newDirtyEntryIds),
                errorsByEntryId: withoutKey(state.errorsByEntryId, entryId),
                saveFailures: withoutKey(state.saveFailures, entryId),
            };
        }),

    clearResume: () =>
        set({
            resume: null,
            activeSection: "basicInfo",
            activeEntryIdsBySection: { ...initialActiveEntryIdsBySection },
            activeEntryId: null,
            isDirty: false,
            dirtyEntryIds: new Set(),
            errorsByEntryId: {},
            saveFailures: {},
            savingEntryId: null,
            savedCompanyNames: {},
        }),

    setSavedCompanyName: (careerId, companyName) =>
        set((state) => ({ savedCompanyNames: { ...state.savedCompanyNames, [careerId]: companyName } })),

    addDirtyEntryId: (entryId) =>
        set((state) => {
            const newDirtyEntryIds = new Set(state.dirtyEntryIds);
            newDirtyEntryIds.add(entryId);
            return withDirtyEntryIds(newDirtyEntryIds);
        }),

    removeDirtyEntryId: (entryId) =>
        set((state) => {
            const newDirtyEntryIds = new Set(state.dirtyEntryIds);
            newDirtyEntryIds.delete(entryId);
            return withDirtyEntryIds(newDirtyEntryIds);
        }),

    clearDirtyEntryIds: (entryIds) =>
        set((state) => {
            const newDirtyEntryIds = new Set(state.dirtyEntryIds);
            entryIds.forEach((id) => newDirtyEntryIds.delete(id));
            return withDirtyEntryIds(newDirtyEntryIds);
        }),

    setEntryErrors: (entryId, errors) =>
        set((state) => ({
            errorsByEntryId: {
                ...state.errorsByEntryId,
                [entryId]: errors,
            },
        })),

    clearEntryErrors: (entryId) => set((state) => ({ errorsByEntryId: withoutKey(state.errorsByEntryId, entryId) })),

    clearAllEntryErrors: () =>
        set({
            errorsByEntryId: {},
        }),

    getEntryErrors: (entryId) => {
        return get().errorsByEntryId[entryId] ?? {};
    },

    startSaving: (entryId) =>
        set((state) => ({ savingEntryId: entryId, saveFailures: withoutKey(state.saveFailures, entryId) })),

    finishSaving: () => set({ savingEntryId: null }),

    setSaveFailure: (entryId, failure) =>
        set((state) => ({ saveFailures: { ...state.saveFailures, [entryId]: failure } })),

    clearSaveFailures: () => set({ saveFailures: {} }),
}));

onUserSessionEnd(() => {
    useResumeStore.getState().clearResume();
});
