import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listTechStacks } from "@/lib/api/generated";
import type { TechStackListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const useTechStackList = (): UseQueryResult<TechStackListResponse, unknown> => {
    return useQuery({
        queryKey: ["getTechStackList"],
        queryFn: async () => (await listTechStacks()).data,
        retry: false,
        staleTime: Infinity,
        gcTime: Infinity,
        refetchOnMount: false,
        refetchOnReconnect: false,
        refetchOnWindowFocus: false,
    });
};
