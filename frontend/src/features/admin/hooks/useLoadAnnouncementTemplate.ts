import { useMutation } from "@tanstack/react-query";

import { getAnnouncementTemplate } from "@/lib/api/generated";
import type { AnnouncementTemplate } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

/**
 * 選ぶたびに今の中身を取り、ほかの管理者が直したあとの件名と本文を入れる
 */
export const useLoadAnnouncementTemplate = () =>
    useMutation<AnnouncementTemplate, ApiError, string>({
        mutationFn: async (templateId) => (await getAnnouncementTemplate(templateId)).data,
    });
