import { useMutation } from "@tanstack/react-query";

import { previewAnnouncement } from "@/lib/api/generated";
import type {
    AnnouncementPreviewRequest,
    AnnouncementPreviewResponse,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

/**
 * 送信を作らずに、送り先の人数と宛先の見本を取るフック
 * 入力の誤りの 400 は、共通の誤りの扱いが、欄の名前ごとの文を誤りの文の置き場に入れる
 * @returns 送信の入力を受け取り、人数と宛先の見本を返すミューテーション
 */
export const usePreviewAnnouncement = () =>
    useMutation<AnnouncementPreviewResponse, ApiError, AnnouncementPreviewRequest>({
        mutationFn: async (request) => (await previewAnnouncement(request)).data,
    });
