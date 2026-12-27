import type { Career, Resume } from "@/features/resume";
import {
    BASIC_INFO_ENTRY_ID,
    OCCUPATION_ENTRY_ID,
    SUMMARY_ENTRY_ID,
    useResumeStore,
    WORKING_CONDITIONS_ENTRY_ID,
} from "@/features/resume";
import { useUserAuthStore } from "@/stores";
import type { User } from "@/types";

describe("useResumeStore", () => {
    const mockResume: Resume = {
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
                companyName: "株式会社テスト",
                startDate: "2020-04",
                endDate: "2023-12",
                active: false,
                contractType: "employee",
            },
            {
                id: "career-2",
                companyName: "株式会社サンプル",
                startDate: "2024-01",
                endDate: null,
                active: true,
                contractType: "employee",
            },
        ],
        projects: [
            {
                id: "project-1",
                companyName: "株式会社テスト",
                startDate: "2020-04-01",
                endDate: "2021-03-31",
                active: false,
                name: "テストプロジェクト",
                overview: "テストプロジェクトの概要",
                url: "",
                scale: "",
                additionalProcesses: [],
                teamComp: "5名",
                role: "バックエンドエンジニア",
                achievement: "パフォーマンス改善",
                process: {
                    requirements: true,
                    basicDesign: true,
                    detailedDesign: true,
                    implementation: true,
                    integrationTest: true,
                    systemTest: false,
                    maintenance: false,
                },
                techStack: {
                    frontend: {
                        languages: ["TypeScript"],
                        frameworks: ["React"],
                        libraries: [],
                        buildTools: [],
                        packageManagers: ["npm"],
                        linters: ["ESLint"],
                        formatters: ["Prettier"],
                        testingTools: ["Jest"],
                    },
                    backend: {
                        languages: ["Go"],
                        frameworks: ["Echo"],
                        libraries: [],
                        buildTools: [],
                        packageManagers: [],
                        linters: [],
                        formatters: [],
                        testingTools: [],
                        ormTools: [],
                        auth: [],
                    },
                    infrastructure: {
                        clouds: ["AWS"],
                        operatingSystems: ["Linux"],
                        containers: ["Docker"],
                        databases: ["PostgreSQL"],
                        webServers: [],
                        ciCdTools: [],
                        iacTools: [],
                        monitoringTools: [],
                        loggingTools: [],
                    },
                    tools: {
                        sourceControls: ["Git"],
                        projectManagements: [],
                        communicationTools: [],
                        documentationTools: [],
                        apiDevelopmentTools: [],
                        designTools: [],
                        editors: ["VSCode"],
                        developmentEnvironments: [],
                    },
                },
            },
        ],
        certifications: [
            {
                id: "cert-1",
                name: "基本情報技術者",
                date: "2020-06-01",
            },
        ],
        portfolios: [
            {
                id: "portfolio-1",
                name: "個人ブログ",
                overview: "技術ブログ",
                techStack: "Next.js, Vercel",
                link: "https://example.com/blog",
            },
        ],
        snsPlatforms: [
            {
                id: "snsPlatform-1",
                name: "GitHub",
                link: "https://github.com/example",
            },
        ],
        selfPromotions: [
            {
                id: "pr-1",
                title: "技術への取り組み",
                content: "新しい技術を積極的に学んでいます。",
            },
        ],
    };

    beforeEach(() => {
        useResumeStore.getState().clearResume();
    });

    describe("初期状態", () => {
        it("初期状態でactiveSectionがbasicInfo、resumeがnull、isDirtyがfalseであること", () => {
            const { activeSection, resume, isDirty, activeEntryId, dirtyEntryIds } = useResumeStore.getState();
            expect(activeSection).toBe("basicInfo");
            expect(resume).toBeNull();
            expect(isDirty).toBe(false);
            expect(activeEntryId).toBeNull();
            expect(dirtyEntryIds.size).toBe(0);
        });

        it("初期状態でactiveEntryIdsBySectionがすべてnullであること", () => {
            const { activeEntryIdsBySection } = useResumeStore.getState();
            expect(activeEntryIdsBySection.career).toBeNull();
            expect(activeEntryIdsBySection.project).toBeNull();
            expect(activeEntryIdsBySection.certification).toBeNull();
            expect(activeEntryIdsBySection.portfolio).toBeNull();
            expect(activeEntryIdsBySection.snsPlatform).toBeNull();
            expect(activeEntryIdsBySection.selfPromotion).toBeNull();
        });
    });

    describe("setActiveSection", () => {
        it("setActiveSectionでセクションを切り替えられること", () => {
            useResumeStore.getState().setActiveSection("career");

            const { activeSection } = useResumeStore.getState();
            expect(activeSection).toBe("career");
        });

        it("セクション切り替え時にactiveEntryIdが更新されること", () => {
            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");
            expect(useResumeStore.getState().activeEntryId).toBe("career-1");

            useResumeStore.getState().setActiveSection("project");
            expect(useResumeStore.getState().activeEntryId).toBeNull();

            useResumeStore.getState().setActiveSection("career");
            expect(useResumeStore.getState().activeEntryId).toBe("career-1");
        });

        it("basicInfoセクションではactiveEntryIdがnullになること", () => {
            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");

            useResumeStore.getState().setActiveSection("basicInfo");
            expect(useResumeStore.getState().activeEntryId).toBeNull();
        });
    });

    describe("setActiveEntryId", () => {
        it("setActiveEntryIdでエントリーIDを設定できること", () => {
            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");

            const { activeEntryId, activeEntryIdsBySection } = useResumeStore.getState();
            expect(activeEntryId).toBe("career-1");
            expect(activeEntryIdsBySection.career).toBe("career-1");
        });

        it("basicInfoセクションではsetActiveEntryIdが無視されること", () => {
            useResumeStore.getState().setActiveSection("basicInfo");
            useResumeStore.getState().setActiveEntryId("some-id");

            const { activeEntryId } = useResumeStore.getState();
            expect(activeEntryId).toBeNull();
        });

        it("異なるセクションごとに異なるエントリーIDを保持できること", () => {
            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");

            useResumeStore.getState().setActiveSection("project");
            useResumeStore.getState().setActiveEntryId("project-1");

            useResumeStore.getState().setActiveSection("certification");
            useResumeStore.getState().setActiveEntryId("cert-1");

            const { activeEntryIdsBySection } = useResumeStore.getState();
            expect(activeEntryIdsBySection.career).toBe("career-1");
            expect(activeEntryIdsBySection.project).toBe("project-1");
            expect(activeEntryIdsBySection.certification).toBe("cert-1");
        });
    });

    describe("syncResumeFromServer", () => {
        it("現在のセクションを維持し、存在しなくなったactive entryを解除してサーバーデータに同期すること", () => {
            useResumeStore.getState().initializeResume(mockResume);
            useResumeStore.getState().setActiveSection("project");
            useResumeStore.getState().setActiveEntryId("project-1");
            useResumeStore.getState().addDirtyEntryId("project-1");
            useResumeStore.getState().setEntryErrors("project-1", { name: ["エラー"] });

            const syncedResume: Resume = {
                ...mockResume,
                updatedAt: "2024-02-01T00:00:00.000Z",
                projects: [],
            };

            useResumeStore.getState().syncResumeFromServer(syncedResume);

            const state = useResumeStore.getState();
            expect(state.resume).toEqual(syncedResume);
            expect(state.activeSection).toBe("project");
            expect(state.activeEntryId).toBeNull();
            expect(state.activeEntryIdsBySection.project).toBeNull();
            expect(state.isDirty).toBe(false);
            expect(state.dirtyEntryIds.size).toBe(0);
            expect(state.errorsByEntryId).toEqual({});
        });

        it("サーバーから消えたエントリーだけを外し、ほかの未保存の入力と記録を残すこと", () => {
            const store = () => useResumeStore.getState();
            const [career] = mockResume.careers;
            const server: Resume = {
                ...mockResume,
                resumeName: "サーバーの名前",
                careers: [
                    { ...career, id: "career-kept", companyName: "サーバーの会社" },
                    { ...career, id: "career-clean", companyName: "サーバーの新しい会社" },
                ],
            };
            store().initializeResume({
                ...mockResume,
                careers: ["career-gone", "career-kept", "career-clean"].map((id) => ({ ...career, id })),
            });
            store().updateResume({ lastName: "入力中の姓" });
            store().updateEntry("careers", "career-gone", { companyName: "消える入力" });
            store().updateEntry("careers", "career-kept", { companyName: "入力中の会社" });
            store().updateSection("selfPromotions", [
                { id: "temp_1", title: "入力中の自己PR", content: "" },
                ...mockResume.selfPromotions,
            ]);
            store().setActiveSection("career");
            store().setActiveEntryId("career-gone");
            store().setActiveSection("selfPromotion");
            store().setActiveEntryId("temp_1");
            ["career-gone", "career-kept"].forEach((id) => {
                store().setEntryErrors(id, { companyName: ["エラー"] });
                store().setSaveFailure(id, "rejected");
            });

            store().syncResumeFromServer(server);

            const state = store();
            expect(state.resume?.lastName).toBe("入力中の姓");
            expect(state.resume?.careers.map(({ id, companyName }) => [id, companyName])).toEqual([
                ["career-kept", "入力中の会社"],
                ["career-clean", "サーバーの新しい会社"],
            ]);
            expect(state.resume?.selfPromotions.map(({ id }) => id)).toEqual([
                "temp_1",
                ...server.selfPromotions.map(({ id }) => id),
            ]);
            expect(state.activeEntryId).toBe("temp_1");
            expect(state.activeEntryIdsBySection.career).toBeNull();
            expect(state.isDirty).toBe(true);
            expect([...state.dirtyEntryIds].sort()).toEqual([BASIC_INFO_ENTRY_ID, "career-kept", "temp_1"].sort());
            expect(state.errorsByEntryId).toEqual({ "career-kept": { companyName: ["エラー"] } });
            expect(state.saveFailures).toEqual({ "career-kept": "rejected" });
        });

        it("職務要約が未保存のときだけ、入力と記録を残すこと", () => {
            const store = () => useResumeStore.getState();
            const server = { ...mockResume, resumeName: "サーバーの名前", summary: "サーバーの要約" };
            store().initializeResume(mockResume);
            store().updateSummary("入力中の要約");
            store().setSaveFailure(SUMMARY_ENTRY_ID, "connection");

            store().syncResumeFromServer(server);

            expect(store().resume).toMatchObject({ resumeName: "サーバーの名前", summary: "入力中の要約" });
            expect([...store().dirtyEntryIds]).toEqual([SUMMARY_ENTRY_ID]);
            expect(store().saveFailures).toEqual({ [SUMMARY_ENTRY_ID]: "connection" });

            store().removeDirtyEntryId(SUMMARY_ENTRY_ID);
            store().syncResumeFromServer(server);

            expect(store().resume?.summary).toBe("サーバーの要約");
            expect(store().saveFailures).toEqual({});
        });

        it("未保存の職種は残し、保存したあとはサーバーの値にすること", () => {
            const store = () => useResumeStore.getState();
            const server = { ...mockResume, occupation: "backend" as const };
            store().initializeResume(mockResume);
            store().updateOccupation("qa");

            store().syncResumeFromServer(server);
            expect(store().resume?.occupation).toBe("qa");

            store().removeDirtyEntryId(OCCUPATION_ENTRY_ID);
            store().syncResumeFromServer(server);
            expect(store().resume?.occupation).toBe("backend");
        });

        it("未保存の稼働条件は残し、保存したあとはサーバーの値にすること", () => {
            const store = () => useResumeStore.getState();
            const server = {
                ...mockResume,
                workingConditions: { ...mockResume.workingConditions, desiredRate: "サーバーの単価" },
            };
            store().initializeResume(mockResume);
            store().updateWorkingConditions({ desiredRate: "入力中の単価" });

            store().syncResumeFromServer(server);

            expect(store().resume?.workingConditions.desiredRate).toBe("入力中の単価");
            expect([...store().dirtyEntryIds]).toEqual([WORKING_CONDITIONS_ENTRY_ID]);

            store().removeDirtyEntryId(WORKING_CONDITIONS_ENTRY_ID);
            store().syncResumeFromServer(server);

            expect(store().resume?.workingConditions.desiredRate).toBe("サーバーの単価");
        });

        it("基本情報が未保存でないときは、基本情報をサーバーの値にすること", () => {
            useResumeStore.getState().initializeResume(mockResume);

            useResumeStore.getState().syncResumeFromServer({ ...mockResume, resumeName: "サーバーの名前" });

            expect(useResumeStore.getState().resume?.resumeName).toBe("サーバーの名前");
        });
    });

    describe("setResume", () => {
        it("setResumeで職務経歴書を設定しisDirtyがfalseになること", () => {
            useResumeStore.getState().setResume(mockResume);

            const { resume, isDirty } = useResumeStore.getState();
            expect(resume).toEqual(mockResume);
            expect(isDirty).toBe(false);
        });

        it("isDirtyがtrueの状態でsetResumeを呼ぶとisDirtyがfalseになること", () => {
            useResumeStore.getState().setResume(mockResume);
            useResumeStore.getState().updateResume({ resumeName: "更新された職務経歴書" });
            expect(useResumeStore.getState().isDirty).toBe(true);

            useResumeStore.getState().setResume(mockResume);
            expect(useResumeStore.getState().isDirty).toBe(false);
        });
    });

    describe("initializeResume", () => {
        it("initializeResumeで職務経歴書と状態を初期化できること", () => {
            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");

            useResumeStore.getState().initializeResume(mockResume);

            const { resume, isDirty, activeSection, activeEntryId, dirtyEntryIds } = useResumeStore.getState();
            expect(resume).toEqual(mockResume);
            expect(isDirty).toBe(false);
            expect(activeSection).toBe("basicInfo");
            expect(activeEntryId).toBeNull();
            expect(dirtyEntryIds.size).toBe(0);
        });

        it("initializeResumeでactiveEntryIdsBySectionがリセットされること", () => {
            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");

            useResumeStore.getState().initializeResume(mockResume);

            const { activeEntryIdsBySection } = useResumeStore.getState();
            expect(activeEntryIdsBySection.career).toBeNull();
            expect(activeEntryIdsBySection.project).toBeNull();
        });
    });

    describe("updateResume", () => {
        it("updateResumeで職務経歴書を部分更新できること", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().updateResume({
                resumeName: "更新された職務経歴書",
                lastName: "鈴木",
            });

            const { resume, isDirty } = useResumeStore.getState();
            expect(useResumeStore.getState().dirtyEntryIds.has(BASIC_INFO_ENTRY_ID)).toBe(true);
            expect(resume?.resumeName).toBe("更新された職務経歴書");
            expect(resume?.lastName).toBe("鈴木");
            expect(resume?.firstName).toBe("太郎"); // 変更されていない
            expect(isDirty).toBe(true);
        });

        it("resumeがnullの場合updateResumeを呼んでもresumeはnullで、isDirtyがtrueになること", () => {
            useResumeStore.getState().updateResume({ resumeName: "テスト" });

            const { resume, isDirty } = useResumeStore.getState();
            expect(resume).toBeNull();
            expect(isDirty).toBe(true);
        });
    });

    describe("updateSummary", () => {
        it("職務要約だけを変えて未保存にし、職務要約の失敗の記録だけを消すこと", () => {
            const store = () => useResumeStore.getState();
            store().initializeResume(mockResume);
            store().setSaveFailure(SUMMARY_ENTRY_ID, "rejected");
            store().setSaveFailure(BASIC_INFO_ENTRY_ID, "rejected");

            store().updateSummary("変更後");

            expect(store().resume).toEqual({ ...mockResume, summary: "変更後" });
            expect([...store().dirtyEntryIds]).toEqual([SUMMARY_ENTRY_ID]);
            expect(store().isDirty).toBe(true);
            expect(store().saveFailures).toEqual({ [BASIC_INFO_ENTRY_ID]: "rejected" });
        });

        it("職務経歴書を読み込んでいないときは、職務経歴書を作らないこと", () => {
            useResumeStore.getState().updateSummary("変更後");

            expect(useResumeStore.getState().resume).toBeNull();
        });

        it("職務要約のセクションでは、選択中のエントリーを持たないこと", () => {
            useResumeStore.getState().setActiveSection("summary");
            useResumeStore.getState().setActiveEntryId("career-1");

            const { activeEntryId, activeEntryIdsBySection } = useResumeStore.getState();
            expect(activeEntryId).toBeNull();
            expect(Object.values(activeEntryIdsBySection)).toEqual([null, null, null, null, null, null]);
        });
    });

    describe("updateWorkingConditions", () => {
        it("渡した項目だけを変えて未保存にし、稼働条件の失敗の記録だけを消すこと", () => {
            const store = () => useResumeStore.getState();
            store().initializeResume(mockResume);
            store().setSaveFailure(WORKING_CONDITIONS_ENTRY_ID, "rejected");
            store().setSaveFailure(BASIC_INFO_ENTRY_ID, "rejected");

            store().updateWorkingConditions({ availableDays: "週3日" });
            store().updateWorkingConditions({ desiredRate: "月60万円" });

            expect(store().resume).toEqual({
                ...mockResume,
                workingConditions: {
                    ...mockResume.workingConditions,
                    availableDays: "週3日",
                    desiredRate: "月60万円",
                },
            });
            expect([...store().dirtyEntryIds]).toEqual([WORKING_CONDITIONS_ENTRY_ID]);
            expect(store().saveFailures).toEqual({ [BASIC_INFO_ENTRY_ID]: "rejected" });
        });

        it("職務経歴書を読み込んでいないときは、職務経歴書を作らないこと", () => {
            useResumeStore.getState().updateWorkingConditions({ availableDays: "週3日" });

            expect(useResumeStore.getState().resume).toBeNull();
        });
    });

    describe("updateResumeFromServer", () => {
        it("updateResumeFromServerで職務経歴書を部分更新でき、isDirtyは変更されないこと", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().updateResume({ resumeName: "ローカル更新" });
            expect(useResumeStore.getState().isDirty).toBe(true);

            useResumeStore.getState().updateResumeFromServer({ lastName: "佐藤" });

            const { resume, isDirty } = useResumeStore.getState();
            expect(resume?.resumeName).toBe("ローカル更新");
            expect(resume?.lastName).toBe("佐藤");
            expect(isDirty).toBe(true);
        });

        it("resumeがnullの場合updateResumeFromServerを呼んでもresumeがnullのままで、isDirtyは変更されないこと", () => {
            expect(useResumeStore.getState().resume).toBeNull();
            expect(useResumeStore.getState().isDirty).toBe(false);

            useResumeStore.getState().updateResumeFromServer({ resumeName: "サーバー更新" });

            const { resume, isDirty } = useResumeStore.getState();
            expect(resume).toBeNull();
            expect(isDirty).toBe(false);
        });
    });

    describe("updateSection", () => {
        it("updateSectionでセクションデータを更新できること", () => {
            useResumeStore.getState().setResume(mockResume);

            const newCareers: Career[] = [
                {
                    id: "career-3",
                    companyName: "新しい会社",
                    startDate: "2024-06",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
            ];

            useResumeStore.getState().updateSection("careers", newCareers);

            const { resume, isDirty } = useResumeStore.getState();
            expect(resume?.careers).toEqual(newCareers);
            expect(isDirty).toBe(true);
        });

        it("updateSectionで新規エントリーがdirtyEntryIdsに追加されること", () => {
            useResumeStore.getState().setResume(mockResume);

            const newCareers: Career[] = [
                ...mockResume.careers,
                {
                    id: "career-new",
                    companyName: "新しい会社",
                    startDate: "2024-06",
                    endDate: null,
                    active: true,
                    contractType: "employee",
                },
            ];

            useResumeStore.getState().updateSection("careers", newCareers);

            const { dirtyEntryIds } = useResumeStore.getState();
            expect(dirtyEntryIds.has("career-new")).toBe(true);
            expect(dirtyEntryIds.has("career-1")).toBe(false); // 既存のIDは追加されない
        });

        it("resumeがnullの場合updateSectionを呼んでもresumeがnullのままであること", () => {
            useResumeStore.getState().updateSection("careers", []);

            const { resume } = useResumeStore.getState();
            expect(resume).toBeNull();
        });
    });

    describe("updateEntry", () => {
        it("updateEntryで特定のエントリーを更新できること", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().updateEntry("careers", "career-1", {
                companyName: "更新された会社名",
            });

            const { resume, isDirty } = useResumeStore.getState();
            const updatedCareer = resume?.careers.find((c) => c.id === "career-1");
            expect(updatedCareer?.companyName).toBe("更新された会社名");
            expect(updatedCareer?.startDate).toBe("2020-04"); // 変更されていない
            expect(isDirty).toBe(true);
        });

        it("updateEntryでentryIdがdirtyEntryIdsに追加されること", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().updateEntry("careers", "career-1", {
                companyName: "更新された会社名",
            });

            const { dirtyEntryIds } = useResumeStore.getState();
            expect(dirtyEntryIds.has("career-1")).toBe(true);
        });

        it("存在しないエントリーIDを指定しても他のエントリーに影響しないこと", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().updateEntry("careers", "non-existent-id", {
                companyName: "存在しないID",
            });

            const { resume } = useResumeStore.getState();
            expect(resume?.careers).toEqual(mockResume.careers);
        });

        it("resumeがnullの場合updateEntryを呼んでもresumeがnullのままで、isDirtyは変更されないこと", () => {
            useResumeStore.getState().updateEntry("careers", "career-1", {
                companyName: "テスト",
            });

            const { resume, isDirty } = useResumeStore.getState();
            expect(resume).toBeNull();
            expect(isDirty).toBe(false);
        });
    });

    describe("removeEntry", () => {
        it("removeEntryで特定エントリーを削除でき、dirtyEntryIdsからも削除され、ほかに未保存が無ければisDirtyがfalseになること", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().updateEntry("careers", "career-1", { companyName: "更新" });
            expect(useResumeStore.getState().dirtyEntryIds.has("career-1")).toBe(true);
            expect(useResumeStore.getState().isDirty).toBe(true);
            useResumeStore.getState().removeEntry("careers", "career-1");

            const { resume, dirtyEntryIds, isDirty } = useResumeStore.getState();
            expect(resume?.careers.find((c) => c.id === "career-1")).toBeUndefined();
            expect(resume?.careers.find((c) => c.id === "career-2")).toBeDefined();
            expect(dirtyEntryIds.has("career-1")).toBe(false);
            expect(isDirty).toBe(false);
        });

        it("resumeがnullの場合removeEntryを呼んでもresumeがnullのままであること", () => {
            useResumeStore.getState().removeEntry("careers", "career-1");
            expect(useResumeStore.getState().resume).toBeNull();
        });
    });

    describe("clearResume", () => {
        it("clearResumeですべての状態がリセットされること", () => {
            useResumeStore.getState().setResume(mockResume);
            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");
            useResumeStore.getState().updateResume({ resumeName: "更新" });

            useResumeStore.getState().clearResume();

            const { resume, activeSection, activeEntryId, isDirty, dirtyEntryIds, activeEntryIdsBySection } =
                useResumeStore.getState();
            expect(resume).toBeNull();
            expect(activeSection).toBe("basicInfo");
            expect(activeEntryId).toBeNull();
            expect(isDirty).toBe(false);
            expect(dirtyEntryIds.size).toBe(0);
            expect(activeEntryIdsBySection.career).toBeNull();
        });
    });

    describe("addDirtyEntryId / removeDirtyEntryId", () => {
        it("addDirtyEntryIdでdirtyEntryIdsに追加でき、isDirtyがtrueになること", () => {
            expect(useResumeStore.getState().isDirty).toBe(false);
            expect(useResumeStore.getState().dirtyEntryIds.size).toBe(0);

            useResumeStore.getState().addDirtyEntryId("career-1");

            const { dirtyEntryIds, isDirty } = useResumeStore.getState();
            expect(dirtyEntryIds.has("career-1")).toBe(true);
            expect(isDirty).toBe(true);
        });

        it("removeDirtyEntryIdでdirtyEntryIdsから削除でき、未保存が残る間はisDirtyがtrueのままであること", () => {
            useResumeStore.getState().addDirtyEntryId("career-1");
            useResumeStore.getState().addDirtyEntryId("career-2");

            useResumeStore.getState().removeDirtyEntryId("career-1");

            const { dirtyEntryIds, isDirty } = useResumeStore.getState();
            expect(dirtyEntryIds.has("career-1")).toBe(false);
            expect(dirtyEntryIds.has("career-2")).toBe(true);
            expect(isDirty).toBe(true);

            useResumeStore.getState().removeDirtyEntryId("career-2");
            expect(useResumeStore.getState().isDirty).toBe(false);
        });
    });

    describe("clearDirtyEntryIds", () => {
        it("clearDirtyEntryIdsで指定したエントリーIDを削除できること", () => {
            useResumeStore.getState().setResume(mockResume);
            useResumeStore.getState().updateEntry("careers", "career-1", { companyName: "更新1" });
            useResumeStore.getState().updateEntry("careers", "career-2", { companyName: "更新2" });
            useResumeStore.getState().updateEntry("projects", "project-1", { name: "更新プロジェクト" });

            expect(useResumeStore.getState().dirtyEntryIds.has("career-1")).toBe(true);
            expect(useResumeStore.getState().dirtyEntryIds.has("career-2")).toBe(true);
            expect(useResumeStore.getState().dirtyEntryIds.has("project-1")).toBe(true);

            useResumeStore.getState().clearDirtyEntryIds(["career-1", "project-1"]);

            const { dirtyEntryIds } = useResumeStore.getState();
            expect(dirtyEntryIds.has("career-1")).toBe(false);
            expect(dirtyEntryIds.has("career-2")).toBe(true);
            expect(dirtyEntryIds.has("project-1")).toBe(false);
        });

        it("存在しないIDを指定してもエラーにならないこと", () => {
            useResumeStore.getState().setResume(mockResume);
            useResumeStore.getState().updateEntry("careers", "career-1", { companyName: "更新" });

            useResumeStore.getState().clearDirtyEntryIds(["non-existent-id"]);

            const { dirtyEntryIds } = useResumeStore.getState();
            expect(dirtyEntryIds.has("career-1")).toBe(true);
        });
    });

    describe("複合シナリオ", () => {
        it("セクション間を移動してもそれぞれのactiveEntryIdが保持されること", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().setActiveSection("career");
            useResumeStore.getState().setActiveEntryId("career-1");

            useResumeStore.getState().setActiveSection("project");
            useResumeStore.getState().setActiveEntryId("project-1");

            useResumeStore.getState().setActiveSection("certification");
            useResumeStore.getState().setActiveEntryId("cert-1");

            useResumeStore.getState().setActiveSection("career");
            expect(useResumeStore.getState().activeEntryId).toBe("career-1");

            useResumeStore.getState().setActiveSection("project");
            expect(useResumeStore.getState().activeEntryId).toBe("project-1");

            useResumeStore.getState().setActiveSection("certification");
            expect(useResumeStore.getState().activeEntryId).toBe("cert-1");
        });

        it("複数のセクションを更新した場合すべての変更が反映されること", () => {
            useResumeStore.getState().setResume(mockResume);

            useResumeStore.getState().updateEntry("careers", "career-1", { companyName: "更新会社" });
            useResumeStore.getState().updateEntry("projects", "project-1", { name: "更新プロジェクト" });
            useResumeStore.getState().updateEntry("certifications", "cert-1", { name: "更新資格" });

            const { resume, dirtyEntryIds } = useResumeStore.getState();
            expect(resume?.careers.find((c) => c.id === "career-1")?.companyName).toBe("更新会社");
            expect(resume?.projects.find((p) => p.id === "project-1")?.name).toBe("更新プロジェクト");
            expect(resume?.certifications.find((c) => c.id === "cert-1")?.name).toBe("更新資格");
            expect(dirtyEntryIds.size).toBe(3);
        });

        it("全セクションタイプに対してupdateSectionが正しく動作すること", () => {
            useResumeStore.getState().setResume(mockResume);

            const sectionTests: Array<{
                section: "careers" | "projects" | "certifications" | "portfolios" | "snsPlatforms" | "selfPromotions";
                data: unknown[];
            }> = [
                { section: "careers", data: [] },
                { section: "projects", data: [] },
                { section: "certifications", data: [] },
                { section: "portfolios", data: [] },
                { section: "snsPlatforms", data: [] },
                { section: "selfPromotions", data: [] },
            ];

            for (const { section, data } of sectionTests) {
                useResumeStore.getState().updateSection(section, data as never);
                expect(useResumeStore.getState().resume?.[section]).toEqual(data);
            }
        });
    });

    describe("保存の状態", () => {
        const store = () => useResumeStore.getState();

        beforeEach(() => {
            store().clearResume();
            store().initializeResume(mockResume);
        });

        it("保存を始めると前の失敗を消し、終わると保存中のエントリーを無しにすること", () => {
            store().setSaveFailure("career-1", "connection");
            store().setSaveFailure("career-2", "rejected");

            store().startSaving("career-1");
            expect(store().savingEntryId).toBe("career-1");
            expect(store().saveFailures).toEqual({ "career-2": "rejected" });

            store().finishSaving();
            expect(store().savingEntryId).toBeNull();
        });

        it("編集か削除をしたエントリーの失敗だけを消すこと", () => {
            store().setSaveFailure(BASIC_INFO_ENTRY_ID, "rejected");
            store().setSaveFailure("career-1", "rejected");
            store().setSaveFailure("career-2", "rejected");

            store().updateResume({ lastName: "鈴木" });
            expect(Object.keys(store().saveFailures)).toEqual(["career-1", "career-2"]);

            store().updateEntry("careers", "career-1", { companyName: "変更後" });
            expect(Object.keys(store().saveFailures)).toEqual(["career-2"]);

            store().removeEntry("careers", "career-2");
            expect(store().saveFailures).toEqual({});
        });

        it.each([
            ["読み込み", () => store().initializeResume(mockResume)],
            ["サーバーのデータへの同期", () => store().syncResumeFromServer(mockResume)],
            ["クリア", () => store().clearResume()],
            ["失敗の記録の削除", () => store().clearSaveFailures()],
        ])("%sで、すべての失敗を消すこと", (_, run) => {
            store().setSaveFailure("career-1", "connection");

            run();

            expect(store().saveFailures).toEqual({});
        });
    });

    describe("replaceActiveEntryId", () => {
        const store = () => useResumeStore.getState();

        beforeEach(() => {
            store().clearResume();
            store().initializeResume(mockResume);
            store().setActiveSection("career");
        });

        it("一時的なIDのエントリーを選択しているときは、サーバーのIDに置き換えること", () => {
            store().setActiveEntryId("temp_1");

            store().replaceActiveEntryId("temp_1", "career-9");

            expect(store().activeEntryId).toBe("career-9");
        });

        it("別のタブへ移っていたときは、今の選択を変えず、元のタブに戻ると置き換えたIDを選択すること", () => {
            store().setActiveEntryId("temp_1");
            store().setActiveSection("project");
            store().setActiveEntryId("project-1");

            store().replaceActiveEntryId("temp_1", "career-9");
            expect(store().activeEntryId).toBe("project-1");

            store().setActiveSection("career");
            expect(store().activeEntryId).toBe("career-9");
        });

        it("同じタブの別のエントリーへ移っていたときは、選択を変えないこと", () => {
            store().setActiveEntryId("career-2");

            store().replaceActiveEntryId("temp_1", "career-9");

            expect(store().activeEntryId).toBe("career-2");
        });
    });

    it("ログインが終わると編集中の職務経歴書を消し、同じ利用者の情報が変わっただけでは消さないこと", () => {
        useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });
        useResumeStore.getState().initializeResume(mockResume);
        useResumeStore.getState().addDirtyEntryId("career-1");
        useResumeStore.getState().setEntryErrors("career-1", { companyName: ["誤り"] });

        useUserAuthStore.getState().updateUserInfo({ username: "new-name" });
        expect(useResumeStore.getState().resume).toEqual(mockResume);

        useUserAuthStore.getState().setLogout();

        expect(useResumeStore.getState()).toMatchObject({
            resume: null,
            activeEntryId: null,
            isDirty: false,
            dirtyEntryIds: new Set(),
            errorsByEntryId: {},
        });
    });
});
