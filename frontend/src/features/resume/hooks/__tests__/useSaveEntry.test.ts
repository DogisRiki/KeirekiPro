import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { onlineManager } from "@tanstack/react-query";
import { act, renderHook } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import {
    BASIC_INFO_ENTRY_ID,
    OCCUPATION_ENTRY_ID,
    SUMMARY_ENTRY_ID,
    TEMP_ID_PREFIX,
    useResumeStore,
    useSaveEntry,
    WORKING_CONDITIONS_ENTRY_ID,
} from "@/features/resume";
import { ApiError, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../components/__tests__/resumeTestData";

const TEMP_ID = `${TEMP_ID_PREFIX}1`;
const SAVED_AT = "2024-06-01T00:00:00.000Z";

const store = () => useResumeStore.getState();

const fullResume = (): Resume =>
    cloneResume({
        certifications: [{ id: "certification-1", name: "基本情報技術者", date: "2020-04" }],
        portfolios: [
            { id: "portfolio-1", name: "Portfolio A", overview: "概要", techStack: null, link: "https://a.example" },
        ],
        snsPlatforms: [{ id: "sns-1", name: "GitHub", link: "https://github.com/example" }],
        selfPromotions: [{ id: "self-1", title: "強み", content: "内容" }],
    });

const projectBody = {
    companyName: "Company A",
    startDate: "2020-01",
    endDate: null,
    isActive: true,
    name: "Project A",
    overview: "Project overview",
    teamComp: "Team A",
    role: "Developer",
    achievement: "Delivered features",
    requirements: true,
    basicDesign: false,
    detailedDesign: false,
    implementation: true,
    integrationTest: false,
    systemTest: false,
    maintenance: false,
    url: "",
    scale: "",
    additionalProcesses: [],
    frontendLanguages: [],
    frontendFrameworks: [],
    frontendLibraries: [],
    frontendBuildTools: [],
    frontendPackageManagers: [],
    frontendLinters: [],
    frontendFormatters: [],
    frontendTestingTools: [],
    backendLanguages: [],
    backendFrameworks: [],
    backendLibraries: [],
    backendBuildTools: [],
    backendPackageManagers: [],
    backendLinters: [],
    backendFormatters: [],
    backendTestingTools: [],
    ormTools: [],
    auth: [],
    clouds: [],
    operatingSystems: [],
    containers: [],
    databases: [],
    webServers: [],
    ciCdTools: [],
    iacTools: [],
    monitoringTools: [],
    loggingTools: [],
    sourceControls: [],
    projectManagements: [],
    communicationTools: [],
    documentationTools: [],
    apiDevelopmentTools: [],
    designTools: [],
    editors: [],
    developmentEnvironments: [],
    mobileLanguages: [],
    mobileFrameworks: [],
    mobileDevelopmentTools: [],
    virtualizationTools: [],
    networkDevices: [],
    dataPlatforms: [],
    biTools: [],
    etlTools: [],
    machineLearningTools: [],
    generativeAiTools: [],
    testManagementTools: [],
    aiTools: [],
    embeddedLanguages: [],
    embeddedOperatingSystems: [],
    embeddedDevelopmentTools: [],
    infrastructureLanguages: [],
    securityTools: [],
    dataAiLanguages: [],
    businessSystems: [],
};

const listCases = [
    {
        section: "career",
        key: "careers",
        id: "career-1",
        path: "careers",
        body: {
            companyName: "Company A",
            startDate: "2020-01",
            endDate: null,
            isActive: true,
            contractType: "employee",
        },
    },
    { section: "project", key: "projects", id: "project-1", path: "projects", body: projectBody },
    {
        section: "certification",
        key: "certifications",
        id: "certification-1",
        path: "certifications",
        body: { name: "基本情報技術者", date: "2020-04" },
    },
    {
        section: "portfolio",
        key: "portfolios",
        id: "portfolio-1",
        path: "portfolios",
        body: { name: "Portfolio A", overview: "概要", techStack: null, link: "https://a.example" },
    },
    {
        section: "snsPlatform",
        key: "snsPlatforms",
        id: "sns-1",
        path: "sns-platforms",
        body: { name: "GitHub", link: "https://github.com/example" },
    },
    {
        section: "selfPromotion",
        key: "selfPromotions",
        id: "self-1",
        path: "self-promotions",
        body: { title: "強み", content: "内容" },
    },
] as const;

const apiError = (status: number, errors: Record<string, string[]> = {}) =>
    new ApiError(status, { message: "誤り", errors }, new Headers());

const renderSaveEntry = () => {
    const { result } = renderHook(() => useSaveEntry("resume-1"), { wrapper: createQueryWrapper() });
    return (...args: Parameters<typeof result.current>) => act(() => result.current(...args));
};

/** 応答を待つ間にほかの操作をするために、保存を終わらせずに待たせる */
const holdResponse = () => {
    let respond!: (response: unknown) => void;
    let fail!: (error: unknown) => void;
    vi.mocked(protectedFetch).mockImplementationOnce(
        () =>
            new Promise((resolve, reject) => {
                respond = resolve;
                fail = reject;
            }) as never,
    );
    return { respond: (response: unknown) => respond(response), fail: (error: unknown) => fail(error) };
};

const requestOptions = () => vi.mocked(protectedFetch).mock.calls[0][1];

const notification = () => useNotificationStore.getState().message;

describe("useSaveEntry", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
        store().initializeResume(fullResume());
    });

    afterEach(() => {
        onlineManager.setOnline(true);
    });

    describe("送る要求", () => {
        it("基本情報は、日付を年月日の形にそろえて送り、保存した時刻を更新して未保存を解除すること", async () => {
            vi.mocked(protectedFetch).mockResolvedValue(
                createApiResponse({ ...fullResume(), lastName: "鈴木", updatedAt: SAVED_AT }),
            );
            store().updateResume({ lastName: "鈴木", date: "2024-05-06T00:00:00" });

            await renderSaveEntry()(BASIC_INFO_ENTRY_ID);

            expect(readRequest(protectedFetch)).toMatchObject({
                url: "/api/resumes/resume-1/basic",
                method: "PUT",
                body: { resumeName: "Alpha Resume", date: "2024-05-06", lastName: "鈴木", firstName: "Taro" },
            });
            expect(store().resume?.updatedAt).toBe(SAVED_AT);
            expect(store().isDirty).toBe(false);
            expect(store().savingEntryId).toBeNull();
        });

        it("基本情報の姓名が無く日付が不正なときは、それぞれ空文字で送ること", async () => {
            vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(fullResume()));
            store().updateResume({ date: "invalid-date", lastName: null, firstName: null });

            await renderSaveEntry()(BASIC_INFO_ENTRY_ID);

            expect(readRequest(protectedFetch).body).toEqual({
                resumeName: "Alpha Resume",
                date: "",
                lastName: "",
                firstName: "",
            });
        });

        it("職務要約は、職務要約だけを送り、ほかの未保存の入力を残すこと", async () => {
            vi.mocked(protectedFetch).mockResolvedValue(
                createApiResponse({ ...fullResume(), summary: "変更後", updatedAt: SAVED_AT }),
            );
            store().updateResume({ lastName: "入力中" });
            store().updateSummary("変更後");

            await renderSaveEntry()(SUMMARY_ENTRY_ID);

            expect(readRequest(protectedFetch)).toMatchObject({
                url: "/api/resumes/resume-1/summary",
                method: "PUT",
                body: { summary: "変更後" },
            });
            expect(store().resume).toMatchObject({ lastName: "入力中", summary: "変更後", updatedAt: SAVED_AT });
            expect([...store().dirtyEntryIds]).toEqual([BASIC_INFO_ENTRY_ID]);
            expect(store().savingEntryId).toBeNull();
        });

        it("職務要約の保存中に入力した文字は、保存のあとも残し、未保存のままにすること", async () => {
            store().updateSummary("変更後");
            const { respond } = holdResponse();
            const saving = renderSaveEntry()(SUMMARY_ENTRY_ID);
            await vi.waitFor(() => expect(store().savingEntryId).toBe(SUMMARY_ENTRY_ID));

            store().updateSummary("変更後の続き");
            respond(createApiResponse({ ...fullResume(), summary: "変更後", updatedAt: SAVED_AT }));
            await saving;

            expect(store().resume).toMatchObject({ summary: "変更後の続き", updatedAt: SAVED_AT });
            expect([...store().dirtyEntryIds]).toEqual([SUMMARY_ENTRY_ID]);
        });

        it("稼働条件は、5つの項目をまとめて送り、ほかの未保存の入力を残すこと", async () => {
            const saved = { availableDays: "週3日", desiredRate: "月60万円" };
            vi.mocked(protectedFetch).mockResolvedValue(
                createApiResponse({ ...fullResume(), workingConditions: saved, updatedAt: SAVED_AT }),
            );
            const workingConditions = { ...saved, availableFrom: " ", workStyle: "", nearestStation: "" };
            store().updateResume({ lastName: "入力中" });
            store().updateWorkingConditions(workingConditions);

            await renderSaveEntry()(WORKING_CONDITIONS_ENTRY_ID);

            expect(readRequest(protectedFetch)).toMatchObject({
                url: "/api/resumes/resume-1/working-conditions",
                method: "PUT",
            });
            expect(readRequest(protectedFetch).body).toEqual(workingConditions);
            expect(store().resume).toMatchObject({
                lastName: "入力中",
                workingConditions: { ...workingConditions, availableFrom: "" },
                updatedAt: SAVED_AT,
            });
            expect([...store().dirtyEntryIds]).toEqual([BASIC_INFO_ENTRY_ID]);
        });

        it("職種は、姓名が未入力でも職種だけを送り、保存中に選び直した職種を未保存のまま残すこと", async () => {
            store().initializeResume({ ...fullResume(), lastName: null, firstName: null });
            store().updateOccupation("qa");
            const { respond } = holdResponse();
            const saveEntry = renderSaveEntry();
            const saving = saveEntry(OCCUPATION_ENTRY_ID);
            await vi.waitFor(() => expect(store().savingEntryId).toBe(OCCUPATION_ENTRY_ID));
            expect(readRequest(protectedFetch)).toMatchObject({
                url: "/api/resumes/resume-1/occupation",
                method: "PUT",
                body: { occupation: "qa" },
            });

            store().updateOccupation(null);
            respond(createApiResponse({ ...fullResume(), occupation: "qa", updatedAt: SAVED_AT }));
            await saving;
            expect(store().resume).toMatchObject({ occupation: null, updatedAt: SAVED_AT });
            expect([...store().dirtyEntryIds]).toEqual([OCCUPATION_ENTRY_ID]);

            vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(fullResume()));
            await saveEntry(OCCUPATION_ENTRY_ID);
            expect(JSON.parse(vi.mocked(protectedFetch).mock.calls[1][1].body as string)).toEqual({ occupation: null });
            expect(store().isDirty).toBe(false);
        });

        it("稼働条件の保存中に入力した文字は、保存のあとも残し、未保存のままにすること", async () => {
            store().updateWorkingConditions({ availableDays: "週3日" });
            const { respond } = holdResponse();
            const saving = renderSaveEntry()(WORKING_CONDITIONS_ENTRY_ID);
            await vi.waitFor(() => expect(store().savingEntryId).toBe(WORKING_CONDITIONS_ENTRY_ID));

            store().updateWorkingConditions({ desiredRate: "月60万円" });
            respond(
                createApiResponse({
                    ...fullResume(),
                    workingConditions: { availableDays: "週3日" },
                    updatedAt: SAVED_AT,
                }),
            );
            await saving;

            expect(store().resume).toMatchObject({
                workingConditions: { availableDays: "週3日", desiredRate: "月60万円" },
                updatedAt: SAVED_AT,
            });
            expect([...store().dirtyEntryIds]).toEqual([WORKING_CONDITIONS_ENTRY_ID]);
        });

        it.each(listCases)(
            "$section の既存のエントリーは更新し、保存した時刻を更新して未保存を解除すること",
            async ({ id, path, body }) => {
                vi.mocked(protectedFetch).mockResolvedValue(
                    createApiResponse({ ...fullResume(), updatedAt: SAVED_AT }),
                );
                store().addDirtyEntryId(id);

                await renderSaveEntry()(id);

                expect(readRequest(protectedFetch)).toMatchObject({
                    url: `/api/resumes/resume-1/${path}/${id}`,
                    method: "PUT",
                });
                expect(readRequest(protectedFetch).body).toEqual(body);
                expect(store().resume?.updatedAt).toBe(SAVED_AT);
                expect(store().isDirty).toBe(false);
            },
        );

        it.each(listCases)(
            "$section の新しいエントリーは作成し、選択中のIDをサーバーのIDに置き換えること",
            async ({ section, key, path, body }) => {
                const resume = fullResume();
                const created = { ...resume[key][0], id: "created-1" };
                vi.mocked(protectedFetch).mockResolvedValue(
                    createApiResponse({ ...resume, [key]: [...resume[key], created], updatedAt: SAVED_AT }),
                );
                store().updateSection(key, [{ ...resume[key][0], id: TEMP_ID }, ...resume[key]] as never);
                store().addDirtyEntryId(TEMP_ID);
                store().setActiveSection(section);
                store().setActiveEntryId(TEMP_ID);

                await renderSaveEntry()(TEMP_ID);

                expect(readRequest(protectedFetch)).toMatchObject({
                    url: `/api/resumes/resume-1/${path}`,
                    method: "POST",
                });
                expect(readRequest(protectedFetch).body).toEqual(body);
                expect(store().resume?.[key].map(({ id }) => id)).toEqual([resume[key][0].id, "created-1"]);
                expect(store().activeEntryId).toBe("created-1");
                expect(store().isDirty).toBe(false);
            },
        );
    });

    describe("保存の知らせ方", () => {
        it.each([BASIC_INFO_ENTRY_ID, SUMMARY_ENTRY_ID, ...listCases.map(({ id }) => id)])(
            "%s の保存では、成功の通知を表示せず、通信に失敗しても画面を移動しないこと",
            async (id) => {
                vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(fullResume()));
                store().addDirtyEntryId(id);

                await renderSaveEntry()(id);

                expect(protectedFetch).toHaveBeenCalledTimes(1);
                expect(requestOptions().skipErrorPage).toBe(true);
                expect(notification()).toBeNull();
            },
        );

        it.each(listCases)("$section の新しいエントリーの保存でも、同じ扱いにすること", async ({ key }) => {
            const resume = fullResume();
            vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(resume));
            store().updateSection(key, [{ ...resume[key][0], id: TEMP_ID }] as never);

            await renderSaveEntry()(TEMP_ID);

            expect(protectedFetch).toHaveBeenCalledTimes(1);
            expect(requestOptions().skipErrorPage).toBe(true);
            expect(notification()).toBeNull();
        });
    });

    describe("失敗したとき", () => {
        it.each([
            [0, "connection"],
            [500, "connection"],
            [503, "connection"],
            [400, "rejected"],
            [403, "rejected"],
        ])("状態の番号が %i の失敗を %s として残し、入力と未保存の印を残すこと", async (status, failure) => {
            vi.mocked(protectedFetch).mockRejectedValue(apiError(status));
            store().updateEntry("careers", "career-1", { companyName: "変更後" });

            await renderSaveEntry()("career-1");

            expect(store().saveFailures).toEqual({ "career-1": failure });
            expect(store().resume?.careers[0].companyName).toBe("変更後");
            expect(store().dirtyEntryIds.has("career-1")).toBe(true);
            expect(store().savingEntryId).toBeNull();
        });

        it("要求が取り消されたときは、失敗として残さないこと", async () => {
            vi.mocked(protectedFetch).mockRejectedValue(new DOMException("取り消し", "AbortError"));
            store().updateEntry("careers", "career-1", { companyName: "変更後" });

            await renderSaveEntry()("career-1");

            expect(store().saveFailures).toEqual({});
            expect(store().savingEntryId).toBeNull();
        });

        it.each([
            ["職歴", "career-1", (value: string) => store().updateEntry("careers", "career-1", { companyName: value })],
            ["基本情報", BASIC_INFO_ENTRY_ID, (value: string) => store().updateResume({ lastName: value })],
            ["職務要約", SUMMARY_ENTRY_ID, (value: string) => store().updateSummary(value)],
            [
                "稼働条件",
                WORKING_CONDITIONS_ENTRY_ID,
                (value: string) => store().updateWorkingConditions({ availableDays: value }),
            ],
            [
                "職種",
                OCCUPATION_ENTRY_ID,
                (value: string) => store().updateOccupation(value === "変更後" ? "qa" : "sre"),
            ],
        ])(
            "%sを保存中に編集したときは、受け付けられなかった失敗を残さず、通信の失敗は残すこと",
            async (_, entryId, edit) => {
                const saveEntry = renderSaveEntry();
                const failWhileEditing = async (error: ApiError) => {
                    edit("変更後");
                    const { fail } = holdResponse();
                    const saving = saveEntry(entryId);
                    await vi.waitFor(() => expect(store().savingEntryId).toBe(entryId));
                    edit("保存中の変更");
                    fail(error);
                    await saving;
                };

                await failWhileEditing(apiError(400));
                expect(store().saveFailures).toEqual({});

                await failWhileEditing(apiError(503));
                expect(store().saveFailures).toEqual({ [entryId]: "connection" });
            },
        );

        it("基本情報の保存中に職歴だけを編集したときは、基本情報の失敗を残すこと", async () => {
            store().updateResume({ lastName: "変更後" });
            const { fail } = holdResponse();
            const saving = renderSaveEntry()(BASIC_INFO_ENTRY_ID);
            await vi.waitFor(() => expect(store().savingEntryId).toBe(BASIC_INFO_ENTRY_ID));

            store().updateEntry("careers", "career-1", { companyName: "変更後" });
            fail(apiError(400));
            await saving;

            expect(store().saveFailures).toEqual({ [BASIC_INFO_ENTRY_ID]: "rejected" });
        });

        it("受け付けられなかった職務要約の理由を、職務要約の欄に残すこと", async () => {
            const errors = { summary: ["職務要約は400文字以内で入力してください。"] };
            vi.mocked(protectedFetch).mockRejectedValue(apiError(400, errors));
            store().updateSummary("変更後");

            await renderSaveEntry()(SUMMARY_ENTRY_ID);

            expect(store().getEntryErrors(SUMMARY_ENTRY_ID)).toEqual(errors);
            expect(store().saveFailures).toEqual({ [SUMMARY_ENTRY_ID]: "rejected" });
        });

        it("受け付けられなかった稼働条件の理由を、稼働条件の欄に残すこと", async () => {
            const errors = { desiredRate: ["希望単価は50文字以内で入力してください。"] };
            vi.mocked(protectedFetch).mockRejectedValue(apiError(400, errors));
            store().updateWorkingConditions({ desiredRate: "変更後" });

            await renderSaveEntry()(WORKING_CONDITIONS_ENTRY_ID);

            expect(store().getEntryErrors(WORKING_CONDITIONS_ENTRY_ID)).toEqual(errors);
            expect(store().saveFailures).toEqual({ [WORKING_CONDITIONS_ENTRY_ID]: "rejected" });
        });

        it("オフラインのときは、要求を送らずに失敗として残すこと", async () => {
            onlineManager.setOnline(false);
            store().updateEntry("careers", "career-1", { companyName: "変更後" });

            await renderSaveEntry()("career-1");

            expect(protectedFetch).not.toHaveBeenCalled();
            expect(store().saveFailures).toEqual({ "career-1": "connection" });
        });
    });

    describe("保存した項目がサーバーに無いとき", () => {
        it("その項目を外し、ほかの項目の未保存の入力を残すこと", async () => {
            store().updateEntry("careers", "career-1", { companyName: "消える入力" });
            store().updateEntry("selfPromotions", "self-1", { content: "入力中の内容" });
            vi.mocked(protectedFetch)
                .mockRejectedValueOnce(apiError(404))
                .mockResolvedValueOnce(createApiResponse({ ...fullResume(), careers: [] }) as never);

            await renderSaveEntry()("career-1");

            expect(store().resume?.careers).toEqual([]);
            expect(store().resume?.selfPromotions[0].content).toBe("入力中の内容");
            expect([...store().dirtyEntryIds]).toEqual(["self-1"]);
            expect(store().saveFailures).toEqual({});
        });
    });

    it("会社名の保存で書き換わった未保存のプロジェクトを、変更後の会社名で保存すること", async () => {
        const { companyName: oldName } = fullResume().careers[0];
        store().updateSection("projects", [{ ...fullResume().projects[0], companyName: oldName }]);
        store().updateEntry("projects", "project-1", { name: "入力中の名前" });
        store().updateEntry("careers", "career-1", { companyName: "新しい会社" });
        const saved = fullResume();
        saved.careers[0].companyName = "新しい会社";
        saved.projects[0].companyName = "新しい会社";
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse(saved) as never);
        const saveEntry = renderSaveEntry();

        await saveEntry("career-1");
        expect([...store().dirtyEntryIds]).toEqual(["project-1"]);
        await saveEntry("project-1");

        expect(readRequest(protectedFetch, 1).body).toMatchObject({ companyName: "新しい会社", name: "入力中の名前" });
        expect(store().saveFailures).toEqual({});
        expect(store().isDirty).toBe(false);
    });

    describe("保存しないとき", () => {
        it("ほかの保存が進行中か、IDのエントリーが無いか、別の職務経歴書を開いているときは、送らないこと", async () => {
            const saveEntry = renderSaveEntry();

            await saveEntry("career-99");
            store().startSaving("project-1");
            await saveEntry("career-1");
            expect(store().savingEntryId).toBe("project-1");
            store().finishSaving();
            store().initializeResume({ ...fullResume(), id: "resume-2" });
            await saveEntry("career-1");

            expect(protectedFetch).not.toHaveBeenCalled();
        });
    });

    describe("応答を待つ間に別の職務経歴書を開いたとき", () => {
        const other = (): Resume => ({ ...fullResume(), id: "resume-2", resumeName: "別の職務経歴書" });

        it.each([BASIC_INFO_ENTRY_ID, SUMMARY_ENTRY_ID, ...listCases.map(({ id }) => id)])(
            "%s の保存が成功しても、開いた職務経歴書のデータと未保存の印を変えないこと",
            async (entryId) => {
                store().addDirtyEntryId(entryId);
                const { respond } = holdResponse();
                const saving = renderSaveEntry()(entryId);
                await vi.waitFor(() => expect(store().savingEntryId).toBe(entryId));

                store().initializeResume(other());
                store().addDirtyEntryId(entryId);
                respond(createApiResponse({ ...fullResume(), updatedAt: SAVED_AT }));
                await saving;

                expect(store().resume).toEqual(other());
                expect([...store().dirtyEntryIds]).toEqual([entryId]);
                expect(store().savedCompanyNames).toEqual({});
                expect(store().savingEntryId).toBeNull();
            },
        );

        it.each(listCases)("$section の作成が成功しても、開いた職務経歴書のデータを変えないこと", async ({ key }) => {
            store().updateSection(key, [{ ...fullResume()[key][0], id: TEMP_ID }] as never);
            const { respond } = holdResponse();
            const saving = renderSaveEntry()(TEMP_ID);
            await vi.waitFor(() => expect(store().savingEntryId).toBe(TEMP_ID));

            store().initializeResume(other());
            respond(createApiResponse(fullResume()));
            await saving;

            expect(store().resume).toEqual(other());
        });

        it("保存した項目がサーバーに無くても、開いた職務経歴書のデータを変えないこと", async () => {
            store().addDirtyEntryId("career-1");
            const { fail } = holdResponse();
            const saving = renderSaveEntry()("career-1");
            await vi.waitFor(() => expect(store().savingEntryId).toBe("career-1"));

            store().initializeResume(other());
            vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse(fullResume()) as never);
            fail(apiError(404));
            await saving;

            expect(protectedFetch).toHaveBeenCalledTimes(2);
            expect(store().resume).toEqual(other());
        });

        it("保存が失敗しても、開いた職務経歴書の失敗として残さないこと", async () => {
            store().addDirtyEntryId("career-1");
            const { fail } = holdResponse();
            const saving = renderSaveEntry()("career-1");
            await vi.waitFor(() => expect(store().savingEntryId).toBe("career-1"));

            store().initializeResume(other());
            store().addDirtyEntryId("career-1");
            fail(apiError(503));
            await saving;

            expect(store().saveFailures).toEqual({});
        });
    });
});
