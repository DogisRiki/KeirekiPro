import { vi } from "vitest";

vi.mock("@/lib", () => ({
    protectedApiClient: { post: vi.fn(), put: vi.fn(), delete: vi.fn() },
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { buildPayloadForEntry, TEMP_ID_PREFIX, useCreatePortfolio, useResumeStore } from "@/features/resume";
import { protectedApiClient } from "@/lib";
import { useNotificationStore } from "@/stores";
import { createQueryWrapper, resetStoresAndMocks } from "@/test";
import type { ErrorResponse } from "@/types";

describe("useCreatePortfolio", () => {
    const wrapper = createQueryWrapper();

    const tempId = `${TEMP_ID_PREFIX}portfolio-temp-1`;
    const localOnlyTempId = `${TEMP_ID_PREFIX}portfolio-temp-2`;

    const localResume: Resume = {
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
        portfolios: [
            {
                id: tempId,
                name: "一時ポートフォリオ",
                overview: "一時概要",
                techStack: "Next.js",
                link: "https://example.com/temp",
            },
            {
                id: "portfolio-1",
                name: "ローカル（dirty）ポートフォリオ名",
                overview: "ローカル概要",
                techStack: "React",
                link: "https://example.com/local",
            },
            {
                id: localOnlyTempId,
                name: "ローカルのみ（temp）ポートフォリオ",
                overview: "ローカルのみ概要",
                techStack: "Vue",
                link: "https://example.com/local-only",
            },
        ],
        snsPlatforms: [],
        selfPromotions: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        useResumeStore.getState().clearResume();
        vi.mocked(protectedApiClient.post).mockReset();
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        vi.spyOn(useResumeStore.getState(), "updateResumeFromServer");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setActiveEntryId");
        vi.spyOn(useResumeStore.getState(), "setEntryErrors");
        vi.spyOn(useResumeStore.getState(), "clearEntryErrors");
    });

    it("成功時はエントリエラーをクリアし、portfoliosをマージしてストア更新・activeEntryId更新・dirty解除・通知が実行されること", async () => {
        // store準備
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("portfolio");
        useResumeStore.getState().setActiveEntryId(tempId);
        useResumeStore.getState().addDirtyEntryId(tempId);
        useResumeStore.getState().addDirtyEntryId("portfolio-1"); // serverから返るIDをdirtyとして上書き対象にする

        const serverResume: Resume = {
            ...localResume,
            updatedAt: "2024-02-01T00:00:00.000Z",
            portfolios: [
                {
                    id: "portfolio-1",
                    name: "サーバーポートフォリオ名（上書きされる想定）",
                    overview: "サーバー概要",
                    techStack: "React",
                    link: "https://example.com/server",
                },
                {
                    id: "portfolio-2",
                    name: "新規作成されたポートフォリオ",
                    overview: "新規概要",
                    techStack: "Next.js",
                    link: "https://example.com/new",
                },
            ],
        };

        const mockResponse = { status: 201, data: serverResume };
        vi.mocked(protectedApiClient.post).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useCreatePortfolio("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                tempId,
                payload: {
                    name: "一時ポートフォリオ",
                    overview: "一時概要",
                    techStack: "Next.js",
                    link: "https://example.com/temp",
                },
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // portfoliosのマージ結果：
        // - 保存対象のtempIdは除外
        // - ローカルのみのエントリー（localOnlyTempId）を先頭へ
        // - server portfoliosをベースに、dirtyなportfolio-1はローカルデータで上書き
        const expectedPortfolios = [
            localResume.portfolios.find((p) => p.id === localOnlyTempId)!,
            localResume.portfolios.find((p) => p.id === "portfolio-1")!, // dirtyなのでローカルが優先
            serverResume.portfolios.find((p) => p.id === "portfolio-2")!,
        ];

        // clearEntryErrorsはonMutateとonSuccessで計2回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, tempId);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, tempId);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            portfolios: expectedPortfolios,
            updatedAt: serverResume.updatedAt,
        });
        expect(useResumeStore.getState().setActiveEntryId).toHaveBeenCalledWith("portfolio-2");
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(tempId);
        expect(useResumeStore.getState().dirtyEntryIds.has(tempId)).toBe(false);
        expect(useResumeStore.getState().isDirty).toBe(true); // ほかのエントリーが未保存のまま残る
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "ポートフォリオを作成しました。",
            "success",
        );
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("portfolio");
        useResumeStore.getState().setActiveEntryId(tempId);

        const mockErrorResponse: ErrorResponse = {
            message: "入力内容に誤りがあります",
            errors: {
                name: ["入力してください。"],
            },
        };
        const mockError = {
            response: {
                data: mockErrorResponse,
            },
        };

        vi.mocked(protectedApiClient.post).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useCreatePortfolio("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                tempId,
                payload: {
                    name: "",
                    overview: "一時概要",
                    techStack: "Next.js",
                    link: "https://example.com/temp",
                },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        // clearEntryErrorsはonMutateで1回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(1);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledWith(tempId);

        expect(useResumeStore.getState().setEntryErrors).toHaveBeenCalledWith(tempId, mockErrorResponse.errors);

        expect(useResumeStore.getState().updateResumeFromServer).not.toHaveBeenCalled();
        expect(useResumeStore.getState().removeDirtyEntryId).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });
    it("保存中に打った文字は、保存が終わったあとも作成されたエントリーの欄に残り、未保存の変更として扱われること", async () => {
        const entry = localResume.portfolios.find((e) => e.id === tempId)!;
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("portfolio");
        useResumeStore.getState().setActiveEntryId(tempId);
        useResumeStore.getState().addDirtyEntryId(tempId);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedApiClient.post).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useCreatePortfolio("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ tempId, payload: buildPayloadForEntry("portfolio", entry) });
        });
        await waitFor(() => expect(protectedApiClient.post).toHaveBeenCalled());

        // 保存が終わる前に文字を打つ
        act(() => {
            useResumeStore.getState().updateEntry("portfolios", tempId, { name: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({
                status: 201,
                data: {
                    ...localResume,
                    updatedAt: "2024-02-10T00:00:00.000Z",
                    portfolios: [{ ...entry, id: "portfolio-new" }],
                },
            });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, activeEntryId, isDirty } = useResumeStore.getState();
        expect(resume?.portfolios.find((e) => e.id === "portfolio-new")?.name).toBe("保存中に打った文字");
        expect(resume?.portfolios.some((e) => e.id === tempId)).toBe(false);
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(activeEntryId).toBe("portfolio-new");
        expect(dirtyEntryIds.has("portfolio-new")).toBe(true);
        expect(dirtyEntryIds.has(tempId)).toBe(false);
        expect(isDirty).toBe(true);
    });
});
