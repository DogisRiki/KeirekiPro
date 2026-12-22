import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listResumes } from "@/lib/api/generated";
import type { GetResumeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const useGetResumeList = (): UseQueryResult<GetResumeListResponse, unknown> => {
    return useQuery({
        queryKey: ["getResumeList"],
        queryFn: async () => (await listResumes()).data,
        retry: false,
        staleTime: 60_000, // 1分間キャッシュ
        refetchOnMount: "always",
    });
};
