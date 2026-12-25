import type { Resume, SectionName } from "@/features/resume";
import { createStore } from "@/lib/store";
import { onUserSessionEnd } from "@/stores";

type ResumeArrayKeys = "careers" | "projects" | "certifications" | "portfolios" | "snsPlatforms" | "selfPromotions";

type ListSectionName = Exclude<SectionName, "basicInfo">;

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

const withDirtyEntryIds = (dirtyEntryIds: Set<string>) => ({ dirtyEntryIds, isDirty: dirtyEntryIds.size > 0 });

interface ResumeStoreState {
    activeSection: SectionName;

    activeEntryIdsBySection: ActiveEntryIdsBySection;

    // 現在のセクションのアクティブエントリーID（派生値として取得）
    activeEntryId: string | null;

    resume: Resume | null;

    // 未保存の変更があるかどうか(dirtyEntryIdsが空でないとき真)
    isDirty: boolean;

    // 編集されたエントリーIDのSet(基本情報はBASIC_INFO_ENTRY_ID)
    dirtyEntryIds: Set<string>;

    errorsByEntryId: ErrorsByEntryId;

    // 職歴のIDごとの、最後にサーバーに保存した会社名(編集していない職歴の会社名は入っていないことがある)
    savedCompanyNames: Record<string, string>;

    setActiveSection: (section: SectionName) => void;
    setActiveEntryId: (entryId: string | null) => void;
    setResume: (resume: Resume) => void;
    initializeResume: (resume: Resume) => void;
    syncResumeFromServer: (resume: Resume) => void;
    updateResume: (patch: Partial<Resume>) => void;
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
}

const getActiveEntryId = (
    activeSection: SectionName,
    activeEntryIdsBySection: ActiveEntryIdsBySection,
): string | null => {
    if (activeSection === "basicInfo") {
        return null;
    }
    return activeEntryIdsBySection[activeSection];
};

export const useResumeStore = createStore<ResumeStoreState>((set, get) => ({
    activeSection: "basicInfo",
    activeEntryIdsBySection: { ...initialActiveEntryIdsBySection },
    activeEntryId: null,
    resume: null,
    isDirty: false,
    dirtyEntryIds: new Set(),
    errorsByEntryId: {},
    savedCompanyNames: {},

    setActiveSection: (section) =>
        set((state) => ({
            activeSection: section,
            activeEntryId: getActiveEntryId(section, state.activeEntryIdsBySection),
        })),

    setActiveEntryId: (entryId) =>
        set((state) => {
            const { activeSection } = state;
            if (activeSection === "basicInfo") {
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
            savedCompanyNames: {},
        }),

    // サーバーの最新データで同期（現在のセクションは維持）
    syncResumeFromServer: (resume) =>
        set((state) => {
            const nextActiveEntryIdsBySection: ActiveEntryIdsBySection = {
                ...state.activeEntryIdsBySection,
            };

            const sectionKeys: Record<ListSectionName, ResumeArrayKeys> = {
                career: "careers",
                project: "projects",
                certification: "certifications",
                portfolio: "portfolios",
                snsPlatform: "snsPlatforms",
                selfPromotion: "selfPromotions",
            };

            (Object.keys(sectionKeys) as ListSectionName[]).forEach((section) => {
                const currentEntryId = nextActiveEntryIdsBySection[section];
                if (!currentEntryId) return;

                const resumeKey = sectionKeys[section];
                const exists = resume[resumeKey].some((entry) => entry.id === currentEntryId);
                if (!exists) {
                    nextActiveEntryIdsBySection[section] = null;
                }
            });

            return {
                resume,
                isDirty: false,
                activeEntryIdsBySection: nextActiveEntryIdsBySection,
                activeEntryId: getActiveEntryId(state.activeSection, nextActiveEntryIdsBySection),
                dirtyEntryIds: new Set<string>(),
                errorsByEntryId: {},
            };
        }),

    // 基本情報の部分更新（基本情報を未保存にする）
    updateResume: (patch) =>
        set((state) => ({
            resume: state.resume ? { ...state.resume, ...patch } : null,
            ...withDirtyEntryIds(new Set(state.dirtyEntryIds).add(BASIC_INFO_ENTRY_ID)),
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
            };
        }),

    // ストアからのみ削除
    removeEntry: (section, entryId) =>
        set((state) => {
            if (!state.resume) return { resume: null };
            const sectionData = state.resume[section];
            const newDirtyEntryIds = new Set(state.dirtyEntryIds);
            newDirtyEntryIds.delete(entryId);

            const newErrorsByEntryId = { ...state.errorsByEntryId };
            delete newErrorsByEntryId[entryId];

            return {
                resume: {
                    ...state.resume,
                    [section]: sectionData.filter((entry) => entry.id !== entryId),
                },
                ...withDirtyEntryIds(newDirtyEntryIds),
                errorsByEntryId: newErrorsByEntryId,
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

    clearEntryErrors: (entryId) =>
        set((state) => {
            const newErrorsByEntryId = { ...state.errorsByEntryId };
            delete newErrorsByEntryId[entryId];
            return { errorsByEntryId: newErrorsByEntryId };
        }),

    clearAllEntryErrors: () =>
        set({
            errorsByEntryId: {},
        }),

    getEntryErrors: (entryId) => {
        return get().errorsByEntryId[entryId] ?? {};
    },
}));

onUserSessionEnd(() => {
    useResumeStore.getState().clearResume();
});
