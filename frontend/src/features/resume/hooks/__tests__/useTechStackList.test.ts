import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import type { TechStack } from "@/features/resume";
import { useTechStackList } from "@/features/resume";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, readRequest, resetStoresAndMocks } from "@/test";

describe("useTechStackList", () => {
    const wrapper = createQueryWrapper();

    const mockTechStack: TechStack = {
        frontend: {
            languages: ["TypeScript", "JavaScript"],
            frameworks: ["React", "Vue"],
            libraries: [],
            buildTools: [],
            packageManagers: ["npm", "yarn"],
            linters: ["ESLint"],
            formatters: ["Prettier"],
            testingTools: ["Jest", "Vitest"],
        },
        backend: {
            languages: ["Go", "Python"],
            frameworks: [],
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
            clouds: ["AWS", "GCP"],
            operatingSystems: [],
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
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
    });

    it("取得開始時に既存エラーを消去せず、データが取得されること", async () => {
        const mockResponse = createApiResponse(mockTechStack, 200);
        vi.mocked(protectedFetch).mockResolvedValueOnce(mockResponse);
        useErrorMessageStore.getState().setErrors({ message: "維持するエラー", errors: {} });

        const { result } = renderHook(() => useTechStackList(), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/tech-stacks",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });

        expect(useErrorMessageStore.getState().message).toBe("維持するエラー");
        expect(result.current.data).toEqual(mockTechStack);
    });
});
