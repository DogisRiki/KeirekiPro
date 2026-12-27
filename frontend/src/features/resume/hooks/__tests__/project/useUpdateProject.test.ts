import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { buildPayloadForEntry, TEMP_ID_PREFIX, useResumeStore, useUpdateProject } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useUpdateProject", () => {
    const wrapper = createQueryWrapper();

    const localOnlyTempId = `${TEMP_ID_PREFIX}project-temp-99`;

    const baseProject = {
        companyName: "株式会社テスト",
        startDate: "2024-01",
        endDate: null as string | null,
        active: true,
        name: "プロジェクトA",
        overview: "概要",
        url: "",
        scale: "",
        additionalProcesses: [],
        teamComp: "3名",
        role: "SE",
        achievement: "成果",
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
                libraries: ["Redux"],
                buildTools: ["Vite"],
                packageManagers: ["pnpm"],
                linters: ["ESLint"],
                formatters: ["Prettier"],
                testingTools: ["Vitest"],
            },
            backend: {
                languages: ["TypeScript"],
                frameworks: ["NestJS"],
                libraries: ["Prisma"],
                buildTools: ["tsc"],
                packageManagers: ["pnpm"],
                linters: ["ESLint"],
                formatters: ["Prettier"],
                testingTools: ["Jest"],
                ormTools: ["Prisma"],
                auth: ["JWT"],
            },
            infrastructure: {
                clouds: ["AWS"],
                operatingSystems: ["Linux"],
                containers: ["Docker"],
                databases: ["PostgreSQL"],
                webServers: ["Nginx"],
                ciCdTools: ["GitHub Actions"],
                iacTools: ["Terraform"],
                monitoringTools: ["CloudWatch"],
                loggingTools: ["CloudWatch Logs"],
            },
            tools: {
                sourceControls: ["GitHub"],
                projectManagements: ["Jira"],
                communicationTools: ["Slack"],
                documentationTools: ["Confluence"],
                apiDevelopmentTools: ["Postman"],
                designTools: ["Figma"],
                editors: ["VSCode"],
                developmentEnvironments: ["Docker Desktop"],
            },
        },
    };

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
        projects: [
            {
                id: "project-1",
                ...baseProject,
                name: "ローカル（更新対象・dirty）",
                overview: "ローカル概要1",
            },
            {
                id: "project-3",
                ...baseProject,
                name: "ローカル（別dirty）",
                overview: "ローカル概要3",
            },
            {
                id: localOnlyTempId,
                ...baseProject,
                name: "ローカルのみ（temp）",
                overview: "ローカルのみ概要",
            },
        ] as any,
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

    it("成功時はエントリエラーをクリアし、projectsをマージしてストア更新・dirty解除が実行され、通知は表示しないこと", async () => {
        const projectId = "project-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(projectId);
        useResumeStore.getState().addDirtyEntryId("project-3");
        useResumeStore.getState().addDirtyEntryId(localOnlyTempId);

        const serverResume: Resume = {
            ...localResume,
            updatedAt: "2024-02-10T00:00:00.000Z",
            projects: [
                {
                    id: "project-1",
                    ...baseProject,
                    name: "サーバー（更新後）",
                    overview: "サーバー概要1",
                },
                {
                    id: "project-2",
                    ...baseProject,
                    name: "サーバー（別エントリー）",
                    overview: "サーバー概要2",
                },
                {
                    id: "project-3",
                    ...baseProject,
                    name: "サーバー（dirtyで上書きされる想定）",
                    overview: "サーバー概要3",
                },
            ] as any,
        };

        const mockResponse = createApiResponse(serverResume, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useUpdateProject("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                projectId,
                payload: {
                    companyName: baseProject.companyName,
                    startDate: baseProject.startDate,
                    endDate: baseProject.endDate,
                    isActive: baseProject.active,
                    name: localResume.projects.find((p: any) => p.id === projectId)!.name,
                    overview: localResume.projects.find((p: any) => p.id === projectId)!.overview,
                    teamComp: baseProject.teamComp,
                    role: baseProject.role,
                    achievement: baseProject.achievement,
                    requirements: baseProject.process.requirements,
                    basicDesign: baseProject.process.basicDesign,
                    detailedDesign: baseProject.process.detailedDesign,
                    implementation: baseProject.process.implementation,
                    integrationTest: baseProject.process.integrationTest,
                    systemTest: baseProject.process.systemTest,
                    maintenance: baseProject.process.maintenance,
                    frontendLanguages: baseProject.techStack.frontend.languages,
                    frontendFrameworks: baseProject.techStack.frontend.frameworks,
                    frontendLibraries: baseProject.techStack.frontend.libraries,
                    frontendBuildTools: baseProject.techStack.frontend.buildTools,
                    frontendPackageManagers: baseProject.techStack.frontend.packageManagers,
                    frontendLinters: baseProject.techStack.frontend.linters,
                    frontendFormatters: baseProject.techStack.frontend.formatters,
                    frontendTestingTools: baseProject.techStack.frontend.testingTools,
                    backendLanguages: baseProject.techStack.backend.languages,
                    backendFrameworks: baseProject.techStack.backend.frameworks,
                    backendLibraries: baseProject.techStack.backend.libraries,
                    backendBuildTools: baseProject.techStack.backend.buildTools,
                    backendPackageManagers: baseProject.techStack.backend.packageManagers,
                    backendLinters: baseProject.techStack.backend.linters,
                    backendFormatters: baseProject.techStack.backend.formatters,
                    backendTestingTools: baseProject.techStack.backend.testingTools,
                    ormTools: baseProject.techStack.backend.ormTools,
                    auth: baseProject.techStack.backend.auth,
                    clouds: baseProject.techStack.infrastructure.clouds,
                    operatingSystems: baseProject.techStack.infrastructure.operatingSystems,
                    containers: baseProject.techStack.infrastructure.containers,
                    databases: baseProject.techStack.infrastructure.databases,
                    webServers: baseProject.techStack.infrastructure.webServers,
                    ciCdTools: baseProject.techStack.infrastructure.ciCdTools,
                    iacTools: baseProject.techStack.infrastructure.iacTools,
                    monitoringTools: baseProject.techStack.infrastructure.monitoringTools,
                    loggingTools: baseProject.techStack.infrastructure.loggingTools,
                    sourceControls: baseProject.techStack.tools.sourceControls,
                    projectManagements: baseProject.techStack.tools.projectManagements,
                    communicationTools: baseProject.techStack.tools.communicationTools,
                    documentationTools: baseProject.techStack.tools.documentationTools,
                    apiDevelopmentTools: baseProject.techStack.tools.apiDevelopmentTools,
                    designTools: baseProject.techStack.tools.designTools,
                    editors: baseProject.techStack.tools.editors,
                    developmentEnvironments: baseProject.techStack.tools.developmentEnvironments,
                },
            });
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/projects/${projectId}`,
            method: "PUT",
            body: {
                companyName: baseProject.companyName,
                startDate: baseProject.startDate,
                endDate: baseProject.endDate,
                isActive: baseProject.active,
                name: localResume.projects.find((p: any) => p.id === projectId)!.name,
                overview: localResume.projects.find((p: any) => p.id === projectId)!.overview,
                teamComp: baseProject.teamComp,
                role: baseProject.role,
                achievement: baseProject.achievement,
                requirements: baseProject.process.requirements,
                basicDesign: baseProject.process.basicDesign,
                detailedDesign: baseProject.process.detailedDesign,
                implementation: baseProject.process.implementation,
                integrationTest: baseProject.process.integrationTest,
                systemTest: baseProject.process.systemTest,
                maintenance: baseProject.process.maintenance,
                frontendLanguages: baseProject.techStack.frontend.languages,
                frontendFrameworks: baseProject.techStack.frontend.frameworks,
                frontendLibraries: baseProject.techStack.frontend.libraries,
                frontendBuildTools: baseProject.techStack.frontend.buildTools,
                frontendPackageManagers: baseProject.techStack.frontend.packageManagers,
                frontendLinters: baseProject.techStack.frontend.linters,
                frontendFormatters: baseProject.techStack.frontend.formatters,
                frontendTestingTools: baseProject.techStack.frontend.testingTools,
                backendLanguages: baseProject.techStack.backend.languages,
                backendFrameworks: baseProject.techStack.backend.frameworks,
                backendLibraries: baseProject.techStack.backend.libraries,
                backendBuildTools: baseProject.techStack.backend.buildTools,
                backendPackageManagers: baseProject.techStack.backend.packageManagers,
                backendLinters: baseProject.techStack.backend.linters,
                backendFormatters: baseProject.techStack.backend.formatters,
                backendTestingTools: baseProject.techStack.backend.testingTools,
                ormTools: baseProject.techStack.backend.ormTools,
                auth: baseProject.techStack.backend.auth,
                clouds: baseProject.techStack.infrastructure.clouds,
                operatingSystems: baseProject.techStack.infrastructure.operatingSystems,
                containers: baseProject.techStack.infrastructure.containers,
                databases: baseProject.techStack.infrastructure.databases,
                webServers: baseProject.techStack.infrastructure.webServers,
                ciCdTools: baseProject.techStack.infrastructure.ciCdTools,
                iacTools: baseProject.techStack.infrastructure.iacTools,
                monitoringTools: baseProject.techStack.infrastructure.monitoringTools,
                loggingTools: baseProject.techStack.infrastructure.loggingTools,
                sourceControls: baseProject.techStack.tools.sourceControls,
                projectManagements: baseProject.techStack.tools.projectManagements,
                communicationTools: baseProject.techStack.tools.communicationTools,
                documentationTools: baseProject.techStack.tools.documentationTools,
                apiDevelopmentTools: baseProject.techStack.tools.apiDevelopmentTools,
                designTools: baseProject.techStack.tools.designTools,
                editors: baseProject.techStack.tools.editors,
                developmentEnvironments: baseProject.techStack.tools.developmentEnvironments,
            },
            accept: DEFAULT_ACCEPT,
        });

        // マージ結果：
        // - ローカルのみのエントリー（temp）は先頭へ
        // - server projectsをベースにdirtyな project-3はローカルデータで上書き
        // - 更新対象（projectId=project-1）はローカル上書き対象から除外されるため、serverが優先
        const expectedProjects = [
            localResume.projects.find((p: any) => p.id === localOnlyTempId)!,
            serverResume.projects.find((p: any) => p.id === "project-1")!,
            serverResume.projects.find((p: any) => p.id === "project-2")!,
            localResume.projects.find((p: any) => p.id === "project-3")!,
        ];

        // clearEntryErrorsはonMutateとonSuccessで計2回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(1, projectId);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenNthCalledWith(2, projectId);

        expect(useResumeStore.getState().updateResumeFromServer).toHaveBeenCalledWith({
            projects: expectedProjects,
            updatedAt: serverResume.updatedAt,
        });
        expect(useResumeStore.getState().removeDirtyEntryId).toHaveBeenCalledWith(projectId);
        expect(useResumeStore.getState().dirtyEntryIds.has(projectId)).toBe(false);
        expect(useResumeStore.getState().isDirty).toBe(true); // ほかのエントリーが未保存のまま残る
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("失敗時はエラーレスポンスのerrorsが存在する場合に、該当エントリへエラーが設定されること", async () => {
        const projectId = "project-1";

        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(projectId);

        const mockErrorResponse: ErrorResponse = {
            message: "入力内容に誤りがあります",
            errors: {
                name: ["入力してください。"],
            },
        };
        const mockError = new ApiError(400, mockErrorResponse, new Headers());

        vi.mocked(protectedFetch).mockRejectedValueOnce(mockError);

        const { result } = renderHook(() => useUpdateProject("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({
                projectId,
                payload: {
                    companyName: baseProject.companyName,
                    startDate: baseProject.startDate,
                    endDate: baseProject.endDate,
                    isActive: baseProject.active,
                    name: "",
                    overview: localResume.projects.find((p: any) => p.id === projectId)!.overview,
                    teamComp: baseProject.teamComp,
                    role: baseProject.role,
                    achievement: baseProject.achievement,
                    requirements: baseProject.process.requirements,
                    basicDesign: baseProject.process.basicDesign,
                    detailedDesign: baseProject.process.detailedDesign,
                    implementation: baseProject.process.implementation,
                    integrationTest: baseProject.process.integrationTest,
                    systemTest: baseProject.process.systemTest,
                    maintenance: baseProject.process.maintenance,
                    frontendLanguages: baseProject.techStack.frontend.languages,
                    frontendFrameworks: baseProject.techStack.frontend.frameworks,
                    frontendLibraries: baseProject.techStack.frontend.libraries,
                    frontendBuildTools: baseProject.techStack.frontend.buildTools,
                    frontendPackageManagers: baseProject.techStack.frontend.packageManagers,
                    frontendLinters: baseProject.techStack.frontend.linters,
                    frontendFormatters: baseProject.techStack.frontend.formatters,
                    frontendTestingTools: baseProject.techStack.frontend.testingTools,
                    backendLanguages: baseProject.techStack.backend.languages,
                    backendFrameworks: baseProject.techStack.backend.frameworks,
                    backendLibraries: baseProject.techStack.backend.libraries,
                    backendBuildTools: baseProject.techStack.backend.buildTools,
                    backendPackageManagers: baseProject.techStack.backend.packageManagers,
                    backendLinters: baseProject.techStack.backend.linters,
                    backendFormatters: baseProject.techStack.backend.formatters,
                    backendTestingTools: baseProject.techStack.backend.testingTools,
                    ormTools: baseProject.techStack.backend.ormTools,
                    auth: baseProject.techStack.backend.auth,
                    clouds: baseProject.techStack.infrastructure.clouds,
                    operatingSystems: baseProject.techStack.infrastructure.operatingSystems,
                    containers: baseProject.techStack.infrastructure.containers,
                    databases: baseProject.techStack.infrastructure.databases,
                    webServers: baseProject.techStack.infrastructure.webServers,
                    ciCdTools: baseProject.techStack.infrastructure.ciCdTools,
                    iacTools: baseProject.techStack.infrastructure.iacTools,
                    monitoringTools: baseProject.techStack.infrastructure.monitoringTools,
                    loggingTools: baseProject.techStack.infrastructure.loggingTools,
                    sourceControls: baseProject.techStack.tools.sourceControls,
                    projectManagements: baseProject.techStack.tools.projectManagements,
                    communicationTools: baseProject.techStack.tools.communicationTools,
                    documentationTools: baseProject.techStack.tools.documentationTools,
                    apiDevelopmentTools: baseProject.techStack.tools.apiDevelopmentTools,
                    designTools: baseProject.techStack.tools.designTools,
                    editors: baseProject.techStack.tools.editors,
                    developmentEnvironments: baseProject.techStack.tools.developmentEnvironments,
                },
            });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));

        // clearEntryErrorsはonMutateで1回呼ばれる
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledTimes(1);
        expect(useResumeStore.getState().clearEntryErrors).toHaveBeenCalledWith(projectId);

        expect(useResumeStore.getState().setEntryErrors).toHaveBeenCalledWith(projectId, mockErrorResponse.errors);

        expect(useResumeStore.getState().updateResumeFromServer).not.toHaveBeenCalled();
        expect(useResumeStore.getState().removeDirtyEntryId).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().setNotification).not.toHaveBeenCalled();
    });

    it("プロジェクト不存在404の場合、空セクションが省略された詳細レスポンスでストアを同期すること", async () => {
        const projectId = "project-1";
        useResumeStore.getState().setResume({ ...localResume, projects: [localResume.projects[0]] });
        useResumeStore.getState().setActiveSection("project");
        useResumeStore.getState().setActiveEntryId(projectId);

        vi.mocked(protectedFetch).mockRejectedValueOnce(
            new ApiError(404, { message: "対象のプロジェクトが存在しません。", errors: {} }, new Headers()),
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

        const { result } = renderHook(() => useUpdateProject("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ projectId, payload: {} as any });
        });

        await waitFor(() => expect(result.current.isError).toBe(true));
        await waitFor(() => expect(useResumeStore.getState().resume?.projects).toEqual([]));
        expect(readRequest(protectedFetch, 1)).toEqual({
            url: "/api/resumes/resume-1",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
        expect(useResumeStore.getState().activeEntryId).toBeNull();
    });

    it("保存中に打った文字は、保存が終わったあとも欄に残り、未保存の変更として扱われること", async () => {
        const entry = localResume.projects[0];
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().addDirtyEntryId(entry.id);

        let resolveSave: (value: unknown) => void = () => undefined;
        vi.mocked(protectedFetch).mockReturnValueOnce(
            new Promise((resolve) => {
                resolveSave = resolve;
            }),
        );

        const { result } = renderHook(() => useUpdateProject("resume-1"), { wrapper });

        act(() => {
            result.current.mutate({ projectId: entry.id, payload: buildPayloadForEntry("project", entry) });
        });
        await waitFor(() => expect(protectedFetch).toHaveBeenCalled());

        act(() => {
            useResumeStore.getState().updateEntry("projects", entry.id, { name: "保存中に打った文字" });
        });
        await act(async () => {
            resolveSave({ status: 200, data: { ...localResume, updatedAt: "2024-02-10T00:00:00.000Z" } });
        });
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        const { resume, dirtyEntryIds, isDirty } = useResumeStore.getState();
        expect(resume?.projects.find((e) => e.id === entry.id)?.name).toBe("保存中に打った文字");
        expect(resume?.updatedAt).toBe("2024-02-10T00:00:00.000Z");
        expect(dirtyEntryIds.has(entry.id)).toBe(true);
        expect(isDirty).toBe(true);
    });
});
