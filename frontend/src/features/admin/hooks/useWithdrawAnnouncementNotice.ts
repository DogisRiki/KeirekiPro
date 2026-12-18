import { useMutation, useQueryClient } from "@tanstack/react-query";

import { announcementDetailQueryKey } from "@/features/admin/hooks/useAnnouncementDetail";
import { withdrawAnnouncementNotice } from "@/lib/api/generated";
import type { AnnouncementDetail } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

/**
 * 送ったお知らせを取り下げるフック。取り下げたら、送信の中身を答えに替える
 * @returns 送信の ID を受け取り、取り下げたあとの送信の中身を返すミューテーション
 */
export const useWithdrawAnnouncementNotice = () => {
    const queryClient = useQueryClient();
    return useMutation<AnnouncementDetail, ApiError, string>({
        mutationFn: async (announcementId) => (await withdrawAnnouncementNotice(announcementId)).data,
        onSuccess: (detail) => {
            queryClient.setQueryData(announcementDetailQueryKey(detail.id), detail);
        },
    });
};
