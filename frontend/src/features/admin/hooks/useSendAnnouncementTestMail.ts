import { useMutation } from "@tanstack/react-query";

import { sendAnnouncementTestMail } from "@/lib/api/generated";
import type { AnnouncementTestMailRequest } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";

/**
 * ログインしている管理者自身に、テストのメールを送るフック。宛先は backend が決める
 * 400 は、共通の誤りの扱いが、欄の名前ごとの文を誤りの文の置き場に入れる
 */
export const useSendAnnouncementTestMail = () =>
    useMutation<void, ApiError, AnnouncementTestMailRequest>({
        mutationFn: async (request) => {
            await sendAnnouncementTestMail(request);
        },
    });
