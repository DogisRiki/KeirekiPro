import { vi } from "vitest";

import type * as Debounce from "@/hooks/useDebounce";

// 入力が止まるまで待つ処理のモック(待たずにすぐ動く)
const mockCancel = vi.fn();
const mockDebouncedFn = Object.assign(vi.fn(), { cancel: mockCancel });

vi.mock("@/hooks/useDebounce", async (importOriginal) => ({
    ...(await importOriginal<typeof Debounce>()),
    useDebouncedCallback: (callback: () => void) => {
        mockDebouncedFn.mockImplementation(callback);
        return mockDebouncedFn;
    },
}));

import { renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { BASIC_INFO_ENTRY_ID, TEMP_ID_PREFIX, useAutoSave, useResumeStore } from "@/features/resume/";

describe("useAutoSave", () => {
    const baseResume: Resume = {
        id: "resume-1",
        resumeName: "テスト職務経歴書",
        date: "2024-01-01",
        lastName: "山田",
        firstName: "太郎",
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-01T00:00:00.000Z",
        careers: [
            {
                id: "career-1",
                companyName: "株式会社テスト",
                startDate: "2020-04",
                endDate: null,
                active: true,
            },
        ],
        projects: [],
        certifications: [],
        portfolios: [],
        snsPlatforms: [],
        selfPromotions: [],
    };

    const createMockMutation = (isPending = false) => ({
        mutate: vi.fn(),
        isPending,
    });

    const buildOptions = (overrides?: Partial<Parameters<typeof useAutoSave>[0]>) => {
        const options = {
            enabled: true,
            resumeId: "resume-1",
            updateBasicMutation: createMockMutation(),
            createCareerMutation: createMockMutation(),
            updateCareerMutation: createMockMutation(),
            createProjectMutation: createMockMutation(),
            updateProjectMutation: createMockMutation(),
            createCertificationMutation: createMockMutation(),
            updateCertificationMutation: createMockMutation(),
            createPortfolioMutation: createMockMutation(),
            updatePortfolioMutation: createMockMutation(),
            createSnsPlatformMutation: createMockMutation(),
            updateSnsPlatformMutation: createMockMutation(),
            createSelfPromotionMutation: createMockMutation(),
            updateSelfPromotionMutation: createMockMutation(),
        } as const;

        return { ...options, ...overrides };
    };

    beforeEach(() => {
        useResumeStore.getState().clearResume();
        mockDebouncedFn.mockClear();
        mockCancel.mockClear();
    });

    it("enabledがtrueでisDirtyがtrueのとき、debouncedSaveが呼ばれ、basicInfoの場合はupdateBasicMutationが呼ばれること", async () => {
        useResumeStore.getState().setResume(baseResume);
        useResumeStore.getState().addDirtyEntryId(BASIC_INFO_ENTRY_ID); // activeSectionは初期値でbasicInfo

        const opts = buildOptions();

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(mockDebouncedFn).toHaveBeenCalled();
        });

        await waitFor(() => {
            expect(opts.updateBasicMutation.mutate).toHaveBeenCalledTimes(1);
        });

        expect(opts.updateBasicMutation.mutate).toHaveBeenCalledWith({
            resumeName: "テスト職務経歴書",
            date: "2024-01-01",
            lastName: "山田",
            firstName: "太郎",
        });

        expect(opts.createCareerMutation.mutate).not.toHaveBeenCalled();
        expect(opts.updateCareerMutation.mutate).not.toHaveBeenCalled();
    });

    it("enabledがfalseのとき、debouncedSave.cancelが呼ばれること", async () => {
        const opts = buildOptions({ enabled: false });

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(mockCancel).toHaveBeenCalledTimes(1);
        });
    });

    it("isDirtyがfalseのとき、debouncedSaveが呼ばれないこと", async () => {
        useResumeStore.getState().setResume(baseResume);
        useResumeStore.getState().clearDirtyEntryIds([...useResumeStore.getState().dirtyEntryIds]);

        const opts = buildOptions({ enabled: true });

        renderHook(() => useAutoSave(opts));

        // useEffectが走っても条件に合わないため呼ばれない
        await waitFor(() => {
            expect(mockDebouncedFn).not.toHaveBeenCalled();
        });
    });

    it("basicInfoを表示中でも、基本情報が未保存でなくほかのエントリーだけが未保存なら、基本情報を保存しないこと", async () => {
        useResumeStore.getState().setResume(baseResume);
        useResumeStore.getState().addDirtyEntryId("career-1");

        const opts = buildOptions();

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(mockDebouncedFn).toHaveBeenCalled();
        });

        expect(opts.updateBasicMutation.mutate).not.toHaveBeenCalled();
    });

    it("careerセクションでactiveEntryIdがdirtyの場合、既存IDならupdateCareerMutationが呼ばれること", async () => {
        useResumeStore.getState().setResume(baseResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId("career-1");
        useResumeStore.getState().addDirtyEntryId("career-1");

        const opts = buildOptions();

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(opts.updateCareerMutation.mutate).toHaveBeenCalledTimes(1);
        });

        expect(opts.updateCareerMutation.mutate).toHaveBeenCalledWith({
            careerId: "career-1",
            payload: {
                companyName: "株式会社テスト",
                startDate: "2020-04",
                endDate: null,
                isActive: true,
            },
        });

        expect(opts.createCareerMutation.mutate).not.toHaveBeenCalled();
    });

    it("careerセクションでactiveEntryIdがdirtyの場合、一時IDならcreateCareerMutationが呼ばれること", async () => {
        const tempCareerId = `${TEMP_ID_PREFIX}career-temp-1`;
        const resume: Resume = {
            ...baseResume,
            careers: [
                {
                    id: tempCareerId,
                    companyName: "株式会社新規",
                    startDate: "2024-01",
                    endDate: null,
                    active: true,
                },
            ],
        };

        useResumeStore.getState().setResume(resume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId(tempCareerId);
        useResumeStore.getState().addDirtyEntryId(tempCareerId);

        const opts = buildOptions();

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(opts.createCareerMutation.mutate).toHaveBeenCalledTimes(1);
        });

        expect(opts.createCareerMutation.mutate).toHaveBeenCalledWith({
            tempId: tempCareerId,
            payload: {
                companyName: "株式会社新規",
                startDate: "2024-01",
                endDate: null,
                isActive: true,
            },
        });

        expect(opts.updateCareerMutation.mutate).not.toHaveBeenCalled();
    });

    it("snsPlatformセクションでactiveEntryIdがdirtyの場合、一時IDならcreateSnsPlatformMutationが呼ばれること", async () => {
        const tempSnsPlatformId = `${TEMP_ID_PREFIX}sns-temp-1`;
        const resume: Resume = {
            ...baseResume,
            snsPlatforms: [
                {
                    id: tempSnsPlatformId,
                    name: "GitHub",
                    link: "https://github.com/example",
                },
            ],
        };

        useResumeStore.getState().setResume(resume);
        useResumeStore.getState().setActiveSection("snsPlatform");
        useResumeStore.getState().setActiveEntryId(tempSnsPlatformId);
        useResumeStore.getState().addDirtyEntryId(tempSnsPlatformId);

        const opts = buildOptions();

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(opts.createSnsPlatformMutation.mutate).toHaveBeenCalledTimes(1);
        });

        expect(opts.createSnsPlatformMutation.mutate).toHaveBeenCalledWith({
            tempId: tempSnsPlatformId,
            payload: {
                name: "GitHub",
                link: "https://github.com/example",
            },
        });

        expect(opts.updateSnsPlatformMutation.mutate).not.toHaveBeenCalled();
        expect(opts.createSelfPromotionMutation.mutate).not.toHaveBeenCalled();
    });

    it("listセクションでactiveEntryIdが未設定、またはdirtyでない場合は保存ミューテーションが呼ばれないこと", async () => {
        useResumeStore.getState().setResume(baseResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId("career-1");
        // 表示中のエントリーはdirtyEntryIdsに入れず、ほかのエントリーだけを未保存にする
        useResumeStore.getState().addDirtyEntryId("career-other");

        const opts = buildOptions();

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(mockDebouncedFn).toHaveBeenCalled();
        });

        expect(opts.createCareerMutation.mutate).not.toHaveBeenCalled();
        expect(opts.updateCareerMutation.mutate).not.toHaveBeenCalled();
    });

    it("いずれかのミューテーションがisPendingの場合は保存処理がスキップされること", async () => {
        useResumeStore.getState().setResume(baseResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId("career-1");
        useResumeStore.getState().addDirtyEntryId("career-1");

        const opts = buildOptions({
            updateCareerMutation: createMockMutation(true), // pending
        });

        renderHook(() => useAutoSave(opts));

        await waitFor(() => {
            expect(mockDebouncedFn).toHaveBeenCalled();
        });

        expect(opts.updateCareerMutation.mutate).not.toHaveBeenCalled();
        expect(opts.createCareerMutation.mutate).not.toHaveBeenCalled();
    });
});
