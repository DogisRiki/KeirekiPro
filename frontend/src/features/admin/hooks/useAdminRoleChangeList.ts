import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { ADMIN_PAGE_SIZE } from "@/features/admin/hooks/useAdminList";
import { listAdminRoleChanges } from "@/lib/api/generated";
import type { AdminRoleChangeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const ADMIN_ROLE_CHANGE_LIST_QUERY_KEY = ["listAdminRoleChanges"] as const;

/**
 * @param page 0から数えたページの番号
 */
export const useAdminRoleChangeList = (page: number) =>
    useQuery<AdminRoleChangeListResponse>({
        queryKey: [...ADMIN_ROLE_CHANGE_LIST_QUERY_KEY, page],
        queryFn: async () => (await listAdminRoleChanges({ page, size: ADMIN_PAGE_SIZE })).data,
        // ほかの管理者の操作とコマンドでも増えるので、画面を開くたびに取り直す
        staleTime: 0,
        placeholderData: keepPreviousData,
    });
