import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listResumes } from "@/lib/api/generated";
import type { GetResumeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 職務経歴書一覧取得フック
 * @returns 職務経歴書一覧取得クエリ
 */
export const useGetResumeList = (): UseQueryResult<GetResumeListResponse, unknown> => {
    return useQuery({
        queryKey: ["getResumeList"],
        queryFn: async () => (await listResumes()).data,
        retry: false,
        staleTime: 60_000, // 1分間キャッシュ
        refetchOnMount: "always", // マウントのたびにフェッチする
    });
};
