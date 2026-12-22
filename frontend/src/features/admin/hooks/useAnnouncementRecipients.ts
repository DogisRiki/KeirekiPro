import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { ANNOUNCEMENT_PAGE_SIZE } from "@/features/admin/hooks/useAnnouncementList";
import { listAnnouncementRecipients } from "@/lib/api/generated";
import type { AnnouncementRecipientListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const ANNOUNCEMENT_RECIPIENTS_QUERY_KEY = ["listAnnouncementRecipients"] as const;

/**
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
