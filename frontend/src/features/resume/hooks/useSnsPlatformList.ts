import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listSnsPlatformNames } from "@/lib/api/generated";
import type { SnsPlatformListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * SNSプラットフォーム一覧取得フック
 * @returns SNSプラットフォーム一覧取得クエリ
 */
export const useSnsPlatformList = (): UseQueryResult<SnsPlatformListResponse, unknown> => {
    return useQuery({
        queryKey: ["getSnsPlatformList"],
        queryFn: async () => (await listSnsPlatformNames()).data,
        retry: false,
        staleTime: Infinity,
        gcTime: Infinity,
        refetchOnMount: false,
        refetchOnReconnect: false,
        refetchOnWindowFocus: false,
    });
};
