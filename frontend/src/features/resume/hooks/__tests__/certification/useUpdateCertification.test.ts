import { vi } from "vitest";

vi.mock("@/lib", () => ({
    protectedApiClient: { get: vi.fn(), post: vi.fn(), put: vi.fn(), delete: vi.fn() },
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { buildPayloadForEntry, TEMP_ID_PREFIX, useResumeStore, useUpdateCertification } from "@/features/resume";
import { protectedApiClient } from "@/lib";
import { useNotificationStore } from "@/stores";
import { createQueryWrapper, resetStoresAndMocks } from "@/test";
import type { ErrorResponse } from "@/types";

describe("useUpdateCertification", () => {
    const wrapper = createQueryWrapper();

    const localOnlyTempId = `${TEMP_ID_PREFIX}cert-temp-99`;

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
        certifications: [
            {
                id: "cert-1",
                name: "ローカル（更新対象・dirty）",
                date: "2020-06-01",
            },
            {
                id: "cert-3",
                name: "ローカル（別dirty）",
                date: "2021-01-01",
            },
            {
                id: localOnlyTempId,
                name: "ローカルのみ（temp）",
                date: "2023-01-01",
            },
        ],
        portfolios: [],
        snsPlatforms: [],
        selfPromotions: [],
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        useResumeStore.getState().clearResume();
        vi.mocked(protectedApiClient.put).mockReset();
        vi.mocked(protectedApiClient.get).mockReset();
        vi.spyOn(useNotificationStore.getState(), "setNotification");
        vi.spyOn(useResumeStore.getState(), "updateResumeFromServer");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setEntryErrors");
        vi.spyOn(useResumeStore.getState(), "clearEntryErrors");
    });

    it("成功時はエントリエラーをクリアし、certificationsをマージしてストア更新・dirty解除・通知が実行されること", async () => {
        const certificationId = "cert-1";

        // store準備
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(certificationId);
        useResumeStore.getState().addDirtyEntryId("cert-3");
        useResumeStore.getState().addDirtyEntryId(localOnlyTempId);

        const serverResume: Resume = {
            ...localResume,
            updatedAt: "2024-02-10T00:00:00.000Z",
            certifications: [
                {
                    id: "cert-1",
                    name: "サーバー（更新後）",
                    date: "2020-06-01",
                },
                {
                    id: "cert-2",
                    name: "サーバー（別エントリー）",
                    date: "2019-01-01",
                },
                {
                    id: "cert-3",
                    name: "サーバー（dirtyで上書きされる想定）",
                    date: "2021-01-01",
                },
            ],
        };

        const mockResponse = { status: 200, data: serverResume };
        vi.mocked(protectedApiClient.put).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useUpdateCertification("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                certificationId,
                payload: {
                    name: "ローカル（更新対象・dirty）",
                    date: "2020-06-01",
                },
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // マージ結果：
        // - ローカルのみのエントリー（temp）は先頭へ
        // - server certificationsをベースにdirtyなcert-3はローカルデータで上書き
        // - 更新対象（certificationId=cert-1）はローカル上書き対象から除外されるため、serverが優先
        const expectedCertifications = [
            localResume.certifications.find((c) => c.id === localOnlyTempId)!,
            serverResume.certifications.find((c) => c.id === "cert-1")!, // server優先
            serverResume.certifications.find((c) => c.id === "cert-2")!,
            localResume.certifications.find((c) => c.id === "cert-3")!, // dirtyなのでローカル優先
        ];

        // clearEntryErrorsはonMutateとonSuccessで計2回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, certificationId);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, certificationId);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            certifications: expectedCertifications,
            updatedAt: serverResume.updatedAt,
        });
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(certificationId);
        expect(useResumeStore.getState().dirtyEntryIds.has(certificationId)).toBe(false);
        expect(useResumeStore.getState().isDirty).toBe(true); // ほかのエントリーが未保存のまま残る
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith("資格を更新しました。", "success");
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        const certificationId = "cert-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(certificationId);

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

        vi.mocked(protectedApiClient.put).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useUpdateCertification("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                certificationId,
                payload: {
                    name: "",
                    date: "2020-06-01",
                },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        // clearEntryErrorsはonMutateで1回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(1);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledWith(certificationId);

        expect(useResumeStore.getState().setEntryErrors).toHaveBeenCalledWith(
            certificationId,
            mockErrorResponse.errors,
        );

        expect(useResumeStore.getState().updateResumeFromServer).not.toHaveBeenCalled();
        expect(useResumeStore.getState().removeDirtyEntryId).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("資格不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const certificationId = "cert-1";
        useResumeStore.getState().setResume({ ...localResume, certifications: [localResume.certifications[0]] });
        useResumeStore.getState().setActiveSection("certification");
        useResumeStore.getState().setActiveEntryId(certificationId);

        vi.mocked(protectedApiClient.put).mockRejectedValueOnce({
            isAxiosError: true,
            response: { status: 404, data: { message: "対象の資格が存在しません。", errors: {} } },
        });
        vi.mocked(protectedApiClient.get).mockResolvedValueOnce({
            data: {
                id: localResume.id,
                resumeName: localResume.resumeName,
                date: localResume.date,
                createdAt: localResume.createdAt,
                updatedAt: localResume.updatedAt,
            },
        });

        const { result } = renderHook(() => useUpdateCertification("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ certificationId, payload: { name: "資格", date: "2020-06-01" } });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.certifications).toEqual([]));
        expect(protectedApiClient.get).toHaveBeenCalledWith("/resumes/resume-1");
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });

    it("保存中に打った文字は、保存が終わったあとも欄に残り、未保存の変更として扱われること", async () => {
        const entry = localResume.certifications[0];
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(entry.id);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedApiClient.put).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useUpdateCertification("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ certificationId: entry.id, payload: buildPayloadForEntry("certification", entry) });
        });
        await waitFor(() => expect(protectedApiClient.put).toHaveBeenCalled());

        // 保存が終わる前に文字を打つ
        act(() => {
            useResumeStore.getState().updateEntry("certifications", entry.id, { name: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({ status: 200, data: { ...localResume, updatedAt: "2024-02-10T00:00:00.000Z" } });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, isDirty } = useResumeStore.getState();
        expect(resume?.certifications.find((e) => e.id === entry.id)?.name).toBe("保存中に打った文字");
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(dirtyEntryIds.has(entry.id)).toBe(true);
        expect(isDirty).toBe(true);
    });
});
