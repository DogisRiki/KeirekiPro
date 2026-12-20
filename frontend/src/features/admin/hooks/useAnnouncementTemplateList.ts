import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { listAnnouncementTemplates } from "@/lib/api/generated";
import type { AnnouncementTemplateListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** テンプレートの一覧の問い合わせのキーの始め。テンプレートを作るか直すか消したときに、すべてのページを無効にするために使う */
export const ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY = ["listAnnouncementTemplates"] as const;

/** テンプレートの一覧の、1ページに出す件数 */
export const ANNOUNCEMENT_TEMPLATE_PAGE_SIZE = 20;

/**
 * テンプレートの一覧の1ページを、名前の順に取るフック
 * @param page 0から数えたページの番号
 */
export const useAnnouncementTemplateList = (page: number) =>
    useQuery<AnnouncementTemplateListResponse>({
        queryKey: [...ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY, page],
        queryFn: async () => (await listAnnouncementTemplates({ page, size: ANNOUNCEMENT_TEMPLATE_PAGE_SIZE })).data,
        // ページを移るあいだは、前のページの一覧を出したままにする
        placeholderData: keepPreviousData,
    });
