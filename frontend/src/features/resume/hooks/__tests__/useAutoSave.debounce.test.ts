import { vi } from "vitest";

import type { Resume } from "@/features/resume";
import { useAutoSave, useResumeStore } from "@/features/resume";
import { resetStoresAndMocks } from "@/test";
import { act, renderHook } from "@testing-library/react";

/**
 * 自動の保存が入力の止まるのを待つ時間を、偽の時計で確かめる。
 * useAutoSave.test.ts は待つ処理を差し替えているので、待つ処理を差し替えずに、このファイルで確かめる。
 */
describe("useAutoSave の待つ時間", () => {
    const baseResume: Resume = {
        id: "resume-1",
        resumeName: "テスト職務経歴書",
        date: "2024-01-01",
        lastName: "山田",
        firstName: "太郎",
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-01T00:00:00.000Z",
        careers: [],
        projects: [],
        certifications: [],
        portfolios: [],
        snsPlatforms: [],
        selfPromotions: [],
    };

    const createMockMutation = () => ({ mutate: vi.fn(), isPending: false });

    const buildOptions = () => ({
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
    });

    /** 基本情報の名前を書き換える(入力した形にする) */
    const typeResumeName = (resumeName: string) => {
        act(() => {
            useResumeStore.getState().updateResume({ resumeName });
        });
    };

    const advance = (ms: number) => {
        act(() => {
            vi.advanceTimersByTime(ms);
        });
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.useFakeTimers();
        useResumeStore.getState().setResume(baseResume);
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    it("入力が5000ミリ秒止まってから保存する", () => {
        const opts = buildOptions();
        renderHook(() => useAutoSave(opts));

        typeResumeName("書き換えた名前");

        advance(4999);
        expect(opts.updateBasicMutation.mutate).not.toHaveBeenCalled();

        advance(1);
        expect(opts.updateBasicMutation.mutate).toHaveBeenCalledOnce();
        expect(opts.updateBasicMutation.mutate).toHaveBeenCalledWith({
            resumeName: "書き換えた名前",
            date: "2024-01-01",
            lastName: "山田",
            firstName: "太郎",
        });

        // 次の入力が無ければ、もう保存しない
        advance(20000);
        expect(opts.updateBasicMutation.mutate).toHaveBeenCalledOnce();
    });

    it("待つ間の入力で待ち直す", () => {
        const opts = buildOptions();
        renderHook(() => useAutoSave(opts));

        typeResumeName("1回目");
        advance(3000);
        typeResumeName("2回目");
        advance(3000);
        typeResumeName("3回目");

        // 最初の入力から5000ミリ秒を過ぎても、最後の入力から5000ミリ秒経つまで保存しない
        advance(4999);
        expect(opts.updateBasicMutation.mutate).not.toHaveBeenCalled();

        advance(1);
        expect(opts.updateBasicMutation.mutate).toHaveBeenCalledOnce();
        expect(opts.updateBasicMutation.mutate).toHaveBeenCalledWith(expect.objectContaining({ resumeName: "3回目" }));
    });

    it("画面が消えると保存しない", () => {
        const opts = buildOptions();
        const { unmount } = renderHook(() => useAutoSave(opts));

        typeResumeName("書き換えた名前");
        advance(4000);
        unmount();

        advance(20000);
        expect(opts.updateBasicMutation.mutate).not.toHaveBeenCalled();
    });
});
