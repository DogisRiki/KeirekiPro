import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { buildPayloadForEntry, TEMP_ID_PREFIX, useResumeStore, useUpdatePortfolio } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useUpdatePortfolio", () => {
    const wrapper = createQueryWrapper();

    const localOnlyTempId = `${TEMP_ID_PREFIX}portfolio-temp-99`;

    const localResume: Resume = {
        id: "resume-1",
        resumeName: "テスト職務経歴書",
        occupation: null,
        date: "2024-01-01",
        lastName: "山田",
        firstName: "太郎",
        summary: "要約",
        workingConditions: { availableDays: "", availableFrom: "", workStyle: "", nearestStation: "", desiredRate: "" },
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-01T00:00:00.000Z",
        careers: [],
        projects: [],
        certifications: [],
        portfolios: [
            {
                id: "portfolio-1",
                name: "ローカル（更新対象・dirty）",
                overview: "ローカル概要1",
                techStack: "React",
                link: "https://example.com/p1",
            },
            {
                id: "portfolio-3",
                name: "ローカル（別dirty）",
                overview: "ローカル概要3",
                techStack: "Vue",
                link: "https://example.com/p3",
            },
            {
                id: localOnlyTempId,
                name: "ローカルのみ（temp）",
                overview: "ローカルのみ概要",
                techStack: "Svelte",
                link: "https://example.com/temp",
            },
        ],
        snsPlatforms: [],
        selfPromotions: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        useResumeStore.getState().clearResume();
        vi.mocked(protectedFetch).mockReset();
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        vi.spyOn(useResumeStore.getState(), "updateResumeFromServer");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setEntryErrors");
        vi.spyOn(useResumeStore.getState(), "clearEntryErrors");
    });

    it("成功時はエントリエラーをクリアし、portfoliosをマージしてストア更新・dirty解除が実行され、通知は表示しないこと", async () => {
        const portfolioId = "portfolio-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(portfolioId);
        useResumeStore.getState().addDirtyEntryId("portfolio-3");
        useResumeStore.getState().addDirtyEntryId(localOnlyTempId);

        const serverResume: Resume = {
            ...localResume,
            updatedAt: "2024-02-10T00:00:00.000Z",
            portfolios: [
                {
                    id: "portfolio-1",
                    name: "サーバー（更新後）",
                    overview: "サーバー概要1",
                    techStack: "React",
                    link: "https://example.com/server1",
                },
                {
                    id: "portfolio-2",
                    name: "サーバー（別エントリー）",
                    overview: "サーバー概要2",
                    techStack: "Next.js",
                    link: "https://example.com/server2",
                },
                {
                    id: "portfolio-3",
                    name: "サーバー（dirtyで上書きされる想定）",
                    overview: "サーバー概要3",
                    techStack: "Vue",
                    link: "https://example.com/server3",
                },
            ],
        };

        const mockResponse = createApiResponse(serverResume, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useUpdatePortfolio("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                portfolioId,
                payload: {
                    name: "ローカル（更新対象・dirty）",
                    overview: "ローカル概要1",
                    techStack: "React",
                    link: "https://example.com/p1",
                },
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/portfolios/${portfolioId}`,
            method: "PUT",
            body: {
                name: "ローカル（更新対象・dirty）",
                overview: "ローカル概要1",
                techStack: "React",
                link: "https://example.com/p1",
            },
            accept: DEFAULT_ACCEPT,
        });

        // マージ結果：
        // - ローカルのみのエントリー（temp）は先頭へ
        // - server portfoliosをベースにdirtyなportfolio-3はローカルデータで上書き
        // - 更新対象（portfolioId=portfolio-1）はローカル上書き対象から除外されるため、serverが優先
        const expectedPortfolios = [
            localResume.portfolios.find((p) => p.id === localOnlyTempId)!,
            serverResume.portfolios.find((p) => p.id === "portfolio-1")!,
            serverResume.portfolios.find((p) => p.id === "portfolio-2")!,
            localResume.portfolios.find((p) => p.id === "portfolio-3")!,
        ];

        // clearEntryErrorsはonMutateとonSuccessで計2回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, portfolioId);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, portfolioId);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            portfolios: expectedPortfolios,
            updatedAt: serverResume.updatedAt,
        });
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(portfolioId);
        expect(useResumeStore.getState().dirtyEntryIds.has(portfolioId)).toBe(false);
        expect(useResumeStore.getState().isDirty).toBe(true); // ほかのエントリーが未保存のまま残る
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        const portfolioId = "portfolio-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(portfolioId);

        const mockErrorResponse: ErrorResponse = {
            message: "入力内容に誤りがあります",
            errors: {
                name: ["入力してください。"],
            },
        };
        const mockError = new ApiError(400, mockErrorResponse, new Headers());

        vi.mocked(protectedFetch).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useUpdatePortfolio("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                portfolioId,
                payload: {
                    name: "",
                    overview: "ローカル概要1",
                    techStack: "React",
                    link: "https://example.com/p1",
                },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        // clearEntryErrorsはonMutateで1回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(1);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledWith(portfolioId);

        expect(useResumeStore.getState().setEntryErrors).toHaveBeenCalledWith(portfolioId, mockErrorResponse.errors);

        expect(useResumeStore.getState().updateResumeFromServer).not.toHaveBeenCalled();
        expect(useResumeStore.getState().removeDirtyEntryId).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("ポートフォリオ不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const portfolioId = "portfolio-1";
        useResumeStore.getState().setResume({ ...localResume, portfolios: [localResume.portfolios[0]] });
        useResumeStore.getState().setActiveSection("portfolio");
        useResumeStore.getState().setActiveEntryId(portfolioId);

        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: "対象のポートフォリオが存在しません。", errors: {} }, new Headers()),
        );
        vi.mocked(protectedFetch).mockResolvedValueOnce(
            createApiResponse({
                id: localResume.id,
                resumeName: localResume.resumeName,
                occupation: null,
                date: localResume.date,
                createdAt: localResume.createdAt,
                updatedAt: localResume.updatedAt,
            }),
        );

        const { result } = renderHook(() => useUpdatePortfolio("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                portfolioId,
                payload: { name: "Portfolio", overview: "概要", techStack: "React", link: "https://example.com" },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.portfolios).toEqual([]));
        expect(readRequest(protectedFetch, 1)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });

    it("保存中に打った文字は、保存が終わったあとも欄に残り、未保存の変更として扱われること", async () => {
        const entry = localResume.portfolios[0];
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(entry.id);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedFetch).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useUpdatePortfolio("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ portfolioId: entry.id, payload: buildPayloadForEntry("portfolio", entry) });
        });
        await waitFor(() => expect(protectedFetch).toHaveBeenCalled());

        act(() => {
            useResumeStore.getState().updateEntry("portfolios", entry.id, { name: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({ status: 200, data: { ...localResume, updatedAt: "2024-02-10T00:00:00.000Z" } });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, isDirty } = useResumeStore.getState();
        expect(resume?.portfolios.find((e) => e.id === entry.id)?.name).toBe("保存中に打った文字");
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(dirtyEntryIds.has(entry.id)).toBe(true);
        expect(isDirty).toBe(true);
    });
});
