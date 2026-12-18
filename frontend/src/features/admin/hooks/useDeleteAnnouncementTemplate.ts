import { useMutation, useQueryClient } from "@tanstack/react-query";

import { announcementTemplateQueryKey } from "@/features/admin/hooks/useAnnouncementTemplate";
import { ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY } from "@/features/admin/hooks/useAnnouncementTemplateList";
import { ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY } from "@/features/admin/hooks/useAnnouncementTemplateOptions";
import { deleteAnnouncementTemplate } from "@/lib/api/generated";
import type { ApiError } from "@/lib/apiClient";

/**
 * テンプレートを消すフック。消したら、そのテンプレートの中身を捨て、一覧と送る画面の選択肢を取り直す
 */
export const useDeleteAnnouncementTemplate = () => {
    const queryClient = useQueryClient();
    return useMutation<void, ApiError, string>({
        mutationFn: async (templateId) => {
            await deleteAnnouncementTemplate(templateId);
        },
        onSuccess: (_, templateId) => {
            queryClient.removeQueries({ queryKey: announcementTemplateQueryKey(templateId) });
            return Promise.all([
                queryClient.invalidateQueries({ queryKey: ANNOUNCEMENT_TEMPLATE_LIST_QUERY_KEY }),
                queryClient.invalidateQueries({ queryKey: ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY }),
            ]);
        },
    });
};
