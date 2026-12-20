import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getNotice } from "@/lib/api/generated";
import type { Notice } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * お知らせの中身を取るフック。読んだ記録は残さない
 * @param noticeId お知らせのID
 * @returns お知らせの中身の問い合わせ
 */
export const useNotice = (noticeId: string): UseQueryResult<Notice, unknown> =>
    useQuery({
        queryKey: ["getNotice", noticeId],
        queryFn: async () => (await getNotice(noticeId)).data,
        enabled: !!noticeId,
    });
