import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { alwaysFreshQueryOptions } from "@/lib";
import { getNotice } from "@/lib/api/generated";
import type { Notice } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 読んだ記録は残さない
 */
export const useNotice = (noticeId: string): UseQueryResult<Notice, unknown> =>
    useQuery({
        ...alwaysFreshQueryOptions,
        queryKey: ["getNotice", noticeId],
        queryFn: async () => (await getNotice(noticeId)).data,
        enabled: !!noticeId,
    });
