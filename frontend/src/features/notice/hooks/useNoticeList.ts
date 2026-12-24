import type { UseQueryResult } from "@tanstack/react-query";
import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { alwaysFreshQueryOptions } from "@/lib";
import { listNotices } from "@/lib/api/generated";
import type { NoticeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** お知らせの一覧の問い合わせのキーの始め。お知らせを読んだときに、すべてのページを無効にするために使う */
export const NOTICE_LIST_QUERY_KEY = ["listNotices"] as const;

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
