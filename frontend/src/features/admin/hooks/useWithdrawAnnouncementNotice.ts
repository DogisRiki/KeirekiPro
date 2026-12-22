import { useMutation, useQueryClient } from "@tanstack/react-query";

import { announcementDetailQueryKey } from "@/features/admin/hooks/useAnnouncementDetail";
import { withdrawAnnouncementNotice } from "@/lib/api/generated";
import type { AnnouncementDetail } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

export const useWithdrawAnnouncementNotice = () => {
    const queryClient = useQueryClient();
    return useMutation<AnnouncementDetail, ApiError, string>({
        mutationFn: async (announcementId) => (await withdrawAnnouncementNotice(announcementId)).data,
        onSuccess: (detail) => {
            queryClient.setQueryData(announcementDetailQueryKey(detail.id), detail);
        },
    });
};
