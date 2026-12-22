import type { UseQueryResult } from "@tanstack/react-query";
import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { searchAdminUsers } from "@/lib/api/generated";
import type { AdminUserSearchResponseItemsItem } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * backend は空白だけの文字を断るので、空白だけのあいだは探さない
 */
export const useSearchAdminUsers = (query: string): UseQueryResult<AdminUserSearchResponseItemsItem[], unknown> => {
    const trimmed = query.trim();
    return useQuery({
        queryKey: ["searchAdminUsers", trimmed],
        queryFn: async () => (await searchAdminUsers({ query: trimmed })).data.items,
        enabled: trimmed !== "",
        placeholderData: keepPreviousData,
    });
};
