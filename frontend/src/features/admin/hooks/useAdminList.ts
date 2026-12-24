import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { listAdmins } from "@/lib/api/generated";
import type { AdminListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 管理者を付与か解除したときに、すべてのページを無効にするために使う */
export const ADMIN_LIST_QUERY_KEY = ["listAdmins"] as const;

export const ADMIN_PAGE_SIZE = 20;

/**
 * @param page 0から数えたページの番号
 */
export const useAdminList = (page: number) =>
    useQuery<AdminListResponse>({
        queryKey: [...ADMIN_LIST_QUERY_KEY, page],
        queryFn: async () => (await listAdmins({ page, size: ADMIN_PAGE_SIZE })).data,
        // ほかの管理者の操作とコマンドでも変わるので、画面を開くたびに取り直す
        staleTime: 0,
        placeholderData: keepPreviousData,
    });
