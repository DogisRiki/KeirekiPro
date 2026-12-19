import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listAnnouncementTemplateOptions } from "@/lib/api/generated";
import type { AnnouncementTemplateOption } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 送る画面のテンプレートの選択肢の問い合わせのキー */
export const ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY = ["listAnnouncementTemplateOptions"] as const;

/**
 * 送る画面のテンプレートの欄に出す選択肢を取るフック
 * @returns 名前の順のテンプレートの選択肢の問い合わせ
 */
export const useAnnouncementTemplateOptions = (): UseQueryResult<AnnouncementTemplateOption[], unknown> =>
    useQuery({
        queryKey: ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY,
        queryFn: async () => (await listAnnouncementTemplateOptions()).data,
    });
