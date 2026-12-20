import { useMutation, useQueryClient } from "@tanstack/react-query";

import { ANNOUNCEMENT_LIST_QUERY_KEY } from "@/features/admin/hooks/useAnnouncementList";
import { createAnnouncement } from "@/lib/api/generated";
import type { AnnouncementDetail, AnnouncementInput } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

/**
 * 送信を作るフック。今すぐ配信の送信は送り始め、予約の送信は予約する
 * 400 は、共通の誤りの扱いが、欄の名前ごとの文を誤りの文の置き場に入れる
 * 作ったら、送った記録の一覧を取り直す
 * @returns 送信の入力を受け取り、作った送信の中身を返すミューテーション
 */
export const useCreateAnnouncement = () => {
    const queryClient = useQueryClient();
    return useMutation<AnnouncementDetail, ApiError, AnnouncementInput>({
        mutationFn: async (input) => (await createAnnouncement(input)).data,
        onSuccess: () => queryClient.invalidateQueries({ queryKey: ANNOUNCEMENT_LIST_QUERY_KEY }),
    });
};
