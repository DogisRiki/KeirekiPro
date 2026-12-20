import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { listAnnouncements } from "@/lib/api/generated";
import type { AnnouncementListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 送った記録の一覧の問い合わせのキーの始め。送信を作ったか変えたときに、すべてのページを無効にするために使う */
export const ANNOUNCEMENT_LIST_QUERY_KEY = ["listAnnouncements"] as const;

/** 送った記録の一覧と宛先の表の、1ページに出す件数 */
export const ANNOUNCEMENT_PAGE_SIZE = 20;

/**
 * 送った記録の一覧の1ページを、作った日時の新しい順に取るフック
 * @param page 0から数えたページの番号
 */
export const useAnnouncementList = (page: number) =>
    useQuery<AnnouncementListResponse>({
        queryKey: [...ANNOUNCEMENT_LIST_QUERY_KEY, page],
        queryFn: async () => (await listAnnouncements({ page, size: ANNOUNCEMENT_PAGE_SIZE })).data,
        // ページを移るあいだは、前のページの一覧を出したままにする
        placeholderData: keepPreviousData,
    });
