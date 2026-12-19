import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getAnnouncementCatalog } from "@/lib/api/generated";
import type { AnnouncementCatalogResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 用途、差し込みの項目、絞り込みの条件の一覧の問い合わせのキー */
export const ANNOUNCEMENT_CATALOG_QUERY_KEY = ["getAnnouncementCatalog"] as const;

/**
 * 送る画面の選択肢と差し込みの案内に使う一覧を取るフック
 * 一覧はアプリを作り直すまで変わらないので、開いているあいだは取り直さない
 * @returns 用途、差し込みの項目、絞り込みの条件の一覧の問い合わせ
 */
export const useAnnouncementCatalog = (): UseQueryResult<AnnouncementCatalogResponse, unknown> =>
    useQuery({
        queryKey: ANNOUNCEMENT_CATALOG_QUERY_KEY,
        queryFn: async () => (await getAnnouncementCatalog()).data,
        staleTime: Infinity,
    });
