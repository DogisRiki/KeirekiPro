import { vi } from "vitest";

vi.mock("@/lib", () => ({
    protectedApiClient: { get: vi.fn() },
}));

import { renderHook, waitFor } from "@testing-library/react";
import type { AxiosResponse } from "axios";

import type { TechStack } from "@/features/resume";
import { useTechStackList } from "@/features/resume";
import { protectedApiClient } from "@/lib";
import { useErrorMessageStore } from "@/stores";
import { createQueryWrapper, resetStoresAndMocks } from "@/test";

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
        vi.mocked(protectedApiClient.get).mockReset();
    });

    it("取得開始時に既存エラーを消去せず、データが取得されること", async () => {
        const mockResponse = { status: 200, data: mockTechStack } as AxiosResponse<TechStack>;
        vi.mocked(protectedApiClient.get).mockResolvedValueOnce(mockResponse);
        useErrorMessageStore.getState().setErrors({ message: "維持するエラー", errors: {} });

        const { result } = renderHook(() => useTechStackList(), { wrapper });

        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        expect(useErrorMessageStore.getState().message).toBe("維持するエラー");
        expect(result.current.data).toEqual(mockTechStack);
    });
});
