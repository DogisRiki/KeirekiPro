import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { ANNOUNCEMENT_PAGE_SIZE } from "@/features/admin/hooks/useAnnouncementList";
import { listAnnouncementRecipients } from "@/lib/api/generated";
import type { AnnouncementRecipientListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 送信の宛先の表の問い合わせのキーの始め */
export const ANNOUNCEMENT_RECIPIENTS_QUERY_KEY = ["listAnnouncementRecipients"] as const;

/**
 * 送信の宛先の表の1ページを取るフック
 * @param announcementId 送信の ID
 * @param page 0から数えたページの番号
 */
export const useAnnouncementRecipients = (announcementId: string, page: number) =>
    useQuery<AnnouncementRecipientListResponse>({
        queryKey: [...ANNOUNCEMENT_RECIPIENTS_QUERY_KEY, announcementId, page],
        queryFn: async () =>
            (await listAnnouncementRecipients(announcementId, { page, size: ANNOUNCEMENT_PAGE_SIZE })).data,
        // ページを移るあいだは、前のページの表を出したままにする
        placeholderData: keepPreviousData,
    });
