import type { UseQueryResult } from "@tanstack/react-query";
import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { listNotices } from "@/lib/api/generated";
import type { NoticeListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** お知らせの一覧の問い合わせのキーの始め。お知らせを読んだときに、すべてのページを無効にするために使う */
export const NOTICE_LIST_QUERY_KEY = ["listNotices"] as const;

/** 1ページに出すお知らせの数 */
export const NOTICE_PAGE_SIZE = 20;

/**
 * 自分宛てのお知らせの一覧の1ページを取るフック
 * @param page 0から数えたページの番号
 * @returns お知らせの一覧の問い合わせ
 */
export const useNoticeList = (page: number): UseQueryResult<NoticeListResponse, unknown> =>
    useQuery({
        queryKey: [...NOTICE_LIST_QUERY_KEY, page],
        queryFn: async () => (await listNotices({ page, size: NOTICE_PAGE_SIZE })).data,
        // ページを移るあいだは、前のページの一覧を出したままにする
        placeholderData: keepPreviousData,
    });
