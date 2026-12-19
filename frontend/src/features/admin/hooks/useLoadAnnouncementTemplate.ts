import { useMutation } from "@tanstack/react-query";

import { getAnnouncementTemplate } from "@/lib/api/generated";
import type { AnnouncementTemplate } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

/**
 * 送る画面で選んだテンプレートの中身を取るフック
 * 選ぶたびに今の中身を取り、ほかの管理者が直したあとの件名と本文を入れる
 * @returns テンプレートの ID を受け取り、中身を返すミューテーション
 */
export const useLoadAnnouncementTemplate = () =>
    useMutation<AnnouncementTemplate, ApiError, string>({
        mutationFn: async (templateId) => (await getAnnouncementTemplate(templateId)).data,
    });
