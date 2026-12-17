import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getAnnouncement } from "@/lib/api/generated";
import type { AnnouncementDetail } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 送信1件の中身を取るフック
 * @param announcementId 送信の ID。null のあいだは取らない
 * @returns 送信の中身の問い合わせ
 */
export const useAnnouncementDetail = (announcementId: string | null): UseQueryResult<AnnouncementDetail, unknown> =>
    useQuery({
        queryKey: ["getAnnouncement", announcementId],
        queryFn: async () => (await getAnnouncement(announcementId ?? "")).data,
        enabled: announcementId !== null,
    });
