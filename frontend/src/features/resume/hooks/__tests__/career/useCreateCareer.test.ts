import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { buildPayloadForEntry, TEMP_ID_PREFIX, useCreateCareer, useResumeStore } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useCreateCareer", () => {
    const wrapper = createQueryWrapper();

    const tempId = `${TEMP_ID_PREFIX}career-temp-1`;
    const localOnlyTempId = `${TEMP_ID_PREFIX}career-temp-2`;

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
        careers: [
            {
                id: tempId,
                companyName: "一時職歴",
                startDate: "2024-01",
                endDate: null,
                active: true,
                contractType: "employee",
            },
            {
                id: "career-1",
                companyName: "ローカル（dirty）会社名",
                startDate: "2020-04",
                endDate: null,
                active: true,
                contractType: "employee",
            },
            {
                id: localOnlyTempId,
                companyName: "ローカルのみ（temp）",
                startDate: "2023-01",
                endDate: null,
                active: true,
                contractType: "employee",
            },
        ],
        projects: [],
        certifications: [],
        portfolios: [],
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

    it("成功時はエントリエラーをクリアし、careerをマージしてストア更新・activeEntryId更新・dirty解除が実行され、通知は表示しないこと", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId(tempId);
        useResumeStore.getState().addDirtyEntryId(tempId);
        useResumeStore.getState().addDirtyEntryId("career-1"); // serverから返るIDをdirtyとして上書き対象にする

        const serverResume: Resume = {
            ...localResume,
            updatedAt: "2024-02-01T00:00:00.000Z",
            careers: [
                {
                    id: "career-1",
                    companyName: "サーバー会社名（上書きされる想定）",
                    startDate: "2020-04",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
                {
                    id: "career-2",
                    companyName: "新規作成された職歴",
                    startDate: "2024-01",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
            ],
        };

        const mockResponse = createApiResponse(serverResume, 201);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useCreateCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                tempId,
                payload: {
                    companyName: "一時職歴",
                    startDate: "2024-01",
                    endDate: null,
                    isActive: true,
                },
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1/careers",
            method: "POST",
            body: {
                companyName: "一時職歴",
                startDate: "2024-01",
                endDate: null,
                isActive: true,
            },
            accept: DEFAULT_ACCEPT,
        });

        // careerのマージ結果：
        // - 保存対象のtempIdは除外
        // - ローカルのみのエントリー（localOnlyTempId）を先頭へ
        // - server careersをベースに、dirtyなcareer-1はローカルデータで上書き
        const expectedCareers = [
            localResume.careers.find((c) => c.id === localOnlyTempId)!,
            localResume.careers.find((c) => c.id === "career-1")!,
            serverResume.careers.find((c) => c.id === "career-2")!,
        ];

        // clearEntryErrorsはonMutateとonSuccessで計2回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, tempId);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, tempId);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            careers: expectedCareers,
            updatedAt: serverResume.updatedAt,
        });
        expect(useResumeStore.getState().activeEntryId).toBe("career-2");
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(tempId);
        expect(useResumeStore.getState().dirtyEntryIds.has(tempId)).toBe(false);
        expect(useResumeStore.getState().isDirty).toBe(true); // ほかのエントリーが未保存のまま残る
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId(tempId);

        const mockErrorResponse: ErrorResponse = {
            message: "入力内容に誤りがあります",
            errors: {
                companyName: ["入力してください。"],
            },
        };
        const mockError = new ApiError(400, mockErrorResponse, new Headers());

        vi.mocked(protectedFetch).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useCreateCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                tempId,
                payload: {
                    companyName: "",
                    startDate: "2024-01",
                    endDate: null,
                    isActive: true,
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
        const entry = localResume.careers.find((e) => e.id === tempId)!;
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId(tempId);
        useResumeStore.getState().addDirtyEntryId(tempId);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedFetch).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useCreateCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ tempId, payload: buildPayloadForEntry("career", entry) });
        });
        await waitFor(() => expect(protectedFetch).toHaveBeenCalled());

        act(() => {
            useResumeStore.getState().updateEntry("careers", tempId, { companyName: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({
                status: 201,
                data: {
                    ...localResume,
                    updatedAt: "2024-02-10T00:00:00.000Z",
                    careers: [{ ...entry, id: "career-new" }],
                },
            });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, activeEntryId, isDirty } = useResumeStore.getState();
        expect(resume?.careers.find((e) => e.id === "career-new")?.companyName).toBe("保存中に打った文字");
        expect(resume?.careers.some((e) => e.id === tempId)).toBe(false);
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(activeEntryId).toBe("career-new");
        expect(dirtyEntryIds.has("career-new")).toBe(true);
        expect(useResumeStore.getState().savedCompanyNames["career-new"]).toBe(entry.companyName);
        expect(dirtyEntryIds.has(tempId)).toBe(false);
        expect(isDirty).toBe(true);
    });
});
