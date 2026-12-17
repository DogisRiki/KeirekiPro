import { useMutation, useQueryClient } from "@tanstack/react-query";

import { NOTICE_LIST_QUERY_KEY } from "@/features/notice";
import { UNREAD_NOTICE_COUNT_QUERY_KEY } from "@/hooks";
import { markNoticeRead } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";

/**
 * お知らせを読んだと記録するフック。記録したら、一覧と読んでいない数を取り直させる
 * @returns 読んだ記録を残すミューテーション
 */
export const useMarkNoticeAsRead = () => {
    const queryClient = useQueryClient();

    return useMutation<Awaited<ReturnType<typeof markNoticeRead>>, ApiError, string>({
        mutationFn: (noticeId) => markNoticeRead(noticeId),
        onSuccess: async () => {
            await Promise.all([
                queryClient.invalidateQueries({ queryKey: NOTICE_LIST_QUERY_KEY }),
                queryClient.invalidateQueries({ queryKey: UNREAD_NOTICE_COUNT_QUERY_KEY }),
            ]);
        },
    });
};
