import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listPublicNotices } from "@/lib/api/generated";
import type { Notice } from "@/lib/api/generated/keirekiProAPI.schemas";

/** ログインしていない人に出すお知らせの問い合わせのキー */
export const PUBLIC_NOTICES_QUERY_KEY = ["listPublicNotices"] as const;

/**
 * 「全員」宛てのお知らせを取るフック。ログインしていない画面で使い、読んだ記録は残さない
 * @returns お知らせの並びの問い合わせ
 */
export const usePublicNotices = (): UseQueryResult<Notice[], unknown> =>
    useQuery({
        queryKey: PUBLIC_NOTICES_QUERY_KEY,
        // ログインしていない画面で呼ぶので、401 が返ってもトークンを取り直さず、ログインの画面に移さない
        queryFn: async () => (await listPublicNotices({ skipAuthRefresh: true })).data,
    });
