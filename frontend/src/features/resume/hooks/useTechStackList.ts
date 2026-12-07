import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listTechStacks } from "@/lib/api/generated";
import type { TechStackListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 技術スタック一覧を取得フック
 * @returns 技術スタック一覧取得クエリ
 */
export const useTechStackList = (): UseQueryResult<TechStackListResponse, unknown> => {
    return useQuery({
        queryKey: ["getTechStackList"],
        queryFn: async () => (await listTechStacks()).data,
        retry: false,
        staleTime: Infinity, // 常にfresh扱い
        gcTime: Infinity, // キャッシュを破棄しない
        refetchOnMount: false,
        refetchOnReconnect: false,
        refetchOnWindowFocus: false,
    });
};
