import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getUnreadNoticeCount } from "@/lib/api/generated";
import { useUserAuthStore } from "@/stores";

/**
 * お知らせを読んだ画面は、このキーの問い合わせを無効にして数を取り直させる
 */
export const UNREAD_NOTICE_COUNT_QUERY_KEY = ["getUnreadNoticeCount"] as const;

/** お知らせの一覧の問い合わせのキーの始め。すべてのページを無効にするために使う */
export const NOTICE_LIST_QUERY_KEY = ["listNotices"] as const;

/**
 * ログインしていないあいだは要求を送らない。
 * 取れなかったときのエラーの知らせと画面の移動は、共通の誤りの扱い(handleApiError)に任せる
 */
export const useGetUnreadNoticeCount = (): UseQueryResult<number, unknown> => {
    const isAuthenticated = useUserAuthStore((state) => state.isAuthenticated);

    return useQuery({
        queryKey: UNREAD_NOTICE_COUNT_QUERY_KEY,
        queryFn: async () => {
            const response = await getUnreadNoticeCount();
            return response.data.count;
        },
        enabled: isAuthenticated,
    });
};
