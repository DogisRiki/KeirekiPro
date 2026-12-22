import { useQuery } from "@tanstack/react-query";

import { getAnnouncementTemplate } from "@/lib/api/generated";
import type { AnnouncementTemplate } from "@/lib/api/generated/keirekiProAPI.schemas";

export const announcementTemplateQueryKey = (templateId: string) => ["getAnnouncementTemplate", templateId] as const;

/**
 * ID が無い(新しく作る)ときは取らない
 */
export const useAnnouncementTemplate = (templateId: string | undefined) =>
    useQuery<AnnouncementTemplate>({
        queryKey: announcementTemplateQueryKey(templateId ?? ""),
        queryFn: async () => (await getAnnouncementTemplate(templateId ?? "")).data,
        enabled: templateId !== undefined,
    });
