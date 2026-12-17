import { useMutation, useQueryClient } from "@tanstack/react-query";

import { ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY } from "@/features/admin/hooks/useAnnouncementTemplateOptions";
import { createAnnouncementTemplate, updateAnnouncementTemplate } from "@/lib/api/generated";
import type { AnnouncementTemplateInput } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

/** テンプレートの保存の要求。templateId が null なら新しいテンプレートを作り、そうでなければそのテンプレートに上書きする */
export type SaveAnnouncementTemplateRequest = {
    templateId: string | null;
    input: AnnouncementTemplateInput;
};

/**
 * テンプレートを上書きするか、新しいテンプレートとして保存するフック。保存したら、送る画面のテンプレートの選択肢を取り直す
 * 400 は、共通の誤りの扱いが、欄の名前ごとの文を誤りの文の置き場に入れる
 */
export const useSaveAnnouncementTemplate = () => {
    const queryClient = useQueryClient();
    return useMutation<void, ApiError, SaveAnnouncementTemplateRequest>({
        mutationFn: async ({ templateId, input }) => {
            if (templateId === null) {
                await createAnnouncementTemplate(input);
            } else {
                await updateAnnouncementTemplate(templateId, input);
            }
        },
        onSuccess: () => queryClient.invalidateQueries({ queryKey: ANNOUNCEMENT_TEMPLATE_OPTIONS_QUERY_KEY }),
    });
};
