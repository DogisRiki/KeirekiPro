import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import type { Resume } from "@/features/resume";
import { toResume, useResumeStore } from "@/features/resume";
import { getResume } from "@/lib/api/generated";

/**
 * 職務経歴書詳細情報取得フック
 * @param resumeId 職務経歴書ID
 * @returns 職務経歴書詳細情報取得クエリ
 */
export const useGetResumeInfo = (resumeId: string): UseQueryResult<Resume, unknown> => {
    const { initializeResume } = useResumeStore();

    return useQuery({
        queryKey: ["getResumeInfo", resumeId],
        queryFn: async () => {
            const data = toResume((await getResume(resumeId)).data);
            initializeResume(data);
            return data;
        },
        retry: false,
        staleTime: 0,
        refetchOnMount: "always",
        enabled: !!resumeId,
    });
};
