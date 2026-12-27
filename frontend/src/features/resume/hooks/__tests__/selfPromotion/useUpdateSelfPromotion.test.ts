import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { buildPayloadForEntry, TEMP_ID_PREFIX, useResumeStore, useUpdateSelfPromotion } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useUpdateSelfPromotion", () => {
    const wrapper = createQueryWrapper();

    const localOnlyTempId = `${TEMP_ID_PREFIX}self-promotion-temp-99`;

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
        portfolios: [],
        snsPlatforms: [],
        selfPromotions: [
            {
                id: "self-promotion-1",
                title: "ローカル（更新対象・dirty）",
                content: "ローカル本文1（dirty）",
            },
            {
                id: "self-promotion-3",
                title: "ローカル（別dirty）",
                content: "ローカル本文3（dirty）",
            },
            {
                id: localOnlyTempId,
                title: "ローカルのみ（temp）",
                content: "ローカルのみ本文（temp）",
            },
        ],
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

    it("成功時はエントリエラーをクリアし、selfPromotionsをマージしてストア更新・dirty解除が実行され、通知は表示しないこと", async () => {
        const selfPromotionId = "self-promotion-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(selfPromotionId);
        useResumeStore.getState().addDirtyEntryId("self-promotion-3");
        useResumeStore.getState().addDirtyEntryId(localOnlyTempId);

        const serverResume: Resume = {
            ...localResume,
            updatedAt: "2024-02-10T00:00:00.000Z",
            selfPromotions: [
                {
                    id: "self-promotion-1",
                    title: "サーバー（更新後）",
                    content: "サーバー本文1（更新後）",
                },
                {
                    id: "self-promotion-2",
                    title: "サーバー（別エントリー）",
                    content: "サーバー本文2",
                },
                {
                    id: "self-promotion-3",
                    title: "サーバー（dirtyで上書きされる想定）",
                    content: "サーバー本文3（上書きされる想定）",
                },
            ],
        };

        const mockResponse = createApiResponse(serverResume, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useUpdateSelfPromotion("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                selfPromotionId,
                payload: {
                    title: localResume.selfPromotions.find((s) => s.id === selfPromotionId)!.title,
                    content: localResume.selfPromotions.find((s) => s.id === selfPromotionId)!.content,
                },
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/self-promotions/${selfPromotionId}`,
            method: "PUT",
            body: {
                title: localResume.selfPromotions.find((s) => s.id === selfPromotionId)!.title,
                content: localResume.selfPromotions.find((s) => s.id === selfPromotionId)!.content,
            },
            accept: DEFAULT_ACCEPT,
        });

        // マージ結果：
        // - ローカルのみのエントリー（temp）は先頭へ
        // - server selfPromotionsをベースにdirtyな self-promotion-3はローカルデータで上書き
        // - 更新対象（selfPromotionId=self-promotion-1）はローカル上書き対象から除外されるため、serverが優先
        const expectedSelfPromotions = [
            localResume.selfPromotions.find((s) => s.id === localOnlyTempId)!,
            serverResume.selfPromotions.find((s) => s.id === "self-promotion-1")!,
            serverResume.selfPromotions.find((s) => s.id === "self-promotion-2")!,
            localResume.selfPromotions.find((s) => s.id === "self-promotion-3")!,
        ];

        // clearEntryErrorsはonMutateとonSuccessで計2回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, selfPromotionId);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, selfPromotionId);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            selfPromotions: expectedSelfPromotions,
            updatedAt: serverResume.updatedAt,
        });
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(selfPromotionId);
        expect(useResumeStore.getState().dirtyEntryIds.has(selfPromotionId)).toBe(false);
        expect(useResumeStore.getState().isDirty).toBe(true); // ほかのエントリーが未保存のまま残る
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        const selfPromotionId = "self-promotion-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(selfPromotionId);

        const mockErrorResponse: ErrorResponse = {
            message: "入力内容に誤りがあります",
            errors: {
                title: ["入力してください。"],
            },
        };
        const mockError = new ApiError(400, mockErrorResponse, new Headers());

        vi.mocked(protectedFetch).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useUpdateSelfPromotion("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                selfPromotionId,
                payload: {
                    title: "",
                    content: localResume.selfPromotions.find((s) => s.id === selfPromotionId)!.content,
                },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        // clearEntryErrorsはonMutateで1回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(1);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledWith(selfPromotionId);

        expect(useResumeStore.getState().setEntryErrors).toHaveBeenCalledWith(
            selfPromotionId,
            mockErrorResponse.errors,
        );

        expect(useResumeStore.getState().updateResumeFromServer).not.toHaveBeenCalled();
        expect(useResumeStore.getState().removeDirtyEntryId).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("自己PR不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const selfPromotionId = "self-promotion-1";
        useResumeStore.getState().setResume({ ...localResume, selfPromotions: [localResume.selfPromotions[0]] });
        useResumeStore.getState().setActiveSection("selfPromotion");
        useResumeStore.getState().setActiveEntryId(selfPromotionId);

        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: "対象の自己PRが存在しません。", errors: {} }, new Headers()),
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

        const { result } = renderHook(() => useUpdateSelfPromotion("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                selfPromotionId,
                payload: { title: "自己PR", content: "本文" },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.selfPromotions).toEqual([]));
        expect(readRequest(protectedFetch, 1)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });

    it("保存中に打った文字は、保存が終わったあとも欄に残り、未保存の変更として扱われること", async () => {
        const entry = localResume.selfPromotions[0];
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(entry.id);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedFetch).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useUpdateSelfPromotion("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ selfPromotionId: entry.id, payload: buildPayloadForEntry("selfPromotion", entry) });
        });
        await waitFor(() => expect(protectedFetch).toHaveBeenCalled());

        act(() => {
            useResumeStore.getState().updateEntry("selfPromotions", entry.id, { title: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({ status: 200, data: { ...localResume, updatedAt: "2024-02-10T00:00:00.000Z" } });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, isDirty } = useResumeStore.getState();
        expect(resume?.selfPromotions.find((e) => e.id === entry.id)?.title).toBe("保存中に打った文字");
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(dirtyEntryIds.has(entry.id)).toBe(true);
        expect(isDirty).toBe(true);
    });
});
