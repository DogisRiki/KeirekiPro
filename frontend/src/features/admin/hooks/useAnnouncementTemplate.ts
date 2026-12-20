import { useQuery } from "@tanstack/react-query";

import { getAnnouncementTemplate } from "@/lib/api/generated";
import type { AnnouncementTemplate } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * テンプレートの中身の問い合わせのキー
 * @param templateId テンプレートの ID
 */
export const announcementTemplateQueryKey = (templateId: string) => ["getAnnouncementTemplate", templateId] as const;

/**
 * 編集の画面で直すテンプレートの中身を取るフック。ID が無い(新しく作る)ときは取らない
 * @param templateId テンプレートの ID
 */
export const useAnnouncementTemplate = (templateId: string | undefined) =>
    useQuery<AnnouncementTemplate>({
        queryKey: announcementTemplateQueryKey(templateId ?? ""),
        queryFn: async () => (await getAnnouncementTemplate(templateId ?? "")).data,
        enabled: templateId !== undefined,
    });
