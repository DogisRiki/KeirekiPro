import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getAnnouncementCatalog } from "@/lib/api/generated";
import type { AnnouncementCatalogResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const ANNOUNCEMENT_CATALOG_QUERY_KEY = ["getAnnouncementCatalog"] as const;

/**
 * 一覧はアプリを作り直すまで変わらないので、開いているあいだは取り直さない
 */
export const useAnnouncementCatalog = (): UseQueryResult<AnnouncementCatalogResponse, unknown> =>
    useQuery({
        queryKey: ANNOUNCEMENT_CATALOG_QUERY_KEY,
        queryFn: async () => (await getAnnouncementCatalog()).data,
        staleTime: Infinity,
    });
