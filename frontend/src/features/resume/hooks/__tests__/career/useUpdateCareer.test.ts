import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { buildPayloadForEntry, TEMP_ID_PREFIX, useResumeStore, useUpdateCareer } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../../components/__tests__/resumeTestData";

describe("useUpdateCareer", () => {
    const wrapper = createQueryWrapper();

    const localOnlyTempId = `${TEMP_ID_PREFIX}career-temp-99`;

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
                id: "career-1",
                companyName: "ローカル（更新対象・dirty）",
                startDate: "2020-04",
                endDate: null,
                active: true,
                contractType: "employee",
            },
            {
                id: "career-3",
                companyName: "ローカル（別dirty）",
                startDate: "2021-01",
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
        vi.spyOn(useResumeStore.getState(), "syncResumeFromServer");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setEntryErrors");
        vi.spyOn(useResumeStore.getState(), "clearEntryErrors");
    });

    it("成功時はエントリエラーをクリアし、careerをマージしてストア更新・dirty解除が実行され、通知は表示しないこと", async () => {
        const careerId = "career-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(careerId);
        useResumeStore.getState().addDirtyEntryId("career-3");
        useResumeStore.getState().addDirtyEntryId(localOnlyTempId);

        const serverResume: Resume = {
            ...localResume,
            updatedAt: "2024-02-10T00:00:00.000Z",
            careers: [
                {
                    id: "career-1",
                    companyName: "サーバー（更新後）",
                    startDate: "2020-04",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
                {
                    id: "career-2",
                    companyName: "サーバー（別エントリー）",
                    startDate: "2019-01",
                    endDate: "2020-03",
                    active: false,
                    contractType: "employee",
                },
                {
                    id: "career-3",
                    companyName: "サーバー（dirtyで上書きされる想定）",
                    startDate: "2021-01",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
            ],
        };

        const mockResponse = createApiResponse(serverResume, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useUpdateCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                careerId,
                payload: {
                    companyName: "ローカル（更新対象・dirty）",
                    startDate: "2020-04",
                    endDate: null,
                    isActive: true,
                },
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/careers/${careerId}`,
            method: "PUT",
            body: {
                companyName: "ローカル（更新対象・dirty）",
                startDate: "2020-04",
                endDate: null,
                isActive: true,
            },
            accept: DEFAULT_ACCEPT,
        });

        // マージ結果：
        // - ローカルのみのエントリー（temp）は先頭へ
        // - server careersをベースにdirtyな career-3はローカルデータで上書き
        // - 更新対象（careerId=career-1）はローカル上書き対象から除外されるため、serverが優先
        const expectedCareers = [
            localResume.careers.find((c) => c.id === localOnlyTempId)!,
            serverResume.careers.find((c) => c.id === "career-1")!,
            serverResume.careers.find((c) => c.id === "career-2")!,
            localResume.careers.find((c) => c.id === "career-3")!,
        ];

        // clearEntryErrorsはonMutateとonSuccessで計2回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, careerId);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, careerId);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            careers: expectedCareers,
            projects: [],
            updatedAt: serverResume.updatedAt,
        });
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(careerId);
        expect(useResumeStore.getState().dirtyEntryIds.has(careerId)).toBe(false);
        expect(useResumeStore.getState().isDirty).toBe(true); // ほかのエントリーが未保存のまま残る
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        const careerId = "career-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(careerId);

        const mockErrorResponse: ErrorResponse = {
            message: "入力内容に誤りがあります",
            errors: {
                companyName: ["入力してください。"],
            },
        };
        const mockError = new ApiError(400, mockErrorResponse, new Headers());

        vi.mocked(protectedFetch).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useUpdateCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                careerId,
                payload: {
                    companyName: "",
                    startDate: "2020-04",
                    endDate: null,
                    isActive: true,
                },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        // clearEntryErrorsはonMutateで1回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(1);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledWith(careerId);

        expect(useResumeStore.getState().setEntryErrors).toHaveBeenCalledWith(careerId, mockErrorResponse.errors);

        expect(useResumeStore.getState().updateResumeFromServer).not.toHaveBeenCalled();
        expect(useResumeStore.getState().removeDirtyEntryId).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("職歴不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const careerId = "career-1";
        const responseWithoutSections = {
            id: localResume.id,
            resumeName: localResume.resumeName,
            occupation: null,
            date: localResume.date,
            lastName: localResume.lastName,
            firstName: localResume.firstName,
            summary: "要約",
            workingConditions: {
                availableDays: "",
                availableFrom: "",
                workStyle: "",
                nearestStation: "",
                desiredRate: "",
            },
            createdAt: localResume.createdAt,
            updatedAt: localResume.updatedAt,
        };

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("career");
        useResumeStore.getState().setActiveEntryId(careerId);
        useResumeStore.getState().addDirtyEntryId(careerId);

        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: "対象の職歴が存在しません。", errors: {} }, new Headers()),
        );
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(responseWithoutSections));

        const { result } = renderHook(() => useUpdateCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                careerId,
                payload: {
                    companyName: "ローカル（更新対象・dirty）",
                    startDate: "2020-04",
                    endDate: null,
                    isActive: true,
                },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.careers).toEqual([]));

        expect(readRequest(protectedFetch, 1)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });

    it("保存中に打った文字は、保存が終わったあとも欄に残り、未保存の変更として扱われること", async () => {
        const entry = localResume.careers[0];
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(entry.id);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedFetch).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useUpdateCareer("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ careerId: entry.id, payload: buildPayloadForEntry("career", entry) });
        });
        await waitFor(() => expect(protectedFetch).toHaveBeenCalled());

        act(() => {
            useResumeStore.getState().updateEntry("careers", entry.id, { companyName: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({ status: 200, data: { ...localResume, updatedAt: "2024-02-10T00:00:00.000Z" } });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, isDirty } = useResumeStore.getState();
        expect(resume?.careers.find((e) => e.id === entry.id)?.companyName).toBe("保存中に打った文字");
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(dirtyEntryIds.has(entry.id)).toBe(true);
        expect(isDirty).toBe(true);
    });

    describe("会社名を変更したときのプロジェクト", () => {
        const base = cloneResume();
        const project = (id: string, companyName: string, name = id) => ({
            ...base.projects[0],
            id,
            companyName,
            name,
        });
        const tempProjectId = `${TEMP_ID_PREFIX}project-1`;

        const renameAndSave = async (newName: string, server: Partial<Resume>, duringSave?: () => void) => {
            useResumeStore.getState().updateEntry("careers", "career-1", { companyName: newName });
            const entry = useResumeStore.getState().resume!.careers.find((c) => c.id === "career-1")!;
            let resolveSave: (value: unknown) => void = () => undefined;
            vi.mocked(protectedFetch).mockReturnValueOnce(
                new Promise((resolve) => {
                    resolveSave = resolve;
                }),
            );
            const { result } = renderHook(() => useUpdateCareer("resume-1"), { wrapper });
            act(() => {
                result.current.mutate({ careerId: "career-1", payload: buildPayloadForEntry("career", entry) });
            });
            await waitFor(() => expect(result.current.isPending).toBe(true));
            if (duringSave) act(duringSave);
            await act(async () => {
                resolveSave(createApiResponse(cloneResume(server), 200));
            });
            await waitFor(() => expect(result.current.isSuccess).toBe(true));
        };

        const companyNames = () =>
            Object.fromEntries(useResumeStore.getState().resume!.projects.map((p) => [p.id, p.companyName]));

        it("保存済みのプロジェクトは backend の値にし、未保存のプロジェクトは変更前と同じ会社名だけを書き換えること", async () => {
            const projects = [
                project("clean", "Company A"),
                project("dirty", "Company A"),
                project("dirty-other", "Company A"),
                project(tempProjectId, "Company A"),
            ];
            useResumeStore.getState().initializeResume(cloneResume({ projects }));
            useResumeStore.getState().updateEntry("projects", "dirty", { name: "入力中の名前" });
            useResumeStore.getState().updateEntry("projects", "dirty-other", { companyName: "Company C" });
            useResumeStore.getState().addDirtyEntryId(tempProjectId);

            await renameAndSave("Company B", {
                careers: [{ ...base.careers[0], companyName: "Company B" }],
                projects: ["clean", "dirty", "dirty-other"].map((id) => project(id, "Company B")),
            });

            expect(companyNames()).toEqual({
                clean: "Company B",
                dirty: "Company B",
                "dirty-other": "Company C",
                [tempProjectId]: "Company B",
            });
            const { resume, dirtyEntryIds } = useResumeStore.getState();
            expect(resume?.projects.find((p) => p.id === "dirty")?.name).toBe("入力中の名前");
            expect([...dirtyEntryIds].sort()).toEqual(["dirty", "dirty-other", tempProjectId].sort());
        });

        it("変更前と同じ会社名の職歴がほかに残るときは、未保存のプロジェクトの会社名を書き換えないこと", async () => {
            const sameCompany = { ...base.careers[0], id: "career-2", startDate: "2010-01", endDate: "2012-01" };
            useResumeStore.getState().initializeResume(
                cloneResume({
                    careers: [base.careers[0], sameCompany],
                    projects: [project("dirty", "Company A")],
                }),
            );
            useResumeStore.getState().updateEntry("projects", "dirty", { name: "入力中の名前" });

            await renameAndSave("Company B", {
                careers: [{ ...base.careers[0], companyName: "Company B" }, sameCompany],
                projects: [project("dirty", "Company A")],
            });

            expect(companyNames()).toEqual({ dirty: "Company A" });
        });

        it("保存中に会社名を続けて変更しても、次の保存で未保存のプロジェクトの会社名を書き換えること", async () => {
            useResumeStore.getState().initializeResume(cloneResume({ projects: [project("dirty", "Company A")] }));
            useResumeStore.getState().updateEntry("projects", "dirty", { name: "入力中の名前" });

            await renameAndSave(
                "Company B",
                {
                    careers: [{ ...base.careers[0], companyName: "Company B" }],
                    projects: [project("dirty", "Company B")],
                },
                () => useResumeStore.getState().updateEntry("careers", "career-1", { companyName: "Company C" }),
            );
            expect(companyNames()).toEqual({ dirty: "Company B" });

            await renameAndSave("Company C", {
                careers: [{ ...base.careers[0], companyName: "Company C" }],
                projects: [project("dirty", "Company C")],
            });
            expect(companyNames()).toEqual({ dirty: "Company C" });
        });
    });
});
