import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getAnnouncement } from "@/lib/api/generated";
import type { AnnouncementDetail } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 送っている途中の送信の中身を読み直す間隔(ミリ秒) */
export const ANNOUNCEMENT_POLL_INTERVAL_MS = 10_000;

/**
 * 送信1件の中身の問い合わせのキー
 * @param announcementId 送信の ID
 */
export const announcementDetailQueryKey = (announcementId: string | null) =>
    ["getAnnouncement", announcementId] as const;

/**
 * 送信1件の中身を取るフック
 * @param announcementId 送信の ID。null のあいだは取らない
 * @param options.pollWhileSending 真なら、送っている途中のあいだ10秒ごとに読み直す
 * @returns 送信の中身の問い合わせ
 */
export const useAnnouncementDetail = (
    announcementId: string | null,
    { pollWhileSending = false }: { pollWhileSending?: boolean } = {},
): UseQueryResult<AnnouncementDetail, unknown> =>
    useQuery({
        queryKey: announcementDetailQueryKey(announcementId),
        queryFn: async () => (await getAnnouncement(announcementId ?? "")).data,
        enabled: announcementId !== null,
        refetchInterval: (query) =>
            pollWhileSending && query.state.data?.status === "sending" ? ANNOUNCEMENT_POLL_INTERVAL_MS : false,
    });
