import type { UseQueryResult } from "@tanstack/react-query";
import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { NOTICE_LIST_QUERY_KEY } from "@/hooks";
import { alwaysFreshQueryOptions } from "@/lib";
import { listNotices } from "@/lib/api/generated";
import type { NoticeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const NOTICE_PAGE_SIZE = 20;

/**
 * @param page 0から数えたページの番号
 */
export const useNoticeList = (page: number): UseQueryResult<NoticeListResponse, unknown> =>
    useQuery({
        ...alwaysFreshQueryOptions,
        queryKey: [...NOTICE_LIST_QUERY_KEY, page],
        queryFn: async () => (await listNotices({ page, size: NOTICE_PAGE_SIZE })).data,
        // ページを移るあいだは、前のページの一覧を出したままにする
        placeholderData: keepPreviousData,
    });
