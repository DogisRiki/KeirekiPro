import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { act, renderHook, waitFor } from "@testing-library/react";

import type { Resume } from "@/features/resume";
import { useDeleteProject, useResumeStore } from "@/features/resume";
import { ApiError, DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useDeleteProject", () => {
    const wrapper = createQueryWrapper();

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
            { id: "project-1", ...baseProject, name: "削除対象" },
            { id: "project-2", ...baseProject, name: "残るプロジェクト" },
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

        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        vi.spyOn(useNotificationStore.getState(), "setNotification");

        vi.spyOn(useResumeStore.getState(), "updateResume");
        vi.spyOn(useResumeStore.getState(), "removeEntry");
        vi.spyOn(useResumeStore.getState(), "removeDirtyEntryId");
        vi.spyOn(useResumeStore.getState(), "setActiveEntryId");
    });

    it("成功時はエラーストアをクリアし、project削除・dirty解除・通知が実行されること", async () => {
        const projectId = "project-1";

        // useDeleteProjectはuseResumeStore()を参照するため、render前に状態を入れておく
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("project");
        useResumeStore.getState().setActiveEntryId(projectId);
        useResumeStore.getState().addDirtyEntryId(projectId);

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteProject("resume-1"), { wrapper });

        act(() => {
            result.current.mutate(projectId);
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: `/api/resumes/resume-1/projects/${projectId}`,
            method: "DELETE",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);
        expect(useResumeStore.getState().resume?.projects).toEqual([
            localResume.projects.find((p: any) => p.id === "project-2")!,
        ]);
        expect(useResumeStore.getState().removeEntry).toHaveBeenCalledWith("projects", projectId);
        expect(useResumeStore.getState().setActiveEntryId).toHaveBeenCalledWith(null);
        expect(useResumeStore.getState().isDirty).toBe(false); // ほかに未保存のエントリーが無い
        expect(useNotificationStore.getState().setNotification).toHaveBeenCalledWith(
            "プロジェクトを削除しました。",
            "success",
        );
    });

    it("選択中でないエントリーを削除した場合、選択中のエントリーは選ばれたままであること", async () => {
        useResumeStore.getState().setResume(localResume);
        useResumeStore.getState().setActiveSection("project");
        useResumeStore.getState().setActiveEntryId("project-2");

        const mockResponse = createApiResponse(undefined, 204);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);

        const { result } = renderHook(() => useDeleteProject("resume-1"), { wrapper });

        act(() => {
            result.current.mutate("project-1");
        });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useResumeStore.getState().activeEntryId).toBe("project-2");
        expect(useResumeStore.getState().activeEntryIdsBySection.project).toBe("project-2");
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

        const { result } = renderHook(() => useDeleteProject("resume-1"), { wrapper });

        act(() => result.current.mutate(projectId));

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
});
