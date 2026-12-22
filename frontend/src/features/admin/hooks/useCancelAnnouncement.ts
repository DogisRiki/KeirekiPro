import { useMutation, useQueryClient } from "@tanstack/react-query";

import { announcementDetailQueryKey } from "@/features/admin/hooks/useAnnouncementDetail";
import { ANNOUNCEMENT_LIST_QUERY_KEY } from "@/features/admin/hooks/useAnnouncementList";
import { cancelAnnouncement } from "@/lib/api/generated";
import type { AnnouncementDetail } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

export const useCancelAnnouncement = () => {
    const queryClient = useQueryClient();
    return useMutation<AnnouncementDetail, ApiError, string>({
        mutationFn: async (announcementId) => (await cancelAnnouncement(announcementId)).data,
        onSuccess: (detail) => {
            queryClient.setQueryData(announcementDetailQueryKey(detail.id), detail);
            return queryClient.invalidateQueries({ queryKey: ANNOUNCEMENT_LIST_QUERY_KEY });
        },
    });
};
